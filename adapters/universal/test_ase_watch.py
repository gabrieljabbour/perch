#!/usr/bin/python3
import importlib.machinery
import json
import os
import tempfile
import unittest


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

    def test_amplifier_keeps_task_when_generic_tool_and_idle_events_follow(self):
        path = self.write_jsonl([
            {"event": "prompt:submit", "data": {"prompt": "Improve session summaries"}},
            {"event": "tool:pre", "data": {"tool_name": "todo", "tool_input": {}}},
            {"event": "execution:end", "data": {}},
        ])
        harness = watcher.Amplifier()
        harness._head_cache[path] = ("amp-session", "/tmp/project")
        observation = harness.observe(path)
        self.assertEqual(observation.event, "idle")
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
        self.assertEqual(observation.event, "idle")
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
        self.assertEqual(completed.event, "idle")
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


if __name__ == "__main__":
    unittest.main()
