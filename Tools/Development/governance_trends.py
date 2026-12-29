#!/usr/bin/env python3
"""Summarize retained check and native evidence without erasing retries or failures."""
import argparse
from collections import Counter, defaultdict
import json
from pathlib import Path
import qa_adapter

QA = qa_adapter.load()

ROOT = Path(__file__).resolve().parents[2]


def summarize(root=ROOT):
    groups = defaultdict(list)
    native = defaultdict(lambda: dict(cases=0, selectedClasses=0, executedCases=0, passed=0, skipped=0, failed=0, expectedFailures=0, durationSeconds=0.0, runs=set(), failedRuns=set()))
    phases = []
    malformed = []
    projected = []
    undated = []
    for path in sorted((root/'.build/check-results').glob('*/result.json')):
        try:
            result = json.loads(path.read_text())
            key = (result['operation'], result.get('sourceState') or result.get('revision') or 'legacy',
                   json.dumps(result.get('selection'), sort_keys=True))
            if not isinstance(result.get('startedAt'), str) or not result['startedAt'].strip():
                # Native script summaries have no chronology. Keep their outcome and native evidence.
                undated.append(dict(operation=result['operation'], status=result['status'], run=path.parent.name))
            else:
                groups[key].append(result)
            projected.extend((str(path.parent) + '/' + entry['runID'], entry) for entry in result.get('native', []))
        except (ValueError, KeyError, OSError, TypeError):
            malformed.append(str(path))
    operations = []
    for (operation, state, _), runs in groups.items():
        runs.sort(key=lambda r: r['startedAt'])
        operations.append(dict(operation=operation, sourceState=state, **QA.attempts(runs),
                               owners=sorted({r['owner'] for r in runs if r.get('owner')}),
                               lanes=sorted({r['lane'] for r in runs if r.get('lane')}),
                               logs=[r.get('log') for r in runs]))
    # Legacy raw evidence remains readable; new runs retain only a compact projection.
    for directory in sorted((root/'.build/native-tests').glob('*')):
        entry = {}
        for name in ('selection', 'inventory', 'phases'):
            path = directory/(name+'.json')
            if path.is_file():
                try: entry[name] = json.loads(path.read_text())
                except (ValueError, OSError): malformed.append(str(path))
        projected.append((str(directory), entry))
    for run, entry in projected:
        try:
            selection = entry.get('selection', {})
            selection = selection if isinstance(selection, dict) else {}
            failed_phase = any(p.get('status') == 'failed' for p in entry.get('phases', []))
            for selected in selection.get('tests', []):
                group = native[selected['owner'], selected['lane']]
                group['selectedClasses'] += 1
                group['runs'].add(run)
                if failed_phase: group['failedRuns'].add(run)
            inventory = entry.get('inventory', {})
            for case in inventory.get('cases', []):
                if not case.get('owner') or not case.get('lane'): continue
                group = native[case['owner'], case['lane']]
                group['runs'].add(run)
                group['cases'] += 1
                group['executedCases'] += case['result'] != 'Skipped'
                group['expectedFailures'] += case['result'] == 'Expected Failure'
                if inventory.get('status') == 'failed': group['failedRuns'].add(run)
                group['passed'] += case['result'] == 'Passed'
                group['failed'] += case['result'] == 'Failed'
                group['skipped'] += case['result'] == 'Skipped'
                group['durationSeconds'] += case.get('durationSeconds') or 0
            if 'phases' in entry: phases.append(dict(run=run, phases=entry['phases']))
        except (ValueError, KeyError, TypeError):
            malformed.append(run)
    return dict(schemaVersion=1, operations=operations, undated=undated,
                native=[dict(owner=k[0],lane=k[1],**dict(v,runs=sorted(v['runs']),failedRuns=sorted(v['failedRuns']))) for k,v in sorted(native.items())],
                phases=phases, malformed=malformed,
                limits='Legacy results lack source fingerprints/resources; timings are observations for the declared host. Retries retain every failure.')


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output',type=Path)
    args=parser.parse_args()
    value=summarize()
    output=args.output or ROOT/'.build/test-governance/trends.json'
    output=output.absolute()
    if not output.resolve().is_relative_to((ROOT/'.build').resolve()):parser.error('Retain reports under this project .build')
    output.parent.mkdir(parents=True,exist_ok=True)
    output.write_text(json.dumps(value,indent=2)+'\n')
    print('Undated attempts:', dict(Counter(r['status'] for r in value['undated'])))
    print(f'Test governance trends: {output}; {len(value["operations"])} source/operation groups, {len(value["native"])} owner/lane groups')


if __name__=='__main__':main()
