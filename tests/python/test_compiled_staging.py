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
                    patch.object(smoke, "native_coverage"), patch.object(smoke, "cmake_source_coverage"), \
                    patch.object(smoke, "cmake_warning_options"):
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

            with patch.object(smoke, "run", side_effect=consumer), patch.object(smoke, "record_cmake_preset"), \
                    patch.object(smoke, "cmake_warning_options"):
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

                with patch.object(smoke, "run", side_effect=consumer), \
                        patch.object(smoke, "jvm_negative_controls"):
                    smoke.jvm_sample(language, tool, directory)
                self.assertEqual(smoke.REPORT["metrics"]["lineCovered"], 4)
                self.assertEqual(smoke.REPORT["metrics"]["lineTotal"], 5)
        directory = self.root / "java-maven-sample"
        directory.mkdir()
        with patch.object(smoke, "SOURCE", "sample"), patch.object(smoke, "run", side_effect=consumer), \
                patch.object(smoke, "jvm_negative_controls") as controls:
            smoke.jvm_sample("java", "maven", directory)
        controls.assert_not_called()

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

    def test_jvm_negative_controls_detect_failures_and_preserve_positive_reports(self):
        for tool in ("maven", "gradle"):
            for language in ("java", "kotlin"):
                for mirror in (False, True):
                    with self.subTest(tool=tool, language=language, mirror=mirror):
                        directory = self.root / f"{tool}-{language}-{mirror}"
                        directory.mkdir()
                        data = directory / ("target/jacoco.exec" if tool == "maven" else "build/jacoco/test.exec")
                        data.parent.mkdir(parents=True)
                        data.write_bytes(b"positive execution data")
                        report = directory / "positive-report.xml"
                        report.write_text("positive", encoding="utf-8")
                        (directory / "build.gradle.kts").write_text("original build", encoding="utf-8")
                        source = directory / "src/main/kotlin/org/mycodexagent/verification/VerificationSample.kt"
                        source.parent.mkdir(parents=True)
                        source.write_text("original source", encoding="utf-8")
                        if mirror:
                            name = "isolated-maven-settings.xml" if tool == "maven" else "isolated-gradle-mirror.init.gradle"
                            (directory / name).write_text("mirror", encoding="utf-8")

                        def reject(path, *command, **kwargs):
                            self.assertNotEqual(path, directory)
                            self.assertFalse(kwargs["record"])
                            if command[-1] == "test-compile":
                                for folder, name in (("classes", "MixedKotlin"), ("classes", "MixedJava"),
                                                     ("test-classes", "MixedKotlinTest"), ("test-classes", "MixedJavaTest")):
                                    output = path / "target" / folder / "org/mycodexagent/verification" / (name + ".class")
                                    output.parent.mkdir(parents=True, exist_ok=True)
                                    output.touch()
                                return subprocess.CompletedProcess(command, 0, "compiled")
                            self.assertTrue(kwargs["expect_failure"])
                            scratch_data = path / data.relative_to(directory)
                            if "-DskipTests" in command or "-x" in command:
                                scratch_data.unlink()
                            diagnostic = "JaCoCo execution data is missing or empty."
                            if "detekt" in command or (path / source.relative_to(directory)).read_text().endswith("fun BadName(): Int = 1\n"):
                                diagnostic = "FunctionNaming"
                            if "ktlintMainSourceSetCheck" in command or "com.github.gantsign.maven:ktlint-maven-plugin:check" in command:
                                diagnostic = "Missing spacing around"
                            return subprocess.CompletedProcess(command, 1, diagnostic)

                        def probe(lang, path):
                            (path / "maven-plugin-security.json").write_text("{}", encoding="utf-8")
                        with patch.object(smoke, "run", side_effect=reject), \
                                patch.object(smoke, "maven_plugin_security_probe", side_effect=probe):
                            smoke.jvm_negative_controls(language, tool, directory)
                        self.assertEqual(data.read_bytes(), b"positive execution data")
                        self.assertEqual(report.read_text(encoding="utf-8"), "positive")
                        self.assertEqual((directory / "build.gradle.kts").read_text(), "original build")
                        self.assertEqual(source.read_text(), "original source")
                        controls = json.loads((directory / "compiled-jvm-negative-controls.json").read_text())
                        self.assertEqual(len(controls), 4 if language == "kotlin" else 2)
                        self.assertTrue(controls[0]["staleDataSeeded"])
                        mixed = directory / "compiled-jvm-mixed-sources.json"
                        self.assertEqual(mixed.is_file(), tool == "maven" and language == "kotlin")

    def test_maven_plugin_realms_require_patched_versions_and_reject_site_dependencies(self):
        ant = "org.apache.maven.plugins:maven-antrun-plugin"
        helper = "org.codehaus.mojo:build-helper-maven-plugin"
        detekt = "com.github.ozsie:detekt-maven-plugin"
        ktlint = "com.github.gantsign.maven:ktlint-maven-plugin"
        realm = lambda name: f"[DEBUG] Created new class realm plugin>{name}:1.0\n"
        dep = lambda name, version: f"[DEBUG]   Included: {name}:jar:{version}\n"
        plexus = "org.codehaus.plexus:plexus-utils"
        ant_log = realm("org.example:unrelated-plugin") + dep(plexus, "0.0") + realm(ant) + dep(plexus, "3.6.1")
        io = "commons-io:commons-io"
        lang = "org.apache.commons:commons-lang3"
        jacoco = realm("org.jacoco:jacoco-maven-plugin") + dep(plexus, "3.6.1") + dep(io, "2.14.0")
        compiler = "org.apache.maven.plugins:maven-compiler-plugin"
        resources = "org.apache.maven.plugins:maven-resources-plugin"
        clean = realm("org.apache.maven.plugins:maven-clean-plugin") + dep(plexus, "4.0.3")
        checkstyle = realm("org.apache.maven.plugins:maven-checkstyle-plugin") + dep(plexus, "4.0.3") + dep(lang, "3.18.0")
        jar = realm("org.apache.maven.plugins:maven-jar-plugin") + dep(plexus, "3.6.1") + dep(io, "2.14.0")
        extension = ("[DEBUG] Created new class realm extension>org.jetbrains.kotlin:kotlin-maven-plugin:2.0.21\n"
                     + dep(plexus, "3.6.1") + dep(io, "2.14.0"))
        java_log = (ant_log + clean + checkstyle + jacoco + realm(compiler) + dep(plexus, "4.0.3") + dep(io, "2.14.0")
                    + realm(resources) + dep(plexus, "3.6.1"))
        kotlin_base = (extension + ant_log + clean + jar + jacoco + realm(compiler) + dep(plexus, "3.6.1") + dep(io, "2.14.0")
                       + realm(resources) + dep(plexus, "3.6.1") + dep(io, "2.14.0") + dep(lang, "3.18.0"))
        kotlin_log = (kotlin_base + realm(helper) + dep(plexus, "4.0.3") + realm(detekt) + dep(plexus, "3.6.1")
                      + realm(ktlint) + dep(plexus, "3.6.1") + dep("commons-io:commons-io", "2.14.0")
                      + dep("org.apache.commons:commons-lang3", "3.18.0"))
        with patch.object(smoke.shutil, "which", return_value=None):
            with self.assertRaisesRegex(FileNotFoundError, "mvn"):
                smoke.maven_plugin_security_probe("java", self.root)
        with patch.object(smoke.shutil, "which", return_value="mvn"):
            for language, log, mirror in (("java", java_log, False), ("kotlin", kotlin_log, True)):
                with self.subTest(language=language):
                    if mirror:
                        (self.root / "isolated-maven-settings.xml").write_text("mirror")
                    with patch.object(smoke.subprocess, "run", return_value=subprocess.CompletedProcess([], 0, log)) as proc:
                        smoke.maven_plugin_security_probe(language, self.root)
                    result = json.loads((self.root / "maven-plugin-security.json").read_text())
                    self.assertEqual(result["exitCode"], 0)
                    self.assertEqual(result["arguments"][-1], "verify")
                    self.assertEqual("-s" in result["arguments"], mirror)
                    self.assertEqual(proc.call_count, 1)
            for log, code, message in (
                    (ant_log, 1, "realm verification failed"),
                    ("", 0, "versions differ"),
                    (ant_log + realm(ant), 0, "Duplicate Maven plugin realm"),
                    (ant_log + dep(plexus, "3.6.1"), 0, "Duplicate Maven plugin dependency"),
                    (kotlin_log + dep("org.apache.velocity:velocity", "1.7"), 0, "site dependency")):
                with patch.object(smoke.subprocess, "run", return_value=subprocess.CompletedProcess([], code, log)):
                    with self.assertRaisesRegex(RuntimeError, message):
                        smoke.maven_plugin_security_probe("kotlin" if log.startswith(kotlin_log) else "java", self.root)

    def test_jvm_negative_controls_fail_closed_on_unreliable_results(self):
        directory = self.root / "negative"
        directory.mkdir()
        with self.assertRaisesRegex(RuntimeError, "Missing positive JaCoCo"):
            smoke.run_jvm_negative_controls("java", "maven", directory)
        data = directory / "target/jacoco.exec"
        data.parent.mkdir()
        for output, code, delete, expected in (
                ("unrelated", 1, True, "Unexpected JVM"),
                ("JaCoCo execution data is missing or empty.", 0, True, "Unexpected JVM"),
                ("JaCoCo execution data is missing or empty.", 1, False, "Stale JaCoCo")):
            data.write_bytes(b"old")
            def result(path, *command, **kwargs):
                if delete:
                    data.unlink()
                return subprocess.CompletedProcess(command, code, output)
            with patch.object(smoke, "run", side_effect=result):
                with self.assertRaisesRegex(RuntimeError, expected):
                    smoke.run_jvm_negative_controls("java", "maven", directory)

        source = directory / "src/main/kotlin/org/mycodexagent/verification/VerificationSample.kt"
        source.parent.mkdir(parents=True)
        source.write_text("original", encoding="utf-8")
        data.write_bytes(b"old")
        def incomplete(path, *command, **kwargs):
            if command[-1] == "test-compile":
                return subprocess.CompletedProcess(command, 0, "no class files")
            if "-DskipTests" in command:
                data.unlink()
            diagnostic = "JaCoCo execution data is missing or empty."
            if source.read_text().endswith("fun BadName(): Int = 1\n"):
                diagnostic = "FunctionNaming"
            if "com.github.gantsign.maven:ktlint-maven-plugin:check" in command:
                diagnostic = "Missing spacing around"
            return subprocess.CompletedProcess(command, 1, diagnostic)
        with patch.object(smoke, "run", side_effect=incomplete):
            with self.assertRaisesRegex(RuntimeError, "Mixed Java/Kotlin source compilation is incomplete"):
                smoke.run_jvm_negative_controls("kotlin", "maven", directory)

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
