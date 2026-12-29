import json
import hashlib
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import Mock, patch

import probe_support
import run_full_settings


class ProbeFailureTests(unittest.TestCase):
    def test_exit_before_ready_is_failure(self):
        process = Mock(returncode=1)
        process.poll.return_value = 1
        with tempfile.TemporaryDirectory() as directory:
            with self.assertRaisesRegex(RuntimeError, "Process exited"):
                probe_support.wait_file(Path(directory) / "ready.json", process)

    def test_reported_helper_failure_does_not_wait_for_readiness_deadline(self):
        process = Mock(); process.poll.return_value = None
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "failure.json").write_text(json.dumps(dict(message="invalid fixture")))
            with self.assertRaisesRegex(RuntimeError, "Integration failed: invalid fixture"):
                probe_support.wait_file(root / "helper-saved.json", process)

    def test_missing_ready_has_deadline(self):
        process = Mock()
        process.poll.return_value = None
        with tempfile.TemporaryDirectory() as directory:
            with self.assertRaisesRegex(RuntimeError, "Timed out"):
                probe_support.wait_file(Path(directory) / "ready.json", process, timeout=0)

    def test_cleanup_escalates_only_its_process(self):
        process = Mock()
        process.poll.return_value = None
        process.wait.side_effect = [subprocess.TimeoutExpired("probe", 5), 0]
        probe_support.stop(process)
        process.terminate.assert_called_once()
        process.kill.assert_called_once()
        self.assertEqual(process.wait.call_count, 2)

    def test_cleanup_does_not_signal_an_exited_process(self):
        process = Mock()
        process.poll.return_value = 0
        probe_support.stop(process)
        process.terminate.assert_not_called()
        process.kill.assert_not_called()

    def test_incomplete_memory_output_is_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "vmmap.txt"
            path.write_text("vmmap capture interrupted\n")
            with patch.object(probe_support, "command"):
                with self.assertRaisesRegex(RuntimeError, "Missing physical footprint"):
                    probe_support.footprint(1234, path)


class FullSettingsCleanupTests(unittest.TestCase):
    def test_exited_helper_waits_for_endpoint_cleanup(self):
        host = Mock()
        host.poll.return_value = None
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            status = {"helperPID": 0, "subscriptions": 0,
                      "endpointDirectory": "/temporary/owned-endpoint"}
            path = root / "host-status.json"
            path.write_text(json.dumps(status))
            def complete_cleanup(_):
                status["endpointDirectory"] = ""
                path.write_text(json.dumps(status))
            with patch.object(run_full_settings.time, "sleep", side_effect=complete_cleanup) as pause:
                self.assertEqual(run_full_settings.wait_closed(root, host)["endpointDirectory"], "")
            pause.assert_called_once()

    def test_owner_exit_cannot_count_as_clean_helper_close(self):
        host = Mock()
        host.poll.return_value = 0
        with tempfile.TemporaryDirectory() as directory:
            with self.assertRaisesRegex(RuntimeError, "Owner exited"):
                run_full_settings.wait_closed(Path(directory), host)


class IntegrationEvidenceTests(unittest.TestCase):
    def ready(self):
        return dict(fullSettings=True, frames=3, pid=42, assetLoads=1,
                    viewportWidth=624, viewportHeight=400, projectedCorners=4)

    def test_loaded_renderer_and_matching_helper_are_required(self):
        run_full_settings.validate_readiness(self.ready(), dict(helperPID=42))
        for field, value in [("viewportWidth", 0), ("viewportHeight", float("nan")),
                             ("projectedCorners", 3), ("assetLoads", 0), ("pid", 43)]:
            with self.subTest(field=field):
                ready = self.ready(); ready[field] = value
                with self.assertRaises(RuntimeError):
                    run_full_settings.validate_readiness(ready, dict(helperPID=42))
        ready = self.ready(); del ready["projectedCorners"]
        with self.assertRaises(RuntimeError):
            run_full_settings.validate_readiness(ready, dict(helperPID=42))

    def test_dismissal_requires_both_actual_callbacks_and_retention_release(self):
        proof = dict(oldCallbackObserved=True, newSessionPreserved=True,
                     newDismissalCompleted=True, newSessionReleased=True)
        self.assertEqual(run_full_settings.validate_ring_dismissal(proof), proof)
        for key in proof:
            for value in (False, None, 1):
                with self.subTest(key=key, value=value):
                    invalid = dict(proof); invalid[key] = value
                    with self.assertRaises(RuntimeError):
                        run_full_settings.validate_ring_dismissal(invalid)
            invalid = dict(proof); del invalid[key]
            with self.assertRaises(RuntimeError):
                run_full_settings.validate_ring_dismissal(invalid)

    def test_exit_alone_cannot_prove_unavailable_owner_rejection(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "config.json").write_bytes(b"original")
            digest = hashlib.sha256(b"original").hexdigest()
            with self.assertRaises(FileNotFoundError):
                run_full_settings.validate_owner_loss(root, digest)
            proof = root / "owner-loss-rejection.json"
            proof.write_text(json.dumps(dict(saveRejected=False, disconnected=True)))
            with self.assertRaisesRegex(RuntimeError, "save rejection"):
                run_full_settings.validate_owner_loss(root, digest)
            proof.write_text(json.dumps(dict(saveRejected=True, confirmRejected=True, disconnected=True)))
            run_full_settings.validate_owner_loss(root, digest)
            (root / "config.json").write_bytes(b"unexpected writer")
            with self.assertRaisesRegex(RuntimeError, "wrote configuration"):
                run_full_settings.validate_owner_loss(root, digest)


if __name__ == "__main__":
    unittest.main()
