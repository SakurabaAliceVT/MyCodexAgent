"""Offline tests for compiled template application and report validation."""
import importlib.util
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

SPEC = importlib.util.spec_from_file_location(
    "compiled_template_smoke", Path(__file__).resolve().parents[2] / "scripts/compiled_template_smoke.py")
smoke = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(smoke)


class CompiledTemplateSmokeTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.directory = Path(self.temp.name)
        smoke.REPORT = {"appliedTemplates": [], "commands": [], "metrics": {}, "rawReports": []}

    def tearDown(self):
        self.temp.cleanup()

    def test_render_applies_real_template(self):
        target = self.directory / "CMakeLists.txt"
        smoke.render(smoke.TEMPLATES / "c/CMakeLists.txt", target)
        self.assertIn("cmake_minimum_required(VERSION 4.0.0)", target.read_text(encoding="utf-8"))
        self.assertIn("project(sample LANGUAGES C)", target.read_text(encoding="utf-8"))
        self.assertEqual(smoke.REPORT["appliedTemplates"], ["templates/languages/c/CMakeLists.txt"])

    def test_cmake_preset_requires_actual_cache_values_and_unchanged_source(self):
        for language, standard, version in (("c", "CMAKE_C_STANDARD", "17"), ("cpp", "CMAKE_CXX_STANDARD", "23")):
            with self.subTest(language=language):
                source = smoke.TEMPLATES / language / "CMakePresets.json"
                destination = self.directory / "CMakePresets.json"
                destination.write_bytes(source.read_bytes())
                cache = self.directory / "out/build/windows-msvc-x64/CMakeCache.txt"
                cache.parent.mkdir(parents=True, exist_ok=True)
                cache.write_text(f"// comment\nCMAKE_GENERATOR:INTERNAL=Visual Studio 17 2022\n"
                                 f"CMAKE_GENERATOR_PLATFORM:INTERNAL=x64\nBUILD_TESTING:BOOL=ON\n"
                                 f"{standard}:STRING={version}\n", encoding="utf-8")
                smoke.record_cmake_preset(self.directory, language, source)
                report = json.loads((self.directory / "cmake-cache-selection.json").read_text(encoding="utf-8"))
                self.assertEqual(report["cache"][standard], version)
                destination.write_text(destination.read_text(encoding="utf-8") + "\n", encoding="utf-8")
                with self.assertRaisesRegex(RuntimeError, "differs"):
                    smoke.record_cmake_preset(self.directory, language, source)
                cache.write_text("BUILD_TESTING:BOOL=OFF\n", encoding="utf-8")
                with self.assertRaisesRegex(RuntimeError, "did not apply"):
                    smoke.record_cmake_preset(self.directory, language, source)

    def test_junit_requires_executed_passing_tests(self):
        with self.assertRaises(RuntimeError):
            smoke.require_junit_reports(self.directory)
        report = self.directory / "TEST-sample.xml"
        report.write_text('<testsuite tests="1" skipped="1"/>', encoding="utf-8")
        with self.assertRaises(RuntimeError):
            smoke.require_junit_reports(self.directory)
        report.write_text('<testsuite tests="1" failures="1"/>', encoding="utf-8")
        with self.assertRaises(RuntimeError):
            smoke.require_junit_reports(self.directory)
        report.write_text('<testsuite tests="2" skipped="1"/>', encoding="utf-8")
        smoke.require_junit_reports(self.directory)
        self.assertEqual(smoke.REPORT["metrics"]["testsExecuted"], 1)

    def test_missing_tool_fails_closed(self):
        with patch.object(smoke.shutil, "which", return_value=None):
            with self.assertRaises(FileNotFoundError):
                smoke.run(self.directory, "missing")

    def test_all_template_placeholders_have_values(self):
        for language in ("c", "cpp", "cSharp", "java", "kotlin"):
            for source in (smoke.TEMPLATES / language).rglob("*"):
                if source.is_file():
                    destination = self.directory / source.name
                    smoke.render(source, destination)
                    self.assertNotRegex(destination.read_text(encoding="utf-8"), r"@[A-Za-z][A-Za-z0-9]*@")

    def test_jvm_staging_uses_shipped_configuration(self):
        def inspect(directory, *command):
            self.assertTrue((directory / "pom.xml").is_file())
            self.assertEqual(command, ("mvn", "-B", "verify"))
            raise RuntimeError("stop before invoking Maven")

        with patch.object(smoke, "run", side_effect=inspect):
            with self.assertRaisesRegex(RuntimeError, "stop before"):
                smoke.jvm_sample("kotlin", "maven", self.directory)
        self.assertTrue(list((self.directory / "src/main/java").rglob("*.kt")))


if __name__ == "__main__":
    unittest.main()
