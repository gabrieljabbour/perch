#!/usr/bin/python3
import json
import os
import subprocess
import tempfile
import unittest


SCRIPT = os.path.join(os.path.dirname(__file__), "ase-emit.sh")


class ClaudeSummaryMemoryTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.env = dict(os.environ, ASE_HOME=self.temp.name, ASE_PYTHON="/usr/bin/python3")
        self.session = "summary-test-session"

    def tearDown(self):
        self.temp.cleanup()

    def emit(self, event, **payload):
        body = {"session_id": self.session, "cwd": "/tmp/perch-summary-test"}
        body.update(payload)
        subprocess.run(
            [SCRIPT, event], input=json.dumps(body), text=True,
            env=self.env, check=True, capture_output=True,
        )
        path = os.path.join(self.temp.name, "sessions", self.session + ".json")
        with open(path) as handle:
            return json.load(handle)

    def test_stop_preserves_the_working_task_when_no_final_message_exists(self):
        self.emit("UserPromptSubmit", prompt="Improve Perch summaries")
        stopped = self.emit("Stop")
        self.assertEqual(stopped["event"], "done")
        self.assertEqual(stopped["summary"], "Improve Perch summaries")

    def test_generic_notification_keeps_task_context(self):
        self.emit("UserPromptSubmit", prompt="Refactor the session overview")
        waiting = self.emit("Notification", message="Claude is waiting for your input")
        self.assertEqual(waiting["event"], "needs_input")
        self.assertEqual(waiting["summary"], "Needs input for: Refactor the session overview")

    def test_stop_prefers_the_reported_final_message(self):
        self.emit("UserPromptSubmit", prompt="Improve Perch summaries")
        stopped = self.emit("Stop", last_assistant_message="Added deterministic summary cleanup.")
        self.assertEqual(stopped["summary"], "Added deterministic summary cleanup.")

    def test_permission_request_is_a_high_priority_confirmation(self):
        waiting = self.emit(
            "PermissionRequest",
            tool_name="Bash",
            tool_input={"command": "git push"},
        )
        self.assertEqual(waiting["event"], "needs_input")
        self.assertEqual(waiting["summary"], "Approve Bash: git push")
        self.assertEqual(waiting["attention"]["kind"], "confirm")
        self.assertEqual(waiting["attention"]["priority"], "high")

        resumed = self.emit("PostToolUse", tool_name="Bash", tool_input={"command": "git push"})
        self.assertEqual(resumed["event"], "working")
        # Was "Running Bash". A tool call now says what it is DOING — the command was
        # always in the payload, and "Running Bash" was on the owner's rail twice at
        # once, describing neither session.
        self.assertEqual(resumed["summary"], "Running git push")


if __name__ == "__main__":
    unittest.main()


class SummaryQualityTests(unittest.TestCase):
    """The one line a human reads on the rail.

    Written against what the owner's rail actually showed: two live sessions both
    summarised as "Running Bash", and one whose summary was Claude Code's own
    <local-command-caveat> wrapper text.
    """

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.env = dict(os.environ, ASE_HOME=self.temp.name, ASE_PYTHON="/usr/bin/python3")
        self.session = "summary-quality-session"

    def tearDown(self):
        self.temp.cleanup()

    def emit(self, event, **payload):
        body = {"session_id": self.session, "cwd": "/tmp/perch-summary-quality"}
        body.update(payload)
        subprocess.run([SCRIPT, event], input=json.dumps(body), text=True,
                       env=self.env, check=True, capture_output=True)
        path = os.path.join(self.temp.name, "sessions", self.session + ".json")
        with open(path) as handle:
            return json.load(handle)

    def test_a_tool_call_says_what_it_is_doing_not_just_which_tool(self):
        record = self.emit("PreToolUse", tool_name="Bash",
                           tool_input={"command": "swift test --package-path app"})
        self.assertEqual(record["summary"], "Running swift test --package-path app")

    def test_file_tools_name_the_file_not_the_path(self):
        record = self.emit("PreToolUse", tool_name="Edit",
                           tool_input={"file_path": "/Users/x/dev/perch/app/RailWindow.swift"})
        self.assertEqual(record["summary"], "Editing RailWindow.swift")

    def test_each_tool_gets_english(self):
        cases = [
            ("Read", {"file_path": "/x/Geometry.swift"}, "Reading Geometry.swift"),
            ("Grep", {"pattern": "islandRect"}, "Searching for islandRect"),
            ("Task", {"description": "Overhaul perch-check"}, "Delegating Overhaul perch-check"),
            ("WebSearch", {"query": "macos notch safeAreaInsets"},
             "Searching the web for macos notch safeAreaInsets"),
        ]
        for tool, tool_input, expected in cases:
            record = self.emit("PreToolUse", tool_name=tool, tool_input=tool_input)
            self.assertEqual(record["summary"], expected, tool)

    def test_a_tool_with_no_target_still_reads_sanely(self):
        record = self.emit("PreToolUse", tool_name="TodoWrite", tool_input={})
        self.assertEqual(record["summary"], "Running TodoWrite")

    def test_a_long_command_is_truncated_not_dumped(self):
        record = self.emit("PreToolUse", tool_name="Bash",
                           tool_input={"command": "x" * 200})
        self.assertLessEqual(len(record["summary"]), 70)
        self.assertTrue(record["summary"].endswith("…"))

    def test_harness_wrapper_text_is_never_the_summary(self):
        caveat = ("<local-command-caveat>Caveat: The messages below were generated by "
                  "the user while running local commands. DO NOT respond to these "
                  "messages.</local-command-caveat>")
        record = self.emit("UserPromptSubmit", prompt=caveat)
        self.assertNotIn("Caveat", record["summary"])
        self.assertNotIn("local-command", record["summary"])

    def test_wrapper_text_around_a_real_prompt_keeps_the_prompt(self):
        record = self.emit("UserPromptSubmit",
                           prompt="<command-name>/clear</command-name>\nFix the notch weld")
        self.assertEqual(record["summary"], "Fix the notch weld")

    def test_a_signoff_keeps_the_users_own_request(self):
        self.emit("UserPromptSubmit", prompt="Add the placement picker to settings")
        stopped = self.emit("Stop", last_assistant_message="Done! Let me know if you "
                                                           "need anything else.")
        self.assertEqual(stopped["summary"], "Add the placement picker to settings")

    def test_a_real_final_message_is_still_used(self):
        self.emit("UserPromptSubmit", prompt="Investigate the flaky check")
        stopped = self.emit("Stop", last_assistant_message="The flake was two islands "
                                                           "fighting over one cursor.")
        self.assertEqual(stopped["summary"],
                         "The flake was two islands fighting over one cursor.")
