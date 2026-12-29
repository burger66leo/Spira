import unittest
from report import summarize, render


def document(events, dropped=0):
    return dict(schemaVersion=1, runID='test', clock='uptime', os='test', dropped=dropped, events=events)


def event(phase, time, identity=1, **extra):
    return dict(trace=dict(id=identity, start=1), phase=phase, time=time, **extra)


class LatencyReportTests(unittest.TestCase):
    def test_adjacent_costs_sum_without_parallel_dismissal(self):
        result = summarize(document([event('callback', 1), event('engineBegin', 1.001),
            event('engineEnd', 1.002), event('decision', 1.002, route='dial', outcome='action'),
            event('mainQueued', 1.003), event('mainStarted', 1.004), event('dismissBegin', 1.004),
            event('eligibility', 1.005), event('submitted', 1.006), event('dismissEnd', 1.444)]))
        row = result['samples'][0]
        self.assertAlmostEqual(row['metrics']['inputToSubmitMs'], 6)
        self.assertAlmostEqual(sum(row['stages'].values()), 6)
        self.assertAlmostEqual(sum(row['shares'].values()), 100)
        self.assertIsNone(result['groups']['dial']['metrics']['inputToSubmitMs']['p99'])

    def test_warmup_cancel_unobserved_overflow_and_failed_are_not_fast_success(self):
        result = summarize(document([event('decision', 1, route='edge', outcome='warmup'),
            event('decision', 1, 2, route='edge', outcome='action'), event('submitted', 1.02, 2),
            event('decision', 1, 3, route='edge', outcome='cancelled')], 1), document([]))
        self.assertTrue(result['incomplete'])
        self.assertEqual(result['groups']['edge']['attempts'], 2)
        self.assertEqual(result['groups']['edge']['outcomes'], {'unobserved': 1, 'cancelled': 1})

    def test_receive_can_precede_post_return_and_clock_invalidates_negative(self):
        source = document([event('decision', 1, route='edge', outcome='action'), event('submitted', 1.02)])
        result = summarize(source, document([event('stateObserved', 1.01)]))
        self.assertAlmostEqual(result['samples'][0]['metrics']['stateObservedMs'], 10)
        invalid = summarize(source, document([event('stateObserved', .9)]))
        self.assertEqual(invalid['samples'][0]['outcome'], 'invalidClock')
        self.assertEqual(invalid['samples'][0]['metrics'], {})

    def test_replaced_continuous_input_is_not_zero_latency_write(self):
        result = summarize(document([event('scalarQueued', 1), event('scalarReplaced', 1.01)]))
        self.assertEqual(result['samples'][0]['outcome'], 'coalesced')
        self.assertFalse(result['samples'][0]['metrics'])

    def test_html_escapes_embedded_trace_text(self):
        result = summarize(document([event('decision', 1, route='</script><script>bad()', outcome='cancelled')]))
        self.assertNotIn('</script><script>bad()', render(result))

    def test_native_readback_and_contact_ready_have_separate_denominators(self):
        result = summarize(document([event('engineEnd', 1.01, contact='c'),
            event('ready', 1.02, contact='c'),
            event('decision', 1.03, 2, contact='c', route='edge', outcome='action'),
            event('workerQueued', 1.04, 2), event('workerStarted', 1.05, 2),
            event('updateBegin', 1.06, 2), event('updateEnd', 1.07, 2), event('stateObserved', 1.08, 2)]))
        row = result['samples'][0]
        self.assertEqual(row['costEndpoint'], 'stateObserved')
        self.assertAlmostEqual(row['metrics']['contactToReadyMs'], 20)
        self.assertAlmostEqual(sum(row['stages'].values()), 80)
        self.assertEqual(row['outcome'], 'stateObserved')

    def test_noop_and_failed_updates_are_not_reported_as_device_writes(self):
        result = summarize(document([event('scalarQueued', 1), event('updateEnd', 1.01, outcome='accepted'),
            event('scalarQueued', 1, 2), event('updateEnd', 1.01, 2, outcome='failed')]))
        self.assertEqual(result['samples'][0]['outcome'], 'acceptedNoOp')
        self.assertEqual(result['samples'][1]['outcome'], 'failedUpdate')

    def test_invalid_clock_cannot_be_overwritten_by_scalar_outcome(self):
        result = summarize(document([event('scalarQueued', 1), event('updateEnd', .9, outcome='accepted')]))
        self.assertEqual(result['samples'][0]['outcome'], 'invalidClock')
        self.assertFalse(result['samples'][0]['metrics'])

    def test_effect_phase_shares_use_observed_total_and_allow_concurrent_receive(self):
        source = document([event('decision', 1.01, route='dial', outcome='action'),
            event('providerBegin', 1.02), event('submitted', 1.04)])
        for observed in [1.03, 1.08]:
            result = summarize(source, document([event('stateObserved', observed)]))
            row = result['samples'][0]
            self.assertAlmostEqual(sum(row['effectStages'].values()), (observed - 1) * 1000)
            self.assertAlmostEqual(sum(row['effectShares'].values()), 100)
            self.assertTrue(all(value >= 0 for value in row['effectStages'].values()))

    def test_clock_metadata_mismatch_is_rejected(self):
        receiver = document([]); receiver['clock'] = 'other'
        with self.assertRaises(ValueError):
            summarize(document([]), receiver)


if __name__ == '__main__':
    unittest.main()
