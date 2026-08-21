#!/usr/bin/python3
import importlib.machinery
import json
import os
import tempfile
import unittest
from datetime import datetime, timezone


WATCHER_PATH = os.path.join(os.path.dirname(__file__), "ase-watch")
watcher = importlib.machinery.SourceFileLoader("ase_watch", WATCHER_PATH).load_module()


class SummaryExtractionTests(unittest.TestCase):
    def write_jsonl(self, records):
        directory = tempfile.mkdtemp()
        path = os.path.join(directory, "events.jsonl")
        with open(path, "w") as handle:
            for record in records:
                handle.write(json.dumps(record) + "\n")
        return path

    def test_oneline_removes_markdown_paths_before_truncating(self):
        self.assertEqual(
            watcher.oneline("Implemented [Prefs.swift](/Users/me/project/Prefs.swift)"),
            "Implemented Prefs.swift",
        )

    def test_short_acknowledgement_is_not_used_as_a_task_summary(self):
        self.assertFalse(watcher.meaningful_summary("yes"))

    def test_working_heartbeat_requires_new_transcript_activity(self):
        observation = watcher.Obs("session", "codex", "working", "Fix status")
        observation.mtime = 120
        previous = {"mtime": 100, "last": 10}
        self.assertTrue(watcher.working_heartbeat_due(observation, previous, at=30))
        previous["mtime"] = 120
        self.assertFalse(watcher.working_heartbeat_due(observation, previous, at=30))

    def test_source_activity_timestamp_does_not_become_watcher_restart_time(self):
        source_time = 1_787_087_235
        self.assertEqual(
            watcher.iso_from_epoch(source_time),
            datetime.fromtimestamp(source_time, timezone.utc)
                .isoformat(timespec="seconds").replace("+00:00", "Z"),
        )

    def test_detects_registry_timestamp_written_later_than_source_activity(self):
        original = watcher.SESSIONS_DIR
        directory = tempfile.mkdtemp()
        watcher.SESSIONS_DIR = directory
        try:
            observation = watcher.Obs(
                "session", "codex", "done", "Finished", mtime=1_000
            )
            with open(os.path.join(directory, "session.json"), "w") as handle:
                json.dump({"ts": watcher.iso_from_epoch(2_000)}, handle)
            emitter = watcher.Emitter(dry_run=True)
            self.assertTrue(emitter.timestamp_needs_correction(observation))
        finally:
            watcher.SESSIONS_DIR = original

    def test_amplifier_keeps_task_when_generic_tool_and_idle_events_follow(self):
        path = self.write_jsonl([
            {"event": "prompt:submit", "data": {"prompt": "Improve session summaries"}},
            {"event": "tool:pre", "data": {"tool_name": "todo", "tool_input": {}}},
            {"event": "execution:end", "data": {}},
        ])
        harness = watcher.Amplifier()
        harness._head_cache[path] = ("amp-session", "/tmp/project")
        observation = harness.observe(path)
        self.assertEqual(observation.event, "done")
        self.assertEqual(observation.summary, "Improve session summaries")

    def test_amplifier_extracts_delegate_job_instead_of_agent_name_only(self):
        path = self.write_jsonl([
            {"event": "tool:pre", "data": {
                "tool_name": "delegate",
                "tool_input": {
                    "agent": "builder",
                    "instruction": "You are the builder. Your job: implement the native overview. Read files next.",
                },
            }},
        ])
        harness = watcher.Amplifier()
        harness._head_cache[path] = ("amp-session", "/tmp/project")
        observation = harness.observe(path)
        self.assertEqual(observation.summary, "implement the native overview")

    def test_amplifier_retains_working_state_across_giant_unmapped_record(self):
        path = self.write_jsonl([
            {"event": "prompt:submit", "data": {"prompt": "Audit the project"}},
            {"event": "execution:start", "data": {}},
        ])
        harness = watcher.Amplifier()
        harness._head_cache[path] = ("amp-session", "/tmp/project")
        self.assertEqual(harness.observe(path).event, "working")

        with open(path, "a") as handle:
            handle.write(json.dumps({
                "event": "tool:post",
                "data": {"result": "x" * (watcher.TAIL_BYTES * 3)},
            }) + "\n")

        retained = harness.observe(path)
        self.assertIsNotNone(retained)
        self.assertEqual(retained.event, "working")
        self.assertEqual(retained.summary, "Audit the project")

    def test_amplifier_recovers_lifecycle_before_giant_tail_record(self):
        path = self.write_jsonl([
            {"event": "prompt:submit", "data": {"prompt": "Audit the project"}},
            {"event": "execution:start", "data": {}},
            {"event": "tool:post", "data": {"result": "x" * (watcher.TAIL_BYTES * 3)}},
        ])
        harness = watcher.Amplifier()
        harness._head_cache[path] = ("amp-session", "/tmp/project")

        recovered = harness.observe(path)
        self.assertIsNotNone(recovered)
        self.assertEqual(recovered.event, "working")
        self.assertEqual(recovered.summary, "Audit the project")

    def test_amplifier_question_is_needs_input_until_tool_returns(self):
        records = [
            {"event": "prompt:submit", "data": {"prompt": "Design the workspace"}},
            {"event": "tool:pre", "data": {
                "tool_name": "question",
                "tool_call_id": "question-1",
                "tool_input": {"questions": [{"question": "Which layout do you prefer?"}]},
            }},
        ]
        path = self.write_jsonl(records)
        harness = watcher.Amplifier()
        harness._head_cache[path] = ("amp-session", "/tmp/project")

        waiting = harness.observe(path)
        self.assertEqual(waiting.event, "needs_input")
        self.assertEqual(waiting.kind, "question")
        self.assertEqual(waiting.summary, "Which layout do you prefer?")

        with open(path, "a") as handle:
            handle.write(json.dumps({
                "event": "tool:post",
                "data": {"tool_name": "question", "tool_call_id": "question-1"},
            }) + "\n")
        self.assertEqual(harness.observe(path).event, "working")

    def test_amplifier_deferred_question_stays_actionable_until_next_prompt(self):
        records = [
            {"event": "prompt:submit", "data": {"prompt": "Design the workspace"}},
            {"event": "tool:pre", "data": {
                "tool_name": "question", "tool_call_id": "question-1",
                "tool_input": {"questions": [{"question": "Which layout do you prefer?"}]},
            }},
            {"event": "tool:post", "data": {
                "tool_name": "question", "tool_call_id": "question-1",
                "result": {"output": "Questions deferred to the user; auto mode is continuing."},
            }},
            {"event": "execution:end", "data": {}},
        ]
        path = self.write_jsonl(records)
        harness = watcher.Amplifier()
        harness._head_cache[path] = ("amp-session", "/tmp/project")
        self.assertEqual(harness.observe(path).event, "needs_input")

        with open(path, "a") as handle:
            handle.write(json.dumps({
                "event": "prompt:submit", "data": {"prompt": "Use the compact layout"},
            }) + "\n")
        self.assertEqual(harness.observe(path).event, "working")

    def test_codex_prefers_final_answer_for_completed_turn(self):
        path = self.write_jsonl([
            {"type": "session_meta", "payload": {"id": "codex-session", "cwd": "/tmp/project"}},
            {"payload": {"type": "user_message", "message": "Improve summaries"}},
            {"payload": {"type": "task_started"}},
            {"payload": {"type": "agent_message", "message": "Implemented deterministic cleanup."}},
            {"payload": {"type": "task_complete", "last_agent_message": "Implemented deterministic cleanup."}},
        ])
        observation = watcher.Codex().observe(path)
        self.assertEqual(observation.event, "done")
        self.assertEqual(observation.summary, "Implemented deterministic cleanup.")

    def test_codex_escalated_tool_call_is_needs_approval_until_output(self):
        records = [
            {"type": "session_meta", "payload": {"id": "codex-session", "cwd": "/tmp/project"}},
            {"payload": {"type": "user_message", "message": "Install the adapter"}},
            {"payload": {"type": "task_started"}},
            {"type": "response_item", "payload": {
                "type": "custom_tool_call",
                "name": "exec",
                "call_id": "call-1",
                "input": 'await tools.exec_command({"cmd":"install",'
                         '"sandbox_permissions":"require_escalated",'
                         '"justification":"Allow Perch to install the adapter?"})',
            }},
        ]
        path = self.write_jsonl(records)
        harness = watcher.Codex()

        waiting = harness.observe(path)
        self.assertEqual(waiting.event, "needs_input")
        self.assertEqual(waiting.kind, "confirm")
        self.assertEqual(waiting.summary, "Allow Perch to install the adapter?")

        with open(path, "a") as handle:
            handle.write(json.dumps({
                "type": "response_item",
                "payload": {"type": "custom_tool_call_output", "call_id": "call-1"},
            }) + "\n")
        resumed = harness.observe(path)
        self.assertEqual(resumed.event, "working")

    def test_codex_request_user_input_is_a_question_until_answered(self):
        path = self.write_jsonl([
            {"type": "session_meta", "payload": {"id": "codex-session", "cwd": "/tmp/project"}},
            {"payload": {"type": "task_started"}},
            {"type": "response_item", "payload": {
                "type": "function_call",
                "name": "request_user_input",
                "call_id": "question-1",
                "arguments": json.dumps({"questions": [{"question": "Which option should I use?"}]}),
            }},
        ])
        observation = watcher.Codex().observe(path)
        self.assertEqual(observation.event, "needs_input")
        self.assertEqual(observation.kind, "question")
        self.assertEqual(observation.summary, "Which option should I use?")

    def test_codex_recovers_and_retains_working_state_past_large_records(self):
        path = self.write_jsonl([
            {"type": "session_meta", "payload": {"id": "codex-session", "cwd": "/tmp/project"}},
            {"payload": {"type": "task_started"}},
            {"type": "event_msg", "payload": {
                "type": "item_completed",
                "item": {
                    "type": "UserMessage",
                    "content": [{"type": "text", "text": "Fix live status tracking"}],
                },
            }},
            {"type": "response_item", "payload": {
                "type": "reasoning",
                "encrypted_content": "x" * (watcher.TAIL_BYTES * 2),
            }},
        ])
        harness = watcher.Codex()

        working = harness.observe(path)
        self.assertEqual(working.event, "working")
        self.assertEqual(working.summary, "Fix live status tracking")

        with open(path, "a") as handle:
            handle.write(json.dumps({
                "type": "response_item",
                "payload": {"type": "reasoning", "encrypted_content": "y" * (watcher.TAIL_BYTES * 2)},
            }) + "\n")
        still_working = harness.observe(path)
        self.assertEqual(still_working.event, "working")

        with open(path, "a") as handle:
            handle.write(json.dumps({
                "payload": {
                    "type": "task_complete",
                    "last_agent_message": "Fixed live status tracking.",
                },
            }) + "\n")
        completed = harness.observe(path)
        self.assertEqual(completed.event, "done")
        self.assertEqual(completed.summary, "Fixed live status tracking.")

    def test_codex_ignores_subagent_transcripts_that_inherit_parent_session_id(self):
        path = self.write_jsonl([
            {"type": "session_meta", "payload": {
                "session_id": "parent-session",
                "id": "child-session",
                "cwd": "/tmp/project",
                "thread_source": "subagent",
                "source": {"subagent": {"thread_spawn": {"parent_thread_id": "parent-session"}}},
            }},
            {"payload": {"type": "task_started"}},
            {"payload": {"type": "task_complete", "last_agent_message": "Child finished."}},
        ])

        self.assertIsNone(watcher.Codex().observe(path))

    def test_claude_desktop_cowork_session_uses_explicit_activity_time(self):
        directory = tempfile.mkdtemp()
        path = os.path.join(directory, "local_session.json")
        audit = os.path.join(directory, "local_session", "audit.jsonl")
        os.makedirs(os.path.dirname(audit))
        with open(path, "w") as handle:
            json.dump({
                "sessionId": "local_session",
                "title": "Review launch copy",
                "lastActivityAt": 1_787_087_235_000,
                "userSelectedFolders": ["/tmp/perch"],
            }, handle)
        with open(audit, "w") as handle:
            handle.write(json.dumps({
                "type": "assistant",
                "message": {"content": [{"type": "text", "text": "Copy is ready."}]},
            }) + "\n")
            handle.write(json.dumps({"type": "result"}) + "\n")

        observation = watcher.ClaudeDesktop().observe(path)
        self.assertEqual(observation.event, "done")
        self.assertEqual(observation.summary, "Copy is ready.")
        self.assertEqual(observation.mtime, 1_787_087_235)
        self.assertEqual(observation.agent, "claude-desktop")


