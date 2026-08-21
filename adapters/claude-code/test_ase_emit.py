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


class HookRobustnessTests(unittest.TestCase):
    """The emitter runs as a HOOK, on every prompt and every tool call.

    A non-zero exit or anything on stderr is visible to the user inside their own
    session, so the contract is "fail open, silently, always" — which makes this the
    one place in the project where hostile input is a UX problem and not just a crash.
    """

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.env = dict(os.environ, ASE_HOME=self.temp.name, ASE_PYTHON="/usr/bin/python3")

    def tearDown(self):
        self.temp.cleanup()

    def payloads(self):
        esc, bel = chr(27), chr(7)
        return {
            "empty": "",
            "not json": "this is not json at all",
            "null": "null",
            "array": "[1,2,3]",
            "nested garbage": json.dumps({"session_id": {"a": [1, {"b": None}]}, "cwd": 12}),
            "huge prompt": json.dumps({"session_id": "fz", "cwd": "/tmp",
                                       "prompt": "x" * 900_000}),
            "ansi and control chars": json.dumps({
                "session_id": "fz" + esc + "[31m", "cwd": "/tmp\n\r",
                "prompt": esc + "]0;title" + bel + "hello"}),
            "unicode flood": json.dumps({"session_id": "fz", "cwd": "/tmp",
                                         "prompt": "\U0001F525" * 5000}),
            "path traversal id": json.dumps({"session_id": "../../etc/passwd",
                                             "cwd": "/tmp", "prompt": "hi"}),
            "wrong types": json.dumps({"session_id": 5, "cwd": True, "prompt": ["a", "b"],
                                       "tool_input": "not a dict", "tool_name": 9}),
            "null tool command": json.dumps({"session_id": "fz", "cwd": "/tmp",
                                             "tool_name": "Bash",
                                             "tool_input": {"command": None}}),
        }

    def test_no_payload_can_make_the_hook_fail(self):
        failures = []
        for name, payload in self.payloads().items():
            for event in ("UserPromptSubmit", "PreToolUse", "Stop", "Notification"):
                r = subprocess.run([SCRIPT, event], input=payload, text=True,
                                   env=self.env, capture_output=True, timeout=60)
                if r.returncode != 0 or r.stderr.strip():
                    failures.append((name, event, r.returncode, r.stderr.strip()[:120]))
        self.assertEqual(failures, [], "a hook that fails is visible in the user's session")

    def test_a_session_id_can_never_escape_the_registry_directory(self):
        subprocess.run([SCRIPT, "UserPromptSubmit"], text=True, env=self.env,
                       capture_output=True, timeout=30,
                       input=json.dumps({"session_id": "../../etc/passwd",
                                         "cwd": "/tmp", "prompt": "hi"}))
        sessions = os.path.join(self.temp.name, "sessions")
        written = os.listdir(sessions) if os.path.isdir(sessions) else []
        for name in written:
            self.assertNotIn("..", name)
            self.assertNotIn("/", name)
        # Sanitised, not dropped: the session is still recorded, just under a safe name.
        self.assertIn("etcpasswd.json", written)

    def test_control_characters_are_stripped_from_the_filename(self):
        subprocess.run([SCRIPT, "UserPromptSubmit"], text=True, env=self.env,
                       capture_output=True, timeout=30,
                       input=json.dumps({"session_id": "fz" + chr(27) + "[31m",
                                         "cwd": "/tmp", "prompt": "hi"}))
        written = os.listdir(os.path.join(self.temp.name, "sessions"))
        self.assertIn("fz31m.json", written)
        for name in written:
            self.assertTrue(all(ch.isprintable() for ch in name), name)


