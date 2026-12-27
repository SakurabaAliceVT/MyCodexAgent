"""Offline checks for disposable consumer staging."""
import importlib.util
import contextlib
import io
import json
import runpy
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location("interpreted_smoke", ROOT / "scripts/interpreted_template_smoke.py")
smoke = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(smoke)


class InterpretedSmokeTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        smoke.REPORT = {"appliedTemplates": [], "commands": [], "metrics": {}, "rawReports": []}

    def tearDown(self):
        self.temp.cleanup()

    def test_configuration_identity_normalizes_checkout_line_endings(self):
        templates = self.root / "templates"
        source = templates / "shellScript/.shellcheckrc"
        source.parent.mkdir(parents=True)
        applied = self.root / ".shellcheckrc"
        command = ["shellcheck", "--rcfile=.shellcheckrc"]
        smoke.REPORT["commands"] = [{"arguments": command, "exitCode": 0}]
        smoke.REPORT["configurationChecks"] = []
        hashes = []
        with patch.object(smoke, "ROOT", self.root), patch.object(smoke, "TEMPLATES", templates), \
                patch.object(smoke, "probe_configuration", return_value={"exitCode": 2}):
            for content in (b"shell=bash\n", b"shell=bash\r\n", b"shell=sh\n"):
                source.write_bytes(content)
                applied.write_bytes(content)
                smoke.record_configuration(self.root, "shellScript", ".shellcheckrc", command)
                hashes.append(smoke.REPORT["configurationChecks"][-1]["sha256"])
        self.assertEqual(hashes[0], hashes[1])
        self.assertNotEqual(hashes[0], hashes[2])

    def test_apply_records_real_template(self):
        smoke.apply(self.root, "python", "pyproject.toml")
        self.assertEqual((self.root / "pyproject.toml").read_bytes(),
                         (smoke.TEMPLATES / "python/pyproject.toml").read_bytes())
        self.assertEqual(smoke.REPORT["appliedTemplates"], ["templates/languages/python/pyproject.toml"])

    def test_missing_tool_fails(self):
        with patch.object(smoke.shutil, "which", return_value=None):
            with self.assertRaises(FileNotFoundError):
                smoke.run(self.root, "unavailable")

    def test_each_sample_stages_real_configuration(self):
        for language, sample in smoke.SAMPLES.items():
            with self.subTest(language=language):
                target = self.root / language
                target.mkdir()
                with patch.object(smoke, "run", side_effect=RuntimeError("stop")), patch.object(smoke, "probe_ruff_quotes"):
                    with self.assertRaisesRegex(RuntimeError, "stop"):
                        sample(target)
                self.assertTrue(smoke.REPORT["appliedTemplates"][-1].startswith(
                    f"templates/languages/{language}/"))

    def test_python_source_matches_template_line_endings(self):
        with patch.object(smoke, "run", side_effect=RuntimeError("stop")), patch.object(smoke, "probe_ruff_quotes"):
            with self.assertRaises(RuntimeError):
                smoke.python_sample(self.root)
        self.assertIn(b"\r\n", (self.root / "src/sample.py").read_bytes())

    def test_process_records_success_and_propagates_failure(self):
        completed = subprocess.CompletedProcess(["tool"], 0, "version")
        with patch.object(smoke.shutil, "which", return_value="tool"), \
                patch.object(smoke.subprocess, "run", return_value=completed):
            self.assertEqual(smoke.run(self.root, "tool", "--version"), "version")
        self.assertEqual(smoke.REPORT["commands"][0]["exitCode"], 0)
        completed = subprocess.CompletedProcess(["tool"], 2, "failed")
        with patch.object(smoke.shutil, "which", return_value="tool"), \
                patch.object(smoke.subprocess, "run", return_value=completed):
            with self.assertRaises(subprocess.CalledProcessError):
                smoke.run(self.root, "tool", "check")

    def test_python_checks_real_report_counters(self):
        def consumer(root, *args):
            if "pytest" in args:
                (root / "coverage.json").write_text(json.dumps({"totals": {
                    "covered_lines": 3, "num_statements": 3, "covered_branches": 2,
                    "num_branches": 2, "missing_lines": 0, "missing_branches": 0
                }}), encoding="utf-8")
                (root / "results.xml").write_text('<testsuites><testsuite tests="2" skipped="0"/></testsuites>', encoding="utf-8")
            return ""
        with patch.object(smoke, "run", side_effect=consumer), patch.object(smoke, "record_configuration"), \
                patch.object(smoke, "probe_ruff_quotes"):
            smoke.python_sample(self.root)
        self.assertEqual(smoke.REPORT["metrics"]["coveredBranches"], 2)
        self.assertEqual(smoke.REPORT["metrics"]["testsExecuted"], 2)
        def incomplete(root, *args):
            consumer(root, *args)
            if "pytest" in args:
                data = json.loads((root / "coverage.json").read_text(encoding="utf-8"))
                data["totals"]["missing_branches"] = 1
                (root / "coverage.json").write_text(json.dumps(data), encoding="utf-8")
            return ""
        with patch.object(smoke, "run", side_effect=incomplete), patch.object(smoke, "record_configuration"), \
                patch.object(smoke, "probe_ruff_quotes"):
            with self.assertRaisesRegex(RuntimeError, "Incomplete Python"):
                smoke.python_sample(self.root)
        def no_tests(root, *args):
            consumer(root, *args)
            if "pytest" in args:
                (root / "results.xml").write_text('<testsuites><testsuite tests="1" skipped="1"/></testsuites>', encoding="utf-8")
            return ""
        with patch.object(smoke, "run", side_effect=no_tests), patch.object(smoke, "record_configuration"), \
                patch.object(smoke, "probe_ruff_quotes"):
            with self.assertRaisesRegex(RuntimeError, "No executed Python tests"):
                smoke.python_sample(self.root)

    def test_ruff_quotes_restore_configuration_on_success_and_failure(self):
        config = self.root / "pyproject.toml"
        probe = self.root / "quote_probe.py"
        original = b'quote-style = "single"\n'
        for scenario in ("success", "first-output", "second-output", "first-command", "second-command", "invalid-config"):
            with self.subTest(scenario=scenario):
                content = b'quote-style = "other"\n' if scenario == "invalid-config" else original
                config.write_bytes(content)
                def format_probe(root, *arguments):
                    self.assertEqual(arguments[-1], probe.name)
                    single = b'quote-style = "single"' in config.read_bytes() or scenario == "invalid-config"
                    stage = "first" if single else "second"
                    if scenario == stage + "-command":
                        raise RuntimeError("command failed")
                    if scenario != stage + "-output":
                        probe.write_text("pattern = 'hello'" if single else 'pattern = "hello"', encoding="utf-8")
                    return ""
                with patch.object(smoke, "run", side_effect=format_probe):
                    if scenario == "success":
                        smoke.probe_ruff_quotes(self.root)
                    else:
                        with self.assertRaises(RuntimeError):
                            smoke.probe_ruff_quotes(self.root)
                self.assertEqual(config.read_bytes(), content)
                self.assertFalse(probe.exists())

    def test_go_checks_coverage_and_format(self):
        def consumer(root, *args):
            return "total: (statements) 100.0%" if args[:3] == ("go", "tool", "cover") else ""
        with patch.object(smoke, "run", side_effect=consumer), patch.object(smoke, "measure_coverage_script"):
            smoke.go_sample(self.root)
        self.assertEqual(smoke.REPORT["metrics"]["statementPercent"], 100)
        with patch.object(smoke, "run", return_value="unformatted.go"):
            with self.assertRaisesRegex(RuntimeError, "formatting"):
                smoke.go_sample(self.root)
        def failed_gate(root, *args):
            if args[:4] == ("pwsh", "-NoProfile", "-File", "coverage.ps1"):
                raise RuntimeError("Incomplete Go statement coverage")
            return "total: (statements) 100.0%" if args[:3] == ("go", "tool", "cover") else ""
        smoke.REPORT["metrics"].pop("statementPercent")
        with patch.object(smoke, "run", side_effect=failed_gate):
            with self.assertRaisesRegex(RuntimeError, "Incomplete Go"):
                smoke.go_sample(self.root)
        self.assertNotIn("statementPercent", smoke.REPORT["metrics"])

    def test_other_consumers_stage_and_run_required_commands(self):
        for language in ("lua", "shellScript", "sql"):
            with self.subTest(language=language):
                root = self.root / language
                root.mkdir()
                with patch.object(smoke, "run", return_value="") as run, patch.object(smoke, "record_configuration"):
                    smoke.SAMPLES[language](root)
                self.assertGreaterEqual(run.call_count, 3)
                self.assertTrue(any(path.is_file() for path in root.rglob("*")))

    def test_rust_reads_measured_coverage(self):
        def consumer(root, *args):
            if args[:2] == ("cargo", "llvm-cov"):
                (root / "coverage.json").write_text(json.dumps({"data": [{"totals": {
                    name: {"covered": 2, "count": 2} for name in ("lines", "regions", "functions")
                }}]}), encoding="utf-8")
            return ""
        with patch.object(smoke, "run", side_effect=consumer), patch.object(smoke, "record_configuration"), patch.object(smoke, "measure_coverage_script"):
            smoke.rust_sample(self.root)
        self.assertEqual(smoke.REPORT["metrics"]["regionsCovered"], 2)

    def test_powershell_reads_pester_counters(self):
        def consumer(root, *args):
            (root / "results.xml").write_text('<test-results total="3"/>', encoding="utf-8")
            (root / "coverage.xml").write_text('<report><counter type="LINE" covered="5" missed="0"/></report>', encoding="utf-8")
            return ""
        with patch.object(smoke, "run", side_effect=consumer), patch.object(smoke, "record_configuration"):
            smoke.powershell_sample(self.root)
        self.assertEqual(smoke.REPORT["metrics"]["lineTotal"], 5)

    def test_configuration_requires_matching_source_and_successful_consumer(self):
        smoke.apply(self.root, "python", "pyproject.toml")
        command = ["ruff", "--config", "pyproject.toml"]
        smoke.REPORT["configurationChecks"] = []
        with self.assertRaisesRegex(RuntimeError, "Missing or duplicate"):
            smoke.record_configuration(self.root, "python", "pyproject.toml", command)
        smoke.REPORT["commands"].append({"arguments": command, "exitCode": 0})
        with patch.object(smoke, "probe_configuration", return_value={"exitCode": 2}):
            smoke.record_configuration(self.root, "python", "pyproject.toml", command)
        self.assertTrue(smoke.REPORT["configurationChecks"][0]["syntaxParsed"])
        (self.root / "pyproject.toml").write_text("changed", encoding="utf-8")
        with self.assertRaisesRegex(RuntimeError, "differs"):
            smoke.record_configuration(self.root, "python", "pyproject.toml", command)

    def test_invalid_configuration_probe_restores_source(self):
        smoke.apply(self.root, "rust", "rustfmt.toml")
        config = self.root / "rustfmt.toml"
        original = config.read_bytes()
        def reject(*args, **kwargs):
            self.assertEqual(config.read_text(), smoke.INVALID_CONFIG["rustfmt.toml"])
            return subprocess.CompletedProcess(args, 1, "invalid config")
        with patch.object(smoke.shutil, "which", return_value="cargo"), patch.object(smoke.subprocess, "run", side_effect=reject):
            probe = smoke.probe_configuration(self.root, "rustfmt.toml", ["cargo", "fmt"])
        self.assertEqual(probe["exitCode"], 1)
        self.assertEqual(config.read_bytes(), original)
        for code, output in ((0, "invalid"), (1, "unrelated failure message".replace("failure", "message"))):
            with patch.object(smoke.shutil, "which", return_value="cargo"), patch.object(smoke.subprocess, "run", return_value=subprocess.CompletedProcess([], code, output)):
                with self.assertRaisesRegex(RuntimeError, "did not reject"):
                    smoke.probe_configuration(self.root, "rustfmt.toml", ["cargo", "fmt"])
            self.assertEqual(config.read_bytes(), original)
        with patch.object(smoke.shutil, "which", return_value=None):
            with self.assertRaises(FileNotFoundError):
                smoke.probe_configuration(self.root, "rustfmt.toml", ["cargo", "fmt"])
        self.assertEqual(config.read_bytes(), original)

    def test_shellcheck_requires_its_configuration_parse_diagnostic(self):
        smoke.apply(self.root, "shellScript", ".shellcheckrc")
        config = self.root / ".shellcheckrc"
        original = config.read_bytes()
        def reject(*args, **kwargs):
            self.assertEqual(config.read_text(encoding="utf-8"), "invalid-directive\n")
            return subprocess.CompletedProcess(args, 1, "SC1134: Failed to process .shellcheckrc")
        with patch.object(smoke.shutil, "which", return_value="shellcheck"), patch.object(smoke.subprocess, "run", side_effect=reject):
            self.assertEqual(smoke.probe_configuration(self.root, ".shellcheckrc", ["shellcheck", "sample.sh"])["exitCode"], 1)
        self.assertEqual(config.read_bytes(), original)
        for output in ("invalid script syntax", "SC1134: unrelated file"):
            with patch.object(smoke.shutil, "which", return_value="shellcheck"), patch.object(
                    smoke.subprocess, "run", return_value=subprocess.CompletedProcess([], 1, output)):
                with self.assertRaisesRegex(RuntimeError, "did not reject"):
                    smoke.probe_configuration(self.root, ".shellcheckrc", ["shellcheck", "sample.sh"])
            self.assertEqual(config.read_bytes(), original)

    def test_non_toml_configuration_requires_one_successful_consumer(self):
        smoke.apply(self.root, "shellScript", ".shellcheckrc")
        command = ["shellcheck", "sample.sh"]
        smoke.REPORT["configurationChecks"] = []
        smoke.REPORT["commands"] = [{"arguments": command, "exitCode": 0}]
        config = self.root / ".shellcheckrc"
        config.write_bytes(config.read_bytes().replace(b"\r\n", b"\n"))
        with patch.object(smoke, "probe_configuration", return_value={"exitCode": 2}):
            smoke.record_configuration(self.root, "shellScript", ".shellcheckrc", command)
        self.assertEqual(smoke.REPORT["configurationChecks"][0]["commandIndex"], 0)
        smoke.REPORT["commands"].append({"arguments": command, "exitCode": 0})
        with self.assertRaisesRegex(RuntimeError, "Missing or duplicate"):
            smoke.record_configuration(self.root, "shellScript", ".shellcheckrc", command)
    def test_script_coverage_requires_exact_source_complete_counters_and_passing_tests(self):
        smoke.apply(self.root, "go", "coverage.ps1")
        script = self.root / "coverage.ps1"
        original = script.read_bytes()
        script.write_bytes(b"changed")
        with self.assertRaisesRegex(RuntimeError, "differs"):
            smoke.measure_coverage_script(self.root, "go")
        script.write_bytes(original)

        def consumer(root, *command):
            smoke.REPORT["commands"].append({"arguments": list(command), "exitCode": 0})
            (root / "coverage.xml").write_text(
                '<report><counter type="INSTRUCTION" covered="3" missed="0"/>'
                '<counter type="LINE" covered="2" missed="0"/><counter type="METHOD" covered="1" missed="0"/></report>',
                encoding="utf-8")
            (root / "results.xml").write_text('<test-results total="1" failures="0"/>', encoding="utf-8")
            return ""

        with patch.object(smoke, "run", side_effect=consumer):
            smoke.measure_coverage_script(self.root, "go")
        self.assertEqual(smoke.REPORT["scriptCoverageChecks"][0]["path"], "templates/languages/go/coverage.ps1")

        def changed(root, *command):
            consumer(root, *command)
            script.write_bytes(b"changed")

        def incomplete(root, *command):
            consumer(root, *command)
            (root / "coverage.xml").write_text('<report><counter type="INSTRUCTION" covered="1" missed="1"/></report>')

        def failed(root, *command):
            consumer(root, *command)
            (root / "results.xml").write_text('<test-results total="1" failures="1"/>')

        for action, error in ((changed, "changed during"), (incomplete, "Incomplete script coverage"), (failed, "Invalid script test")):
            script.write_bytes(original)
            with patch.object(smoke, "run", side_effect=action), self.assertRaisesRegex(RuntimeError, error):
                smoke.measure_coverage_script(self.root, "go")

    def test_main_writes_failure_and_success_reports(self):
        report_dir = self.root / "evidence"
        argv = ["smoke", "python", "--evidence-dir", str(report_dir)]
        with patch.object(smoke.sys, "argv", argv), patch.object(smoke, "run", return_value="version"), \
                patch.dict(smoke.SAMPLES, {"python": lambda root: None}):
            self.assertEqual(smoke.main(), 0)
        self.assertEqual(json.loads((report_dir / "report.json").read_text())["status"], "passed")
        with patch.object(smoke.sys, "argv", argv), patch.object(smoke, "run", side_effect=FileNotFoundError("missing")):
            self.assertEqual(smoke.main(), 1)
        result = json.loads((report_dir / "report.json").read_text())
        self.assertEqual(result["status"], "failed")
        self.assertIn("missing", result["error"])

    def test_main_copies_raw_report_from_isolated_run(self):
        report_dir = self.root / "evidence"
        def sample(root):
            (root / "results.xml").write_text("<testsuites/>", encoding="utf-8")
        with patch.object(smoke.sys, "argv", ["smoke", "python", "--evidence-dir", str(report_dir)]), \
                patch.object(smoke.sys, "stdout", io.StringIO()), \
                patch.object(smoke, "run", return_value="version"), patch.dict(smoke.SAMPLES, {"python": sample}):
            self.assertEqual(smoke.main(), 0)
        report = json.loads((report_dir / "report.json").read_text())
        self.assertEqual(report["rawReports"][0]["path"], "results.xml")
        self.assertTrue((report_dir / "results.xml").is_file())

    def test_cli_help_is_available_without_consumer_tools(self):
        with patch("sys.argv", ["interpreted_template_smoke", "--help"]), \
                contextlib.redirect_stdout(io.StringIO()) as output:
            with self.assertRaises(SystemExit) as result:
                runpy.run_path(str(ROOT / "scripts/interpreted_template_smoke.py"), run_name="__main__")
        self.assertEqual(result.exception.code, 0)
        self.assertIn("--evidence-dir", output.getvalue())


if __name__ == "__main__":
    unittest.main()