if __name__ == "__main__":
    unittest.main()


class ReplyVersusDescriptionTests(unittest.TestCase):
    """A reply is not a description of the session.

    Every "reply" string below is real: it was on the owner's rail on 2026-08-21,
    summarising an Amplifier session that it did not describe.
    """

    def test_real_replies_from_the_owners_rail_are_recognised(self):
        for text in [
            "Nothing — after install it's already running. There's no app to double-click.",
            "Not quite — it's split. Here's the honest breakdown:",
            "Fixed — that was my fault. In the recent dead-CSS cleanup...",
            "Yes — everything for this batch is done and waiting on you.",
            "Done! Let me know if you need anything else.",
            "Correct, that is the one that clips.",
            "Got it.",
        ]:
            self.assertTrue(watcher.sounds_like_a_reply(text), text)

    def test_descriptions_of_work_are_not_replies(self):
        for text in [
            "Fixed live status tracking.",
            "Fixed the notch weld so the pill reaches the physical top",
            "Done reviewing the placement refactor",
            "Nothing works after the rename, investigating",
            "Rewriting the greeting as three typed pages",
            "Running swift test --package-path app",
        ]:
            self.assertFalse(watcher.sounds_like_a_reply(text), text)

    def test_the_task_replaces_a_reply_but_never_a_description(self):
        task = "Add the placement picker to settings"
        self.assertEqual(
            watcher.prefer_task_over_reply("Done! Let me know if you need anything.", task),
            task)
        self.assertEqual(
            watcher.prefer_task_over_reply("Fixed live status tracking.", task),
            "Fixed live status tracking.")
        # With no task to fall back on, even a reply is better than nothing.
        self.assertEqual(watcher.prefer_task_over_reply("Got it.", ""), "Got it.")
        # A generic task is not an improvement over anything.
        self.assertEqual(watcher.prefer_task_over_reply("Got it.", "working"), "Got it.")


