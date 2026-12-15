"""Exercise real compiler-template staging and report parsing without installed toolchains."""
import contextlib
import importlib.util
import io
import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location("compiled_staging", ROOT / "scripts/compiled_template_smoke.py")
smoke = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(smoke)


class CompiledStagingTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        smoke.REPORT = {"appliedTemplates": [], "commands": [], "metrics": {}, "rawReports": []}
        smoke.SOURCE = "template"

    def tearDown(self):
        self.temp.cleanup()

    def test_configuration_selects_sample_when_present(self):
        smoke.SOURCE = "sample"
        self.assertEqual(smoke.configuration("c", "CMakeLists.txt"), smoke.SAMPLES / "c/CMakeLists.txt")
        self.assertEqual(smoke.configuration("c", "missing.txt"), smoke.TEMPLATES / "c/missing.txt")

    def test_run_records_failure_and_propagates(self):
        completed = subprocess.CompletedProcess(["tool"], 3, "failure")
        with patch.object(smoke.shutil, "which", return_value="tool"), \
                patch.object(smoke.subprocess, "run", return_value=completed), \
                contextlib.redirect_stdout(io.StringIO()):
            with self.assertRaises(subprocess.CalledProcessError):
                smoke.run(self.root, "tool", "check")
        self.assertEqual(smoke.REPORT["commands"][0]["exitCode"], 3)

    def test_cmake_stages_and_checks_ctest_report(self):
        for language in ("c", "cpp"):
            directory = self.root / language
            directory.mkdir()

            def consumer(path, *command):
                if command[0] == "ctest":
                    (path / "Test.xml").write_text('<testsuite failures="0" errors="0"><testcase name="ok"/></testsuite>')
                return ""

            with patch.object(smoke, "run", side_effect=consumer), patch.object(smoke, "record_cmake_preset"), \
                    patch.object(smoke, "native_coverage"), patch.object(smoke, "cmake_source_coverage"):
                smoke.cmake_sample(language, directory)
            self.assertTrue((directory / "CMakePresets.json").is_file())
            self.assertIn("add_test", (directory / "CMakeLists.txt").read_text(encoding="utf-8"))
            self.assertEqual(smoke.REPORT["metrics"]["testsExecuted"], 1)

    def test_cmake_rejects_empty_and_failed_reports(self):
        for xml in ('<testsuite failures="0"/>', '<testsuite failures="1"><testcase/></testsuite>'):
            directory = self.root / str(len(list(self.root.iterdir())))
            directory.mkdir()

            def consumer(path, *command):
                if command[0] == "ctest":
                    (path / "Test.xml").write_text(xml)
                return ""

            with patch.object(smoke, "run", side_effect=consumer), patch.object(smoke, "record_cmake_preset"):
                with self.assertRaisesRegex(RuntimeError, "CTest"):
                    smoke.cmake_sample("c", directory)

    def test_dotnet_stages_and_checks_test_and_coverage_reports(self):
        def consumer(path, *command, **options):
            if command == ("dotnet", "--version"):
                return subprocess.CompletedProcess(command, 0, smoke.VALUES["dotNetSdkVersion"])
            if command[:2] == ("dotnet", "test"):
                results = path / "Tests/TestResults"
                results.mkdir()
                (results / "results.trx").write_text('<TestRun><Counters passed="2"/></TestRun>')
                (path / "Tests/coverage.cobertura.xml").write_text(
                    '<coverage lines-valid="3" lines-covered="3" line-rate="1"/>')
            return ""

        with patch.object(smoke, "run", side_effect=consumer), \
                patch.object(smoke, "verify_csharp_program", side_effect=lambda path: smoke.run(
                    path, "dotnet", "run", "--project", "SampleApp/VerificationSample.csproj")):
            smoke.dotnet_sample(self.root)
        self.assertTrue((self.root / "Directory.Build.targets").is_file())
        self.assertTrue((self.root / "Library/Arithmetic.cs").is_file())
        self.assertEqual(smoke.REPORT["metrics"]["testsExecuted"], 2)
        self.assertEqual(smoke.REPORT["metrics"]["coveredLines"], 3)

    def test_dotnet_rejects_missing_test_and_incomplete_coverage(self):
        for passed, rate, error in ((0, "1", "No passed"), (1, "0.5", "incomplete")):
            directory = self.root / str(passed)
            directory.mkdir()

            def consumer(path, *command, **options):
                if command == ("dotnet", "--version"):
                    return subprocess.CompletedProcess(command, 0, smoke.VALUES["dotNetSdkVersion"])
                if command[:2] == ("dotnet", "test"):
                    results = path / "Tests/TestResults"
                    results.mkdir()
                    (results / "results.trx").write_text(f'<TestRun><Counters passed="{passed}"/></TestRun>')
                    (path / "Tests/coverage.cobertura.xml").write_text(
                        f'<coverage lines-valid="2" lines-covered="1" line-rate="{rate}"/>')
                return ""

            with patch.object(smoke, "run", side_effect=consumer), patch.object(smoke, "verify_csharp_program"):
                with self.assertRaisesRegex(RuntimeError, error):
                    smoke.dotnet_sample(directory)

    def test_jvm_stages_both_build_tools_and_reads_jacoco(self):
        for language in ("java", "kotlin"):
            for tool in ("gradle", "maven"):
                directory = self.root / f"{language}-{tool}"
                directory.mkdir()

                def consumer(path, *command):
                    if command[0] == "gradle":
                        tests = path / "build/test-results/test"
                        coverage = path / "build/reports/jacoco/test/jacocoTestReport.xml"
                    else:
                        tests = path / "target/surefire-reports"
                        coverage = path / "target/site/jacoco/jacoco.xml"
                    tests.mkdir(parents=True)
                    (tests / "TEST-sample.xml").write_text('<testsuite tests="2" skipped="0"/>')
                    coverage.parent.mkdir(parents=True)
                    coverage.write_text('<report><counter type="LINE" covered="4" missed="1"/></report>')
                    return ""

                with patch.object(smoke, "run", side_effect=consumer):
                    smoke.jvm_sample(language, tool, directory)
                self.assertEqual(smoke.REPORT["metrics"]["lineCovered"], 4)
                self.assertEqual(smoke.REPORT["metrics"]["lineTotal"], 5)

    def test_jvm_rejects_invalid_coverage(self):
        def consumer(path, *command):
            tests = path / "build/test-results/test"
            tests.mkdir(parents=True)
            (tests / "TEST-sample.xml").write_text('<testsuite tests="1"/>')
            coverage = path / "build/reports/jacoco/test/jacocoTestReport.xml"
            coverage.parent.mkdir(parents=True)
            coverage.write_text("<wrong/>")
            return ""

        with patch.object(smoke, "run", side_effect=consumer):
            with self.assertRaisesRegex(RuntimeError, "Missing JaCoCo"):
                smoke.jvm_sample("java", "gradle", self.root)

    def test_main_records_version_and_copies_raw_reports(self):
        evidence = self.root / "evidence"

        def stage(language, directory):
            (directory / "Test.xml").write_text('<testsuite tests="1"/>')
            smoke.REPORT["metrics"]["testsExecuted"] = 1

        version = subprocess.CompletedProcess(["cmake"], 0, "cmake version", "")
        with patch.object(smoke.sys, "argv", ["smoke", "c", "--evidence-dir", str(evidence)]), \
                patch.object(smoke.shutil, "which", return_value="cmake"), \
                patch.object(smoke.subprocess, "run", return_value=version), \
                patch.object(smoke, "configuration_probes"), \
                patch.object(smoke, "cmake_sample", side_effect=stage), \
                contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(smoke.main(), 0)
        report = json.loads((evidence / "report.json").read_text(encoding="utf-8"))
        self.assertEqual(report["status"], "passed")
        self.assertEqual(report["toolVersion"], "cmake version")
        self.assertEqual(report["rawReports"][0]["path"], "Test.xml")
        self.assertTrue((evidence / "Test.xml").is_file())

    def test_main_records_missing_tool_failure(self):
        evidence = self.root / "evidence"
        with patch.object(smoke.sys, "argv", ["smoke", "kotlin", "--tool", "maven", "--evidence-dir", str(evidence)]), \
                patch.object(smoke.shutil, "which", return_value=None), \
                contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(smoke.main(), 1)
        report = json.loads((evidence / "report.json").read_text(encoding="utf-8"))
        self.assertEqual(report["status"], "failed")
        self.assertIn("unavailable: mvn", report["error"])


if __name__ == "__main__":
    unittest.main()
