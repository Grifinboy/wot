"""Regression tests for tmux status parsing, independent of running AzerothCore."""
import subprocess
import unittest
from unittest.mock import patch

import panel


class PaneTests(unittest.TestCase):
    def result(self, stdout="", stderr="", returncode=0):
        return subprocess.CompletedProcess([], returncode, stdout, stderr)

    def test_missing_socket(self):
        with patch.object(panel, "tmux", return_value=self.result(
                stderr="error connecting to /tmp/tmux-1000/chronicles-game (No such file or directory)", returncode=1)):
            self.assertIsNone(panel.pane("worldserver"))

    def test_missing_session(self):
        with patch.object(panel, "tmux", return_value=self.result(
                stdout="chronicles-authserver|0|0|0|42\n")):
            self.assertIsNone(panel.pane("worldserver"))

    def test_running_pane(self):
        with patch.object(panel, "tmux", return_value=self.result(
                stdout="chronicles-worldserver|0|0|0|1234\n")):
            self.assertEqual(panel.pane("worldserver"), (False, 1234))

    def test_dead_pane_without_pid(self):
        with patch.object(panel, "tmux", return_value=self.result(
                stdout="chronicles-worldserver|0|0|1|\n")):
            self.assertEqual(panel.pane("worldserver"), (True, 0))

    def test_empty_success(self):
        with patch.object(panel, "tmux", return_value=self.result()):
            self.assertIsNone(panel.pane("worldserver"))

    def test_permission_error_not_treated_as_missing(self):
        with patch.object(panel, "tmux", return_value=self.result(
                stderr="error connecting to socket (Permission denied)", returncode=1)):
            with self.assertRaises(panel.PanelError):
                panel.pane("worldserver")

    def test_malformed_running_pid(self):
        with patch.object(panel, "tmux", return_value=self.result(
                stdout="chronicles-worldserver|0|0|0|\n")):
            with self.assertRaises(panel.PanelError):
                panel.pane("worldserver")


if __name__ == "__main__":
    unittest.main()