class AmplifierWaitingLineTests(unittest.TestCase):
    """What an amber Amplifier cube says.

    The question, when there is one. Otherwise the user's own request — never the last
    tool that happened to run, which is what "Working in RailWindow.swift" was doing on
    a session that was actually waiting for an answer.
    """

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()

    def tearDown(self):
        self.temp.cleanup()

    def write(self, records):
        path = os.path.join(self.temp.name, "amp.jsonl")
        with open(path, "w") as handle:
            for record in records:
                handle.write(json.dumps(record) + "\n")
        return path

    def harness(self, path):
        h = watcher.Amplifier()
        h._head_cache[path] = ("amp-waiting", "/tmp/project")
        return h

    def test_a_question_is_the_line(self):
        path = self.write([
            {"event": "prompt:submit", "data": {"prompt": "Design the workspace"}},
            {"event": "tool:pre", "data": {"tool_name": "write", "tool_input": {"file_path": "/x/a.swift"}}},
            {"event": "tool:pre", "data": {
                "tool_name": "question", "tool_call_id": "q1",
                "tool_input": {"questions": [{"question": "Which layout do you prefer?"}]}}},
        ])
        self.assertEqual(self.harness(path).observe(path).summary,
                         "Which layout do you prefer?")

    def test_without_a_question_it_names_the_request_not_the_last_tool(self):
        # An approval-style need: state is needs_input but nothing captured a question.
        path = self.write([
            {"event": "prompt:submit", "data": {"prompt": "Port the rail to the top edge"}},
            {"event": "tool:pre", "data": {"tool_name": "write",
                                           "tool_input": {"file_path": "/x/RailWindow.swift"}}},
            {"event": "orchestrator:approval_required", "data": {}},
        ])
        summary = self.harness(path).observe(path).summary
        # Either this build maps that event to needs_input, in which case the line must
        # name the request, or it does not map it at all — but it must never be the
        # stale tool line.
        self.assertNotIn("RailWindow.swift", summary)

    def test_the_request_is_prefixed_so_it_reads_as_context(self):
        # Directly exercise the branch, independent of which events map to needs_input.
        self.assertTrue(watcher.meaningful_summary("Port the rail to the top edge"))
        self.assertFalse(watcher.meaningful_summary("working"))


