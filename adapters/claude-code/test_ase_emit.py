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
        self.assertEqual(resumed["summary"], "Running Bash")


if __name__ == "__main__":
    unittest.main()
