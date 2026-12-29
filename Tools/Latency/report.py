"""Summarize complete traces without adding nested or parallel stage durations."""
import argparse
from collections import Counter, defaultdict
import html
import json
import math
from pathlib import Path


def distribution(values):
    if not values:
        return None
    ordered = sorted(values)
    def percentile(p):
        return ordered[max(0, math.ceil(len(ordered) * p) - 1)]
    return dict(n=len(values), p50=percentile(.5), p90=percentile(.9), p95=percentile(.95),
                p99=percentile(.99) if len(values) >= 1000 else None, max=ordered[-1])


def summarize(document, receiver=None):
    if document['schemaVersion'] != 1:
        raise ValueError('Unsupported trace schema')
    grouped = defaultdict(list)
    for event in document['events']:
        grouped[event['trace']['id']].append(event)
    target = defaultdict(dict)
    if receiver:
        if receiver['clock'] != document['clock'] or receiver['os'] != document['os']:
            raise ValueError('Observer clock/environment mismatch')
        for event in receiver['events']:
            target[event['trace']['id']][event['phase']] = event['time']
    contacts = defaultdict(dict)
    for event in document['events']:
        contact = event.get('contact')
        if contact:
            contact_times = contacts[contact]
            contact_times['start'] = min(contact_times.get('start', float('inf')), event['trace']['start'])
            if event['phase'] == 'ready':
                contact_times.setdefault('ready', event['time'])
    rows = []
    for trace_id, events in grouped.items():
        decisions = [e for e in events if e['phase'] == 'decision']
        scalar = any(e['phase'] == 'scalarQueued' for e in events)
        if not decisions and not scalar:
            continue
        decision = decisions[0] if decisions else {}
        if decision.get('outcome') == 'warmup':
            continue
        times = {}
        for event in sorted(events, key=lambda e: e['time']):
            times.setdefault(event['phase'], event['time'])
        start = events[0]['trace']['start']
        kind = decision.get('outcome', 'continuous' if scalar else 'unknown')
        row = dict(id=trace_id, route=decision.get('route', 'continuous'), outcome=kind, stages={}, metrics={})
        # Adjacent checkpoints on one causal action path; no engine parent+child sum.
        checkpoints = [('callback', start)]
        for phase in ('copied', 'callbackQueued', 'callbackStarted', 'interactionQueued', 'interactionStarted',
                      'observationDone', 'engineBegin', 'resolutionBegin', 'resolutionEnd', 'routeBegin', 'routeEnd',
                      'recognitionBegin', 'recognitionEnd', 'engineEnd', 'decision', 'mainQueued', 'mainStarted',
                      'eligibility', 'providerBegin', 'submitted'):
            if phase in times:
                checkpoints.append((phase, times[phase]))
        # Dismissal is causal only in legacy traces where it finishes before eligibility.
        if 'dismissEnd' in times and 'eligibility' in times and times['dismissEnd'] <= times['eligibility']:
            index = next((i for i, (name, _) in enumerate(checkpoints) if name == 'eligibility'), len(checkpoints))
            checkpoints[index:index] = [(name, times[name]) for name in ('dismissBegin', 'dismissEnd') if name in times]
        endpoint = 'submitted' if 'submitted' in times else 'stateObserved' if 'stateObserved' in times else 'result' if 'result' in times else None
        if endpoint != 'submitted' and endpoint:
            for phase in ('workerQueued', 'workerStarted', 'updateBegin', 'updateEnd', endpoint):
                if phase in times and phase not in [name for name, _ in checkpoints]:
                    checkpoints.append((phase, times[phase]))
        previous_name, previous = checkpoints[0]
        invalid = not math.isfinite(start) or any(not math.isfinite(v) or v < start for v in times.values())
        for name, current in checkpoints[1:]:
            if current < previous:
                invalid = True
                break
            row['stages'][previous_name + ' → ' + name] = (current - previous) * 1000
            previous_name, previous = name, current
        if endpoint and not invalid:
            total = (times[endpoint] - start) * 1000
            row['costEndpoint'] = endpoint
            row['metrics'][{'submitted':'inputToSubmitMs', 'stateObserved':'stateObservedMs', 'result':'inputToResultMs'}[endpoint]] = total
            row['shares'] = {name: duration / total * 100 if total else 0 for name, duration in row['stages'].items()}
            if 'decision' in times and 'submitted' in times:
                row['metrics']['decisionToSubmitMs'] = (times['submitted'] - times['decision']) * 1000
        contact_times = contacts.get(decision.get('contact'), {})
        if 'ready' in contact_times and contact_times['ready'] >= contact_times['start']:
            row['metrics']['contactToReadyMs'] = (contact_times['ready'] - contact_times['start']) * 1000
        if 'scalarStarted' in times:
            row['metrics']['motionToWorkerMs'] = (times['scalarStarted'] - start) * 1000
        # Device hooks distinguish an accepted no-op from an actual provider write.
        if 'writeEnd' in times and scalar and ('rollback' not in times or times['writeEnd'] < times['rollback']):
            row['metrics']['motionToWriteReturnMs'] = (times['writeEnd'] - start) * 1000
        if 'updateEnd' in times and scalar:
            row['metrics']['motionToUpdateReturnMs'] = (times['updateEnd'] - start) * 1000
        observed = dict(target.get(trace_id, {}))
        if 'stateObserved' in times:
            observed.setdefault('stateObserved', times['stateObserved'])
        for phase in ('targetReceived', 'stateObserved'):
            if phase in observed:
                # Target can receive before the sender returns from its final post.
                if not math.isfinite(observed[phase]) or observed[phase] < start:
                    invalid = True
                else:
                    row['metrics'][phase + 'Ms'] = (observed[phase] - start) * 1000
        if invalid:
            row['outcome'] = 'invalidClock'
            row['metrics'] = {}; row['stages'] = {}; row.pop('shares', None)
        elif kind == 'action':
            row['outcome'] = ('stateObserved' if 'stateObserved' in observed else
                              'submitted' if 'submitted' in times else 'unsubmitted')
            if receiver and 'stateObserved' not in observed:
                row['outcome'] = 'unobserved'
        if scalar and not invalid:
            update = next((e for e in events if e['phase'] == 'updateEnd'), {})
            if update.get('outcome') == 'failed':
                row['outcome'] = 'failedUpdate'
            elif 'motionToWriteReturnMs' in row['metrics']:
                row['outcome'] = 'written'
            elif 'updateEnd' in times:
                row['outcome'] = 'acceptedNoOp'
            elif 'scalarReplaced' in times:
                row['outcome'] = 'coalesced'
            elif 'rollback' in times:
                row['outcome'] = 'cancelledBeforeWrite'
            else:
                row['outcome'] = 'notWritten'
        result = next((e for e in events if e['phase'] == 'result'), {})
        if not invalid and result.get('outcome') in ('failed', 'unavailable', 'suppressed'):
            row['outcome'] = result['outcome']
        if not invalid and 'stateObserved' in observed:
            end = observed['stateObserved']
            causal = [(name, t) for name, t in checkpoints if t <= end]
            causal.append(('stateObserved', end))
            row['effectStages'] = {a + ' → ' + b: (tb - ta) * 1000 for (a, ta), (b, tb) in zip(causal, causal[1:]) if a != b}
            total = (end - start) * 1000
            row['effectShares'] = {name: value / total * 100 if total else 0 for name, value in row['effectStages'].items()}
        row['events'] = [{'phase': e['phase'], 'ms': (e['time'] - start) * 1000} for e in sorted(events, key=lambda e: e['time'])]
        rows.append(row)
    groups = {}
    for route in sorted({row['route'] for row in rows}):
        selected = [r for r in rows if r['route'] == route]
        metrics = {key for r in selected for key in r['metrics']}
        shares = {key for r in selected for key in r.get('shares', {})}
        effect_shares = {key for r in selected for key in r.get('effectShares', {})}
        groups[route] = dict(effectPhaseSharePercent={key: distribution([r['effectShares'][key] for r in selected if key in r.get('effectShares', {})]) for key in sorted(effect_shares)}, attempts=len(selected), outcomes=dict(Counter(r['outcome'] for r in selected)),
            metrics={key: distribution([r['metrics'][key] for r in selected if key in r['metrics']]) for key in sorted(metrics)},
            phaseSharePercent={key: distribution([r['shares'][key] for r in selected if key in r.get('shares', {})]) for key in sorted(shares)})
    return dict(schemaVersion=1, runID=document['runID'], incomplete=document['dropped'] > 0 or bool(receiver and receiver['dropped']),
                dropped=document['dropped'], groups=groups, samples=rows,
                limits=['Synthetic driver bypasses hardware and production input queues; physical runs require production trace.',
                        'stateObserved confirms target state mutation, never a presented display frame.',
                        'p99 omitted below 1000 samples; missing observations are not zero latency.'])


