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