class WaitingLineTests(unittest.TestCase):
    """The line you read when a cube turns amber.

    Real examples from the owner's rail: "Needs input for: Running TaskCreate" and
    "Needs input for: Yes — everything for this batch is done and waiting on you." One
    names a tool call, the other answers a question you can no longer see. Neither says
    why the session is waiting on you.
    """

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.env = dict(os.environ, ASE_HOME=self.temp.name, ASE_PYTHON="/usr/bin/python3")
        self.session = "waiting-line-session"

    def tearDown(self):
        self.temp.cleanup()

    def emit(self, event, **payload):
        body = {"session_id": self.session, "cwd": "/tmp/perch-waiting"}
        body.update(payload)
        subprocess.run([SCRIPT, event], input=json.dumps(body), text=True,
                       env=self.env, check=True, capture_output=True)
        with open(os.path.join(self.temp.name, "sessions", self.session + ".json")) as h:
            return json.load(h)

    def test_the_waiting_line_names_the_request_not_the_last_tool_call(self):
        self.emit("UserPromptSubmit", prompt="Add the placement picker to settings")
        self.emit("PreToolUse", tool_name="TaskCreate", tool_input={})
        waiting = self.emit("Notification", message="Claude is waiting for your input")
        self.assertEqual(waiting["event"], "needs_input")
        self.assertEqual(waiting["summary"],
                         "Needs input for: Add the placement picker to settings")
        self.assertNotIn("TaskCreate", waiting["summary"])

    def test_the_request_survives_many_intervening_events(self):
        self.emit("UserPromptSubmit", prompt="Fix the notch weld")
        for _ in range(4):
            self.emit("PreToolUse", tool_name="Bash", tool_input={"command": "swift build"})
            self.emit("PostToolUse", tool_name="Bash", tool_input={"command": "swift build"})
        waiting = self.emit("Notification", message="")
        self.assertEqual(waiting["summary"], "Needs input for: Fix the notch weld")

    def test_a_new_request_replaces_the_old_one(self):
        self.emit("UserPromptSubmit", prompt="First thing")
        self.emit("UserPromptSubmit", prompt="Actually do the second thing")
        waiting = self.emit("Notification", message="")
        self.assertEqual(waiting["summary"], "Needs input for: Actually do the second thing")

    def test_wrapper_text_never_becomes_the_remembered_request(self):
        caveat = ("<local-command-caveat>Caveat: The messages below were generated by "
                  "the user.</local-command-caveat>")
        self.emit("UserPromptSubmit", prompt=caveat)
        record = self.emit("PreToolUse", tool_name="Bash", tool_input={"command": "ls"})
        self.assertNotIn("Caveat", record.get("task", ""))
        self.assertNotIn("local-command", record.get("task", ""))

    def test_an_explicit_permission_request_still_wins(self):
        # A real approval prompt already says exactly what is being asked; the
        # remembered request must not displace it.
        self.emit("UserPromptSubmit", prompt="Ship the release")
        waiting = self.emit("PermissionRequest", tool_name="Bash",
                            tool_input={"command": "git push"})
        self.assertEqual(waiting["summary"], "Approve Bash: git push")

    def test_a_signoff_falls_back_to_the_request(self):
        self.emit("UserPromptSubmit", prompt="Make the rail overflow into a pip")
        stopped = self.emit("Stop", last_assistant_message="Done! Anything else?")
        self.assertEqual(stopped["summary"], "Make the rail overflow into a pip")


class CommandsAreNotPathsTests(unittest.TestCase):
    """A command that begins with a path is still a command.

    Shipped and then caught in production an hour later: the rail read
    "Running .agen…" for a python one-liner, because the path-shortening shortcut ran
    `basename` on the whole command and split at the last slash ANYWHERE in it.
    """

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.env = dict(os.environ, ASE_HOME=self.temp.name, ASE_PYTHON="/usr/bin/python3")
        self.session = "command-path-session"

    def tearDown(self):
        self.temp.cleanup()

    def emit(self, event, **payload):
        body = {"session_id": self.session, "cwd": "/tmp/perch-cmd"}
        body.update(payload)
        subprocess.run([SCRIPT, event], input=json.dumps(body), text=True,
                       env=self.env, check=True, capture_output=True)
        with open(os.path.join(self.temp.name, "sessions", self.session + ".json")) as h:
            return json.load(h)

    def test_a_command_starting_with_a_path_keeps_its_shape(self):
        record = self.emit("PreToolUse", tool_name="Bash", tool_input={
            "command": "/usr/bin/python3 -c \"open('~/.agents/sessions/x.json')\""})
        # The bug's signature was the summary STARTING mid-path — "Running .agen…" —
        # because basename() split at the last slash in the whole command. The path
        # appearing later in the line is just the command's own text, which is correct.
        self.assertTrue(record["summary"].startswith("Running /usr/bin/python3"),
                        record["summary"])
        self.assertFalse(record["summary"].startswith("Running ."), record["summary"])

    def test_a_tilde_command_keeps_its_shape(self):
        record = self.emit("PreToolUse", tool_name="Bash",
                           tool_input={"command": "~/.agents/bin/perch-claude-hook status"})
        self.assertTrue(record["summary"].startswith("Running ~/.agents/bin"),
                        record["summary"])

    def test_a_real_file_path_is_still_shortened_to_its_leaf(self):
        record = self.emit("PreToolUse", tool_name="Edit", tool_input={
            "file_path": "/Users/x/dev/perch/app/Sources/Perch/RailWindow.swift"})
        self.assertEqual(record["summary"], "Editing RailWindow.swift")