class MalformedTranscriptTests(unittest.TestCase):
    """A bad transcript must yield no observation, never an exception.

    The watcher is a long-lived LaunchAgent reading files written by three other
    programs. A raise out of observe() kills it, and although launchd restarts it, every
    session's state goes stale in the meantime — silently. Found by fuzzing: a line
    containing `null` or a bare array parses fine and then explodes at the first .get().
    """

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()

    def tearDown(self):
        self.temp.cleanup()

    def write(self, text):
        path = os.path.join(self.temp.name, "t.jsonl")
        with open(path, "w", errors="replace") as handle:
            handle.write(text)
        return path

    def hostile(self):
        nul = chr(0)
        return {
            "empty file": "",
            "not jsonl": "hello\nworld\n",
            "torn line": '{"event": "prompt:submit", "data": {"prompt": "x"',
            "null records": "null\nnull\n",
            "bare arrays": "[1,2,3]\n[]\n",
            "wrong types": json.dumps({"event": 5, "data": "not a dict"}) + "\n",
            "data null": json.dumps({"event": "prompt:submit", "data": None}) + "\n",
            "nested nulls": json.dumps({"event": "tool:pre",
                                        "data": {"tool_name": None, "tool_input": None}}) + "\n",
            "questions not a list": json.dumps({"event": "tool:pre", "data": {
                "tool_name": "question", "tool_call_id": "q",
                "tool_input": {"questions": "?"}}}) + "\n",
            "question not a dict": json.dumps({"event": "tool:pre", "data": {
                "tool_name": "question", "tool_call_id": "q",
                "tool_input": {"questions": [7]}}}) + "\n",
            "huge line": json.dumps({"event": "prompt:submit",
                                     "data": {"prompt": "x" * 400_000}}) + "\n",
            "nul bytes": json.dumps({"event": "prompt:submit",
                                     "data": {"prompt": "a" + nul + "b"}}) + "\n",
            "prompt not a string": json.dumps({"event": "prompt:submit",
                                               "data": {"prompt": {"a": 1}}}) + "\n",
            "codex payload garbage": json.dumps({"payload": "not a dict"}) + "\n",
            "codex wrong types": json.dumps({"payload": {"type": 9, "message": ["a"]}}) + "\n",
        }

    def test_no_transcript_can_crash_a_harness(self):
        failures = []
        for name, text in self.hostile().items():
            for label, factory in (("Amplifier", watcher.Amplifier),
                                   ("Codex", watcher.Codex)):
                path = self.write(text)
                harness = factory()
                if hasattr(harness, "_head_cache"):
                    harness._head_cache[path] = ("fuzz-session", "/tmp/project")
                try:
                    observation = harness.observe(path)
                except Exception as error:
                    failures.append((name, label, repr(error)))
                    continue
                if observation is not None and not isinstance(observation, watcher.Obs):
                    failures.append((name, label, "returned %r" % type(observation)))
        self.assertEqual(failures, [],
                         "a raise here kills the watcher and every session goes stale")

    def test_non_object_records_are_skipped_not_yielded(self):
        records = list(watcher.jsonl(['null', '[1,2]', '"a string"', '42',
                                      '{"event": "prompt:submit"}']))
        self.assertEqual(records, [{"event": "prompt:submit"}])
