"""Regression tests for the structured-file repository parser."""

from __future__ import annotations

import contextlib
import importlib.util
import io
import json
import pathlib
import runpy
import subprocess
import sys
import tempfile
import unittest
from unittest import mock


ROOT = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts"))
import ParseFormats as parser  # noqa: E402


class ParseFormatsTests(unittest.TestCase):
    def test_json_duplicate_pairs_and_semantic_configuration(self) -> None:
        with self.assertRaisesRegex(ValueError, "duplicate JSON key"):
            parser.reject_duplicate_json_pairs([("x", 1), ("x", 2)])
        self.assertEqual(parser.reject_duplicate_json_pairs([("x", 1)]), {"x": 1})
        self.assertEqual(parser.parse_structured_file("settings.json", '{"x": 1}'), "json")
        with self.assertRaisesRegex(ValueError, "approval_policy"):
            parser.validate_semantics("config.toml", {})

    def test_codex_toml_agent_and_hook_semantics(self) -> None:
        valid = {
            "approval_policy": "on-request", "sandbox_mode": "workspace-write",
            "sandbox_workspace_write": {"network_access": True},
            "agents": {"enabled": True, "max_concurrent_threads_per_session": 6},
            "mcp_servers": {"openaiDeveloperDocs": {"url": "https://developers.openai.com/mcp"}},
        }
        parser.validate_semantics("config.toml", valid)
        invalids = [
            {**valid, "sandbox_workspace_write": []},
            {**valid, "sandbox_mode": "read-only"},
            {**valid, "agents": {"enabled": False}},
            {**valid, "mcp_servers": {}},
            {**valid, "model": "pinned"},
        ]
        for value in invalids:
            with self.subTest(value=value), self.assertRaises(ValueError):
                parser.validate_semantics("config.toml", value)
        for relative, value in (("config.toml", []), ("agents/reviewer.toml", [])):
            with self.subTest(relative=relative), self.assertRaisesRegex(ValueError, "TOML table"):
                parser.validate_semantics(relative, value)
        agent = {key: "value" for key in ("name", "description", "model", "model_reasoning_effort", "developer_instructions")}
        agent.update(model="gpt-6-luna", model_reasoning_effort="high")
        parser.validate_semantics("agents/reviewer.toml", agent)
        for key, value in (("model", "unknown"), ("model_reasoning_effort", "extreme"), ("name", "")):
            broken = {**agent, key: value}
            with self.subTest(key=key), self.assertRaises(ValueError):
                parser.validate_semantics("agents/reviewer.toml", broken)

        valid_hook = {
            "hooks": {
                "SessionEnd": [{"hooks": [{"type": "command", "command": "pwsh", "commandWindows": "pwsh", "timeout": 3}]}
                ]
            }
        }
        parser.validate_semantics("hooks/hooks.json", valid_hook)
        bad_hooks = [None, {"hooks": {"FutureEvent": []}}, {"hooks": {"Stop": [None]}},
                     {"hooks": {"Stop": [{"hooks": []}]}},
                     {"hooks": {"Stop": [{"hooks": [{"type": "shell", "command": "pwsh", "commandWindows": "pwsh", "timeout": 1}]}]}},
                     {"hooks": {"Stop": [{"hooks": [{"type": "command", "command": "pwsh", "commandWindows": "pwsh", "timeout": 31}]}]}},
                     {"hooks": {"Stop": [{"hooks": [{"type": "command", "command": " ", "commandWindows": "pwsh", "timeout": 1}]}]}},
                     {"hooks": {"Stop": [{"hooks": [{"type": "command", "commandWindows": "pwsh", "timeout": 1}]}]}},
                     {"hooks": {"SessionEnd": [{"hooks": [{"type": "command", "command": "pwsh", "commandWindows": "pwsh", "timeout": 4}]}]}}]
        for value in bad_hooks:
            with self.subTest(value=value), self.assertRaises(ValueError):
                parser.validate_semantics("hooks/hooks.json", value)

    def test_real_parsers_and_missing_yaml_dependency(self) -> None:
        self.assertEqual(parser.parse_structured_file("settings.toml", "value = 2"), "toml")
        self.assertEqual(parser.parse_structured_file("settings.yaml", "value: 2"), "yaml")
        self.assertEqual(parser.parse_structured_file("settings.xml", "<root />"), "xml")
        with self.assertRaises(ValueError):
            parser.parse_structured_file("settings.ini", "value=2")
        with mock.patch.object(parser, "yaml", None):
            with self.assertRaisesRegex(RuntimeError, "PyYAML"):
                parser.parse_structured_file("settings.yml", "value: 2")
            with tempfile.TemporaryDirectory() as directory:
                result = parser.validate_skill_manifest(pathlib.Path(directory), pathlib.Path(directory) / "SKILL.md")
                self.assertEqual(result["status"], "fail")

    def test_skill_manifest_valid_and_rejected_metadata(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = pathlib.Path(directory)
            skill_dir = root / "skills" / "sample-skill"
            skill_dir.mkdir(parents=True)
            manifest = skill_dir / "SKILL.md"
            valid = "---\nname: sample-skill\ndescription: Test skill\n---\nInstructions.\n"
            manifest.write_text(valid, encoding="utf-8")
            self.assertEqual(parser.validate_skill_manifest(root, manifest)["status"], "pass")
            for content in ("no frontmatter", "---\nname: sample-skill\n---\nbody", "---\n[]\n---\nbody",
                            "---\nname: sample-skill", "---\nname: Sample!\ndescription: Test\n---\nbody",
                            "---\nname: sample-skill\ndescription: " + ("x" * 1025) + "\n---\nbody",
                            "---\nname: wrong\ndescription: Test\n---\nbody", "---\nname: sample-skill\ndescription: Test\n---\n"):
                manifest.write_text(content, encoding="utf-8")
                self.assertEqual(parser.validate_skill_manifest(root, manifest)["status"], "fail")
            invalid_name = root / "skills" / "sample!"
            invalid_name.mkdir()
            invalid_manifest = invalid_name / "SKILL.md"
            invalid_manifest.write_text("---\nname: sample!\ndescription: Test\n---\nbody\n", encoding="utf-8")
            self.assertEqual(parser.validate_skill_manifest(root, invalid_manifest)["status"], "fail")

    def test_repository_validation_and_main_error_paths(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = pathlib.Path(directory)
            (root / "skills" / "sample").mkdir(parents=True)
            (root / "settings.toml").write_text("value = 1\n", encoding="utf-8")
            (root / "settings.json").write_text('{"ok": true}\n', encoding="utf-8")
            (root / "skills" / "sample" / "SKILL.md").write_text("---\nname: sample\ndescription: ok\n---\nbody\n", encoding="utf-8")
            subprocess.run(["git", "init", "--quiet", str(root)], check=True)
            subprocess.run(["git", "-C", str(root), "add", "--all"], check=True)
            report = parser.validate_repository(root)
            self.assertTrue(report["available"])
            self.assertEqual([item["status"] for item in report["results"]], ["pass", "pass", "pass"])
            (root / "settings.json").write_text("{bad", encoding="utf-8")
            subprocess.run(["git", "-C", str(root), "add", "settings.json"], check=True)
            self.assertIn("fail", [item["status"] for item in parser.validate_repository(root)["results"]])
            (root / "broken.xml").write_text("<root>", encoding="utf-8")
            subprocess.run(["git", "-C", str(root), "add", "broken.xml"], check=True)
            self.assertIn("fail", [item["status"] for item in parser.validate_repository(root)["results"]])

            with mock.patch.object(parser, "yaml", None):
                self.assertFalse(parser.validate_repository(root)["available"])
        with tempfile.TemporaryDirectory() as directory:
            root = pathlib.Path(directory)
            (root / "skills" / "sample").mkdir(parents=True)
            (root / "skills" / "sample" / "SKILL.md").write_text("---\nname: sample\ndescription: ok\n---\nbody\n", encoding="utf-8")
            subprocess.run(["git", "init", "--quiet", str(root)], check=True)
            subprocess.run(["git", "-C", str(root), "add", "--all"], check=True)
            with mock.patch.object(parser, "yaml", None):
                result = parser.validate_skill_manifest(root, root / "skills" / "sample" / "SKILL.md")
                self.assertEqual(result["status"], "fail")

        with mock.patch.object(parser.subprocess, "run", side_effect=subprocess.CalledProcessError(1, "git")):
            failed = parser.validate_repository(pathlib.Path.cwd())
            self.assertIn("error", failed)
        output = io.StringIO()
        with contextlib.redirect_stdout(output):
            self.assertEqual(parser.main([]), 2)
        self.assertFalse(json.loads(output.getvalue())["available"])
        with tempfile.TemporaryDirectory() as directory:
            output = io.StringIO()
            with contextlib.redirect_stdout(output):
                self.assertEqual(parser.main([directory]), 2)
            self.assertIn("error", json.loads(output.getvalue()))
        with mock.patch.object(parser, "validate_repository", return_value={"results": [{"status": "fail"}]}):
            with contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(parser.main(["."]), 1)
        with tempfile.TemporaryDirectory() as directory:
            root = pathlib.Path(directory)
            subprocess.run(["git", "init", "--quiet", str(root)], check=True)
            with mock.patch.object(sys, "argv", [str(ROOT / "scripts" / "ParseFormats.py"), str(root)]):
                output = io.StringIO()
                with contextlib.redirect_stdout(output), self.assertRaises(SystemExit) as raised:
                    runpy.run_path(str(ROOT / "scripts" / "ParseFormats.py"), run_name="__main__")
                self.assertEqual(raised.exception.code, 0)
                self.assertIn('"available": true', output.getvalue())

    def test_import_and_repository_fail_closed_without_yaml(self) -> None:
        original_import = __import__

        def fail_yaml(name: str, *args: object, **kwargs: object) -> object:
            if name == "yaml":
                raise ImportError("simulated missing PyYAML")
            return original_import(name, *args, **kwargs)

        with mock.patch("builtins.__import__", side_effect=fail_yaml):
            spec = importlib.util.spec_from_file_location("parse_formats_without_yaml", ROOT / "scripts" / "ParseFormats.py")
            assert spec is not None and spec.loader is not None
            missing_yaml = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(missing_yaml)
        self.assertIsNone(missing_yaml.yaml)


if __name__ == "__main__":
    unittest.main()
