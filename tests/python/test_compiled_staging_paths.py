"""Offline coverage for compiler consumer execution paths."""
import contextlib
import importlib.util
import io
import json
import subprocess
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location("compiled_paths", ROOT / "scripts/compiled_template_smoke.py")
smoke = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(smoke)


class CompiledConsumerPathsTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        smoke.REPORT = {"appliedTemplates": [], "commands": [], "metrics": {}, "rawReports": []}
        smoke.SOURCE = "sample"

    def tearDown(self):
        self.temp.cleanup()
        smoke.SOURCE = "template"

    def test_dotnet_process_isolated_environment(self):
        completed = subprocess.CompletedProcess(["dotnet"], 0, "ok")
        with patch.object(smoke.shutil, "which", return_value="dotnet"), \
                patch.object(smoke.subprocess, "run", return_value=completed) as run, \
                contextlib.redirect_stdout(io.StringIO()):
            smoke.run(self.root, "dotnet", "--version")
        env = run.call_args.kwargs["env"]
        self.assertEqual(env["NUGET_PACKAGES"], str(self.root / ".nuget-packages"))
        self.assertEqual(env["DOTNET_CLI_HOME"], str(self.root / ".dotnet-home"))

    def test_portable_cmake_and_sample_configuration(self):
        def consumer(path, *command):
            if command[0] == "ctest":
                (path / "Test.xml").write_text('<testsuite><testcase name="ok"/></testsuite>')
            return ""

        with patch.object(smoke, "os", SimpleNamespace(name="posix")), \
                patch.object(smoke, "run", side_effect=consumer), patch.object(smoke, "cmake_warning_options"):
            smoke.cmake_sample("c", self.root)
        self.assertNotIn("add_executable(sample_test", (self.root / "CMakeLists.txt").read_text(encoding="utf-8"))
        self.assertEqual(smoke.REPORT["metrics"]["testsExecuted"], 1)

    def test_sample_dotnet_runs_format_and_application(self):
        commands = []

        def consumer(path, *command, **options):
            commands.append(command)
            if command == ("dotnet", "--version"):
                return subprocess.CompletedProcess(command, 0, smoke.VALUES["dotNetSdkVersion"])
            if command[:2] == ("dotnet", "test"):
                results = path / "Tests/TestResults"
                results.mkdir()
                (results / "results.trx").write_text('<TestRun><Counters passed="1"/></TestRun>')
                (path / "Tests/coverage.cobertura.xml").write_text(
                    '<coverage lines-valid="1" lines-covered="1" line-rate="1"/>')
            return ""

        with patch.object(smoke, "run", side_effect=consumer), \
                patch.object(smoke, "verify_csharp_program", side_effect=lambda path: smoke.run(
                    path, "dotnet", "run", "--project", "SampleApp/VerificationSample.csproj")):
            smoke.dotnet_sample(self.root)
        self.assertTrue((self.root / "SampleApp/Program.cs").is_file())
        self.assertIn(("dotnet", "run", "--project", "SampleApp/VerificationSample.csproj"), commands)
        self.assertIn(("dotnet", "format", "whitespace", "SampleApp/VerificationSample.csproj",
                       "--verify-no-changes"), commands)

    def test_junit_rejects_errors(self):
        (self.root / "TEST-error.xml").write_text('<testsuite tests="2" errors="1"/>')
        with self.assertRaisesRegex(RuntimeError, "Failed tests"):
            smoke.require_junit_reports(self.root)

    def test_main_dispatches_dotnet_and_jvm_without_external_tools(self):
        version = subprocess.CompletedProcess(["tool"], 0, "version", "")
        for language, function in (("cSharp", "dotnet_sample"), ("java", "jvm_sample")):
            with patch.object(smoke.sys, "argv", ["smoke", language]), \
                    patch.object(smoke.shutil, "which", return_value="tool"), \
                    patch.object(smoke.subprocess, "run", return_value=version), \
                    patch.object(smoke, "configuration_probes"), \
                    patch.object(smoke, function) as stage, contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(smoke.main(), 0)
                stage.assert_called_once()

    def test_main_preserves_raw_reports_when_consumer_fails(self):
        evidence = self.root / "evidence"

        def failed_stage(language, directory):
            (directory / "Test.xml").write_text('<testsuite failures="1"/>')
            raise RuntimeError("consumer failure")

        version = subprocess.CompletedProcess(["cmake"], 0, "version", "")
        with patch.object(smoke.sys, "argv", ["smoke", "c", "--evidence-dir", str(evidence)]), \
                patch.object(smoke.shutil, "which", return_value="cmake"), \
                patch.object(smoke.subprocess, "run", return_value=version), \
                patch.object(smoke, "cmake_sample", side_effect=failed_stage), \
                contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(smoke.main(), 1)
        report = json.loads((evidence / "report.json").read_text(encoding="utf-8"))
        self.assertEqual(report["error"], "consumer failure")
        self.assertEqual(report["rawReports"][0]["path"], "Test.xml")


    def test_entry_point_reports_unavailable_tool(self):
        import runpy
        with patch("sys.argv", ["compiled_template_smoke", "c"]), \
                patch("shutil.which", return_value=None), \
                contextlib.redirect_stdout(io.StringIO()):
            with self.assertRaises(SystemExit) as result:
                runpy.run_path(str(ROOT / "scripts/compiled_template_smoke.py"), run_name="__main__")
        self.assertEqual(result.exception.code, 1)

    def test_main_configures_supported_output_stream(self):
        class Output(io.StringIO):
            def reconfigure(self, **options):
                self.options = options

        output = Output()
        version = subprocess.CompletedProcess(["cmake"], 0, "version", "")
        with patch.object(smoke.sys, "stdout", output), \
                patch.object(smoke.sys, "argv", ["smoke", "c"]), \
                patch.object(smoke.shutil, "which", return_value="cmake"), \
                patch.object(smoke.subprocess, "run", return_value=version), \
                patch.object(smoke, "configuration_probes"), \
                patch.object(smoke, "cmake_sample"):
            self.assertEqual(smoke.main(), 0)
        self.assertEqual(output.options, {"errors": "replace"})

    def test_jvm_rejects_unsupported_language_and_tool_before_staging(self):
        for language, tool in (("scala", "gradle"), ("java", "ant")):
            with self.assertRaisesRegex(ValueError, "JVM sample requires"):
                smoke.jvm_sample(language, tool, self.root)
        self.assertEqual(list(self.root.iterdir()), [])
