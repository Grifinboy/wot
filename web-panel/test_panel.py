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


class TerminalInputTests(unittest.TestCase):
    def setUp(self):
        self.sent = []
        patcher = patch.object(panel, "tmux", side_effect=lambda *a, **k: self.sent.append(a) or subprocess.CompletedProcess([], 0, "", ""))
        patcher.start()
        self.addCleanup(patcher.stop)

    def test_text_and_keys_are_batched(self):
        panel.terminal_send([{"t": "ls"}, {"t": " -la"}, {"k": "Enter"}, {"k": "C-c"}])
        sends = [a for a in self.sent if a[0] == "send-keys"]
        self.assertEqual(sends[0][-1], "ls -la")
        self.assertEqual(sends[1][-2:], ("Enter", "C-c"))

    def test_unknown_key_rejected(self):
        with self.assertRaises(panel.PanelError):
            panel.terminal_send([{"k": "run-shell"}])

    def test_control_characters_rejected(self):
        with self.assertRaises(panel.PanelError):
            panel.terminal_send([{"t": "a\x1b[2J"}])

    def test_empty_or_wrong_type_rejected(self):
        for bad in ([], "ls", [{"t": ""}], [None]):
            with self.assertRaises(panel.PanelError):
                panel.terminal_send(bad)


if __name__ == "__main__":
    unittest.main()