def render(summary):
    # Embedded data is escaped against script termination, and user text uses textContent.
    data = json.dumps(summary).replace('<', '\\u003c')
    return '''<!doctype html><meta charset="utf-8"><title>Spira trigger latency</title>
<style>body{font:15px system-ui;max-width:1150px;margin:36px auto;padding:0 20px;color:#223}table{border-collapse:collapse;width:100%}td,th{text-align:left;border-bottom:1px solid #ddd;padding:8px}pre{white-space:pre-wrap}.bar{height:14px;background:#54b;min-width:1px;display:inline-block}summary{cursor:pointer;padding:8px}select{padding:6px}</style>
<h1>Spira trigger latency</h1><p id="limits"></p><p id="status"></p><select id="filter"><option value="">All routes</option></select>
<h2>Distributions (ms)</h2><table><thead><tr><th>Route / metric</th><th>n</th><th>p50</th><th>p95</th><th>p99</th><th>max</th></tr></thead><tbody id="metrics"></tbody></table>
<h2>Outcomes / phase shares</h2><pre id="groups"></pre><h2>Samples, slowest first</h2><div id="samples"></div>
<script>const data=''' + data + ''';
const text=(tag,value)=>{const e=document.createElement(tag);e.textContent=value;return e};
document.querySelector('#limits').textContent=data.limits.join(' ');
document.querySelector('#status').textContent=`Run ${data.runID}; incomplete=${data.incomplete}; dropped=${data.dropped}`;
const filter=document.querySelector('#filter');Object.keys(data.groups).forEach(k=>{const e=text('option',k);e.value=k;filter.append(e)});
function draw(){const metrics=document.querySelector('#metrics'),samples=document.querySelector('#samples');metrics.replaceChildren();samples.replaceChildren();
const groups=Object.fromEntries(Object.entries(data.groups).filter(([r])=>!filter.value||r===filter.value));
Object.entries(groups).forEach(([route,g])=>Object.entries(g.metrics).forEach(([name,m])=>{const tr=document.createElement('tr');[route+' / '+name,m.n,m.p50,m.p95,m.p99,m.max].forEach(v=>tr.append(text('td',typeof v==='number'?v.toFixed(3):v??'—')));metrics.append(tr)}));
document.querySelector('#groups').textContent=JSON.stringify(groups,null,2);
data.samples.filter(r=>!filter.value||r.route===filter.value).sort((a,b)=>(b.metrics.inputToSubmitMs??b.metrics.motionToUpdateReturnMs??0)-(a.metrics.inputToSubmitMs??a.metrics.motionToUpdateReturnMs??0)).slice(0,300).forEach(r=>{
const d=document.createElement('details');d.append(text('summary',`#${r.id} ${r.route}: ${r.outcome} ${JSON.stringify(r.metrics)}`));
Object.entries({...r.stages,...Object.fromEntries(Object.entries(r.effectStages??{}).map(([k,v])=>['Effect: '+k,v]))}).forEach(([name,ms])=>{const line=document.createElement('div'),bar=document.createElement('span');bar.className='bar';bar.style.width=Math.min(800,ms*2)+'px';line.append(text('span',`${name}: ${ms.toFixed(3)} ms `),bar);d.append(line)});d.append(text('pre',JSON.stringify(r.events,null,2)));samples.append(d)})}filter.onchange=draw;draw();</script>'''


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('trace', type=Path)
    parser.add_argument('--receiver', type=Path)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    summary = summarize(json.loads(args.trace.read_text()), json.loads(args.receiver.read_text()) if args.receiver else None)
    args.output.mkdir(parents=True, exist_ok=True)
    (args.output / 'summary.json').write_text(json.dumps(summary, indent=2) + '\n')
    (args.output / 'report.html').write_text(render(summary))
    print(json.dumps({k: v for k, v in summary.items() if k != 'samples'}, indent=2))


if __name__ == '__main__':
    main()
