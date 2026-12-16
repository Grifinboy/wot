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


class StoryEditorTests(unittest.TestCase):
    """Схемы глав: проверка и запись .story на копии главы 1 за Орду."""

    def setUp(self):
        import json
        import tempfile
        from pathlib import Path
        self.tmp = tempfile.TemporaryDirectory()
        self.repo = Path(self.tmp.name)
        (self.repo / "lua/server/stories").mkdir(parents=True)
        (self.repo / "lua/server/chapters/points").mkdir(parents=True)
        (self.repo / "lua/server/scenes").mkdir(parents=True)
        self.story = {
            "id": "t1", "title": "Тест", "team": "horde", "map": 269, "scene": "t1",
            "points": [{"name": "swamp"}], "enemies": {"croc": {"entry": 1}},
            "stages": [
                {"id": "a", "rules": [{"when": {"type": "start"}, "do": [
                    {"type": "wave", "name": "w1", "units": [{"enemy": "croc", "count": 2}], "from": "swamp"}]},
                    {"when": {"type": "wave_cleared", "wave": "w1"}, "do": [{"type": "stage", "id": "b"}]}]},
                {"id": "b", "rules": [{"when": {"type": "start"}, "do": [{"type": "finish"}]}]},
            ]}
        (self.repo / "lua/server/stories/t1.story").write_text(json.dumps(self.story, ensure_ascii=False), "utf-8")
        (self.repo / "lua/server/chapters/points/t1.points").write_text('return {\n    ["swamp"] = { x = 1 },\n}\n', "utf-8")
        (self.repo / "lua/server/scenes/t1.scene").write_text('return { npcs = { { entry = 1, tag = "grosh" } } }', "utf-8")

    def tearDown(self):
        self.tmp.cleanup()

    def test_list_and_load(self):
        import story_editor as se
        self.assertEqual([s["id"] for s in se.list_stories(self.repo)], ["t1"])
        self.assertEqual(se.load_story(self.repo, "t1")["title"], "Тест")
        r = se.refs(self.repo, self.story)
        self.assertEqual(r["placed"], ["swamp"])
        self.assertEqual(r["sceneTags"], ["grosh"])

    def test_validate_ok(self):
        import story_editor as se
        self.assertEqual(se.validate(self.story), ([], []))

    def test_bad_stage_jump_blocks_save(self):
        import story_editor as se
        self.story["stages"][1]["rules"][0]["do"] = [{"type": "stage", "id": "nope"}]
        with self.assertRaises(se.StoryError):
            se.save_story(self.repo, "t1", self.story)

    def test_warnings_and_save(self):
        import story_editor as se
        self.story["stages"][0]["rules"][1]["when"]["wave"] = "w9"
        warnings = se.save_story(self.repo, "t1", self.story)
        self.assertTrue(any("w9" in w for w in warnings))
        self.assertEqual(se.load_story(self.repo, "t1")["stages"][0]["rules"][1]["when"]["wave"], "w9")

    def test_bad_id(self):
        import story_editor as se
        with self.assertRaises(se.StoryError):
            se.load_story(self.repo, "../etc/passwd")

    def test_real_horde_chapter(self):
        import json
        import os
        import story_editor as se
        path = os.environ.get("WOT_STORY")
        if not path:
            self.skipTest("WOT_STORY не задан")
        errors, warnings = se.validate(json.loads(open(path, encoding="utf-8").read()))
        self.assertEqual(errors, [])
        self.assertEqual(warnings, [])
