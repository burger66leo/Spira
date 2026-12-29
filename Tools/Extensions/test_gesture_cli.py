#!/usr/bin/env python3
"""New gesture grammar rejects invalid writes before connecting to an App."""
import unittest
from test_config_cli import CLIExecutableFixture


class GestureCLIIntegration(CLIExecutableFixture, unittest.TestCase):
    def test_replaced_commands_have_no_aliases(self):
        for verb in ['describe', 'tune', 'reset', 'trigger-defaults']:
            with self.subTest(verb=verb):
                self.reject('gesture', verb)

    def test_global_and_app_targets_conflict(self):
        self.reject('gesture', 'disable', '--global', '--app', 'Resolve', '--edge', 'top')

    def test_nonfinite_patch_is_rejected_before_lookup(self):
        self.reject('gesture', 'set', '--global', '--edge', 'top', '--speed', 'nan')
        self.reject('gesture', 'set', '--global', '--edge', 'top', '--arming-seconds', 'nan')

    def test_preview_and_confirmation_override_conflict(self):
        self.reject('gesture', 'disable', '--global', '--edge', 'top', '--yes', '--preview')

    def test_unrelated_fields_are_not_silently_ignored(self):
        self.reject('gesture', 'list', '--speed', '1.5')
        self.reject('gesture', 'list', '--arming-seconds', '0.27')
        self.reject('gesture', 'show', '--global', '--edge', 'top', '--cursor', 'ignored')

    def test_retired_control_root_cannot_reach_listener(self):
        self.reject('gesture', 'list', '--control-root', '/tmp/obsolete-spira-control')


if __name__ == '__main__':
    unittest.main()
