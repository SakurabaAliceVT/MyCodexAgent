"""Offline tests for compiled template application and report validation."""
import importlib.util
import json
import subprocess
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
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

    def test_native_coverage_tool_requires_installed_visual_studio_console(self):
        tool = self.directory / "vs/Common7/IDE/Extensions/Microsoft/CodeCoverage.Console/Microsoft.CodeCoverage.Console.exe"
        with patch.object(smoke, "os", SimpleNamespace(environ={"ProgramFiles(x86)": str(self.directory)})), \
                patch.object(smoke.subprocess, "run") as run:
            run.return_value = subprocess.CompletedProcess([], 0, "", "")
            with self.assertRaisesRegex(RuntimeError, "Visual Studio 2022"):
                smoke.native_coverage_tool()
            run.return_value = subprocess.CompletedProcess([], 0, str(self.directory / "vs"), "")
            with self.assertRaisesRegex(FileNotFoundError, "coverage console"):
                smoke.native_coverage_tool()
            tool.parent.mkdir(parents=True)
            tool.touch()
            self.assertEqual(smoke.native_coverage_tool(), tool)

    def test_configuration_probes_require_real_consumer_rejection(self):
        configurations = (
            ("c", "cmake", ("CMakeLists.txt",)),
            ("cSharp", "dotnet", ("Directory.Build.props", "Directory.Build.targets", "global.json", "VerificationSample.csproj")),
            ("java", "gradle", ("build.gradle.kts", "gradle.properties", "config/checkstyle/checkstyle.xml")),
            ("kotlin", "gradle", ("build.gradle.kts", "gradle.properties", "detekt.yml")),
            ("java", "maven", ("pom.xml", "config/checkstyle/checkstyle.xml")),
            ("kotlin", "maven", ("pom.xml",)),
        )
        for language, tool, names in configurations:
            directory = self.directory / (language + tool)
            directory.mkdir()
            with patch.object(smoke, "SOURCE", "sample"):
                mode = "valid"
                for name in names:
                    source = (smoke.SAMPLES / language / name if (smoke.SAMPLES / language / name).is_file()
                              else smoke.TEMPLATES / language / name)
                    destination = directory / ("SampleApp/VerificationSample.csproj" if name == "VerificationSample.csproj" else name)
                    smoke.render(source, destination)

                def consumer(root, *command, **options):
                    if options.get("expect_failure"):
                        return subprocess.CompletedProcess(command, 1, "unrelated" if mode == "diagnostic" else "MYCODEX_CONFIG_PROBE")
                    if "-getProperty:Nullable," in command[-1] or "-getProperty:CollectCoverage," in command[-1]:
                        filename = "Directory.Build.props" if "Nullable" in command[-1] else "Directory.Build.targets"
                        xml = smoke.ET.fromstring((root / filename).read_text(encoding="utf-8"))
                        output = json.dumps({"Properties": {} if mode == "properties" else
                                             {node.tag: node.text for node in xml.findall("./PropertyGroup/*")}})
                    elif command == ("dotnet", "--version"):
                        output = ("wrong" if mode == "sdk" else
                                  json.loads((root / "global.json").read_text(encoding="utf-8"))["sdk"]["version"])
                    else:
                        output = "success"
                    return subprocess.CompletedProcess(command, 0, output)

                with patch.object(smoke, "run", side_effect=consumer):
                    smoke.configuration_probes(language, tool, directory)
                    probes = json.loads((directory / "compiled-configuration-probes.json").read_text(encoding="utf-8"))
                    if tool == "gradle":
                        (directory / "isolated-gradle-mirror.init.gradle").write_text(smoke.GRADLE_MIRROR_INIT, encoding="utf-8")
                        smoke.configuration_probes(language, tool, directory)
                        mirrored = json.loads((directory / "compiled-configuration-probes.json").read_text(encoding="utf-8"))
                        self.assertTrue(all(probe["arguments"][2:4] == ["--init-script", "isolated-gradle-mirror.init.gradle"]
                                            for probe in mirrored))
                    if tool == "cmake":
                        with patch.object(smoke, "SOURCE", "template"):
                            smoke.render(smoke.TEMPLATES / language / "CMakeLists.txt", directory / "CMakeLists.txt")
                            with (directory / "CMakeLists.txt").open("a", encoding="utf-8") as stream:
                                stream.write("\n# added consumer fixture\n")
                            smoke.configuration_probes(language, tool, directory)
                    if tool == "dotnet":
                        mode = "valid"
                        with patch.object(smoke, "SOURCE", "template"):
                            for name in ("Directory.Build.props", "Directory.Build.targets", "global.json"):
                                smoke.render(smoke.TEMPLATES / language / name, directory / name)
                            smoke.configuration_probes(language, tool, directory)
                        for name in ("Directory.Build.props", "Directory.Build.targets", "global.json"):
                            smoke.render(smoke.SAMPLES / language / name, directory / name)
                        for mode, message in (("properties", "MSBuild"), ("sdk", "SDK differs"), ("diagnostic", "did not identify")):
                            with self.assertRaisesRegex(RuntimeError, message):
                                smoke.configuration_probes(language, tool, directory)
                        mode = "valid"
                        (directory / "Directory.Build.props").write_text("changed", encoding="utf-8")
                        with self.assertRaisesRegex(RuntimeError, "Staged configuration differs"):
                            smoke.configuration_probes(language, tool, directory)
                self.assertEqual(len(probes), len(names))
                self.assertTrue(all(probe["negativeExitCode"] == 1 for probe in probes))
        with self.assertRaisesRegex(ValueError, "Unsupported configuration"):
            smoke.configuration_probes("c", "unknown", self.directory)

    def test_maven_configuration_probes_use_staged_mirror_after_retry(self):
        for name in ("pom.xml", "config/checkstyle/checkstyle.xml"):
            smoke.render(smoke.TEMPLATES / "java" / name, self.directory / name)
        (self.directory / "isolated-maven-settings.xml").write_text(smoke.MAVEN_SETTINGS, encoding="utf-8")
        calls = []

        def consumer(root, *command, **options):
            calls.append(command)
            self.assertEqual(command[:4], ("mvn", "-B", "-s", "isolated-maven-settings.xml"))
            failed = options.get("expect_failure", False)
            if failed:
                self.assertIn(b"MYCODEX_CONFIG_PROBE" if command[-1] == "checkstyle:check" else b"<project>",
                              (root / ("config/checkstyle/checkstyle.xml" if command[-1] == "checkstyle:check" else "pom.xml")).read_bytes())
            return subprocess.CompletedProcess(command, int(failed), "MYCODEX_CONFIG_PROBE" if failed else "success")

        with patch.object(smoke, "SOURCE", "template"), patch.object(smoke, "run", side_effect=consumer):
            smoke.configuration_probes("java", "maven", self.directory)
        self.assertEqual([call[-1] for call in calls], ["validate", "validate", "checkstyle:check", "checkstyle:check"])
        probes = json.loads((self.directory / "compiled-configuration-probes.json").read_text(encoding="utf-8"))
        self.assertEqual([probe["arguments"] for probe in probes], [list(calls[0]), list(calls[2])])
        self.assertEqual((self.directory / "pom.xml").read_text(encoding="utf-8"),
                         __import__("re").sub(r"@([A-Za-z][A-Za-z0-9]*)@", lambda m: smoke.VALUES[m[1]],
                                              (smoke.TEMPLATES / "java/pom.xml").read_text(encoding="utf-8")))

    def test_run_rejects_accepted_invalid_configuration(self):
        result = subprocess.CompletedProcess(["tool"], 0, "ok")
        with patch.object(smoke.shutil, "which", return_value="tool"), patch.object(smoke.subprocess, "run", return_value=result):
            with self.assertRaisesRegex(RuntimeError, "Invalid configuration was accepted"):
                smoke.run(self.directory, "tool", expect_failure=True, record=False)
            smoke.run(self.directory, "tool", record=False)
        failed = subprocess.CompletedProcess(["tool"], 1, "invalid")
        with patch.object(smoke.shutil, "which", return_value="tool"), patch.object(smoke.subprocess, "run", return_value=failed):
            self.assertEqual(smoke.run(self.directory, "tool", expect_failure=True, record=False).returncode, 1)

    def test_cmake_trace_requires_every_supported_source_command(self):
        source = self.directory / "CMakeLists.txt"
        smoke.render(smoke.TEMPLATES / "c/CMakeLists.txt", source)

        def consumer(root, *command, **options):
            trace = root / "cmake-config-trace.jsonl"
            records = [{"version": {"major": 1}}]
            for number, line in enumerate(source.read_text(encoding="utf-8").splitlines(), 1):
                match = smoke.re.match(r"\s*(cmake_minimum_required|project|set|add_library|target_compile_options)\(", line)
                if match:
                    records.append({"file": str(source), "line": number, "cmd": match[1]})
            trace.write_text("\n".join(json.dumps(record) for record in records), encoding="utf-8")

        with patch.object(smoke, "run", side_effect=consumer):
            smoke.cmake_source_coverage("c", self.directory)
        self.assertEqual(smoke.REPORT["cmakeSourceCoverage"]["statementsCovered"], 10)
        self.assertEqual(smoke.REPORT["cmakeSourceCoverage"]["stagedSource"], source.as_posix())
        with patch.object(smoke, "run"):
            (self.directory / "cmake-config-trace.jsonl").write_text('{"version":{}}', encoding="utf-8")
            with self.assertRaisesRegex(RuntimeError, "did not execute"):
                smoke.cmake_source_coverage("c", self.directory)
        other = self.directory / "other" / "CMakeLists.txt"
        other.parent.mkdir()
        other.write_text("project(fake)", encoding="utf-8")
        def forged(root, *command, **options):
            (root / "cmake-config-trace.jsonl").write_text(
                json.dumps({"file": str(other), "line": 1, "cmd": "project"}), encoding="utf-8")
        with patch.object(smoke, "run", side_effect=forged):
            with self.assertRaisesRegex(RuntimeError, "differs from the staged file"):
                smoke.cmake_source_coverage("c", self.directory)
        def aliases(root, *command, **options):
            (root / "cmake-config-trace.jsonl").write_text("\n".join([
                json.dumps({"file": str(source), "line": 1, "cmd": "project"}),
                json.dumps({"file": str(other), "line": 1, "cmd": "project"}),
            ]), encoding="utf-8")
        with patch.object(smoke, "run", side_effect=aliases), patch.object(smoke.os.path, "samefile", return_value=True):
            with self.assertRaisesRegex(RuntimeError, "spelling is inconsistent"):
                smoke.cmake_source_coverage("c", self.directory)
        templates = self.directory / "templates"
        source = templates / "c/CMakeLists.txt"
        source.parent.mkdir(parents=True)
        with patch.object(smoke, "TEMPLATES", templates):
            source.write_text("if(TEST)", encoding="utf-8")
            with self.assertRaisesRegex(RuntimeError, "outside the measured"):
                smoke.cmake_source_coverage("c", self.directory)
            source.write_text("# empty\n", encoding="utf-8")
            with self.assertRaisesRegex(RuntimeError, "Empty CMake"):
                smoke.cmake_source_coverage("c", self.directory)

    def test_native_coverage_requires_matching_source_and_complete_measurements(self):
        samples = self.directory / "samples"
        for language in ("c", "cpp"):
            source = samples / language / "tests" / ("test." + language)
            source.parent.mkdir(parents=True)
            source.write_text("int main() {}\n", encoding="utf-8")
            directory = self.directory / language
            staged = directory / "tests" / source.name
            staged.parent.mkdir(parents=True)
            staged.write_bytes(source.read_bytes())

            def consumer(root, *command):
                if command[1] == "collect":
                    xml = smoke.ET.Element("coverage")
                    classes = smoke.ET.SubElement(xml, "classes")
                    item = smoke.ET.SubElement(classes, "class", filename=str(staged if match else root / "other.c"))
                    if invalid_root:
                        xml.tag = "invalid"
                    lines = smoke.ET.SubElement(item, "lines")
                    smoke.ET.SubElement(lines, "line", hits=str(hits))
                    methods = smoke.ET.SubElement(item, "methods")
                    method = smoke.ET.SubElement(methods, "method")
                    method_lines = smoke.ET.SubElement(method, "lines")
                    smoke.ET.SubElement(method_lines, "line", hits=str(method_hits))
                    if duplicate:
                        smoke.ET.SubElement(classes, "class", filename=str(staged))
                    smoke.ET.ElementTree(xml).write(root / "native-coverage.cobertura.xml", encoding="utf-8")

            with patch.object(smoke, "ROOT", self.directory), patch.object(smoke, "SAMPLES", samples), \
                    patch.object(smoke, "native_coverage_tool", return_value="coverage.exe"), patch.object(smoke, "run", side_effect=consumer):
                hits, method_hits, duplicate, match, invalid_root = 1, 1, False, True, False
                smoke.native_coverage(language, directory)
                self.assertEqual(smoke.REPORT["metrics"]["coverageLinesCovered"], 1)
                self.assertEqual(smoke.REPORT["coveredSources"][0]["path"], source.relative_to(self.directory).as_posix())
                with patch.object(smoke, "SOURCE", "sample"):
                    smoke.native_coverage(language, directory)
                hits, method_hits = 0, 1
                with self.assertRaisesRegex(RuntimeError, "Incomplete native"):
                    smoke.native_coverage(language, directory)
                hits, method_hits = 1, 0
                with self.assertRaisesRegex(RuntimeError, "Incomplete native"):
                    smoke.native_coverage(language, directory)
                duplicate = True
                with self.assertRaisesRegex(RuntimeError, "duplicate native"):
                    smoke.native_coverage(language, directory)
                duplicate, match = False, False
                with self.assertRaisesRegex(RuntimeError, "Missing or duplicate"):
                    smoke.native_coverage(language, directory)
                match, invalid_root = True, True
                with self.assertRaisesRegex(RuntimeError, "Missing or duplicate"):
                    smoke.native_coverage(language, directory)
                staged.write_text("changed", encoding="utf-8")
                with self.assertRaisesRegex(RuntimeError, "differs"):
                    smoke.native_coverage(language, directory)

    def test_cmake_warning_options_check_generated_target_and_compiler(self):
        for language, cmake_language, compiler_id, compiler_path, flags in (
                ("c", "C", "MSVC", "cl.exe", ["/W4"]),
                ("cpp", "CXX", "Clang", "clang-cl.exe", ["/W4"]),
                ("cpp", "CXX", "GNU", "g++", ["-Wall", "-Wextra", "-Wpedantic"]),
                ("c", "C", "AppleClang", "clang", ["-Wall", "-Wextra", "-Wpedantic"])):
            with self.subTest(language=language, compiler=compiler_id):
                root = self.directory / compiler_id
                smoke.cmake_warning_query(root, "build")
                query = root / "build/.cmake/api/v1/query"
                self.assertTrue((query / "codemodel-v2").is_file())
                self.assertTrue((query / "toolchains-v1").is_file())
                reply = root / "build/.cmake/api/v1/reply"
                reply.mkdir(parents=True)

                def write(name, value):
                    (reply / name).write_text(json.dumps(value), encoding="utf-8")

                index = {"reply": {"codemodel-v2": {"jsonFile": "model.json"},
                                   "toolchains-v1": {"jsonFile": "tools.json"}}}
                model = {"configurations": [{"name": "Debug", "targets": [
                    {"name": "sample_test", "jsonFile": "target.json"}]}]}
                tools = {"toolchains": [{"language": cmake_language, "compiler": {
                    "id": compiler_id, "path": compiler_path}}]}
                target = {"compileGroups": [{"language": cmake_language, "compileCommandFragments": [
                    {"fragment": flag} for flag in flags]}]}
                write("index-test.json", index)
                write("model.json", model)
                write("tools.json", tools)
                write("target.json", target)
                smoke.cmake_warning_options(root, "build", "sample_test", language)
                evidence = json.loads((root / "cmake-warning-options.json").read_text(encoding="utf-8"))
                self.assertEqual(evidence["fragments"], flags)
                with self.assertRaisesRegex(RuntimeError, "warning target"):
                    smoke.cmake_warning_options(root, "build", "missing", language)
                target["compileGroups"][0]["compileCommandFragments"] = []
                write("target.json", target)
                with self.assertRaisesRegex(RuntimeError, "incomplete"):
                    smoke.cmake_warning_options(root, "build", "sample_test", language)
                model["configurations"] = []
                write("model.json", model)
                with self.assertRaisesRegex(RuntimeError, "compiler or Debug"):
                    smoke.cmake_warning_options(root, "build", "sample_test", language)
                (reply / "index-test.json").unlink()
                with self.assertRaisesRegex(RuntimeError, "File API index"):
                    smoke.cmake_warning_options(root, "build", "sample_test", language)

    def test_cmake_executes_native_coverage_only_on_windows(self):
        for platform, source in (("nt", "template"), ("nt", "sample"), ("posix", "sample")):
            directory = self.directory / (platform + source)
            directory.mkdir()

            def consumer(root, *command):
                if command[0] == "ctest":
                    (root / "Test.xml").write_text('<testsuite><testcase name="test"/></testsuite>', encoding="utf-8")

            with patch.object(smoke, "os", SimpleNamespace(name=platform)), \
                    patch.object(smoke, "SOURCE", source), \
                    patch.object(smoke, "run", side_effect=consumer), patch.object(smoke, "record_cmake_preset"), \
                    patch.object(smoke, "cmake_source_coverage"), patch.object(smoke, "native_coverage") as native, \
                    patch.object(smoke, "cmake_warning_query"), patch.object(smoke, "cmake_warning_options"):
                smoke.cmake_sample("c", directory)
                self.assertEqual(native.call_count, int(platform == "nt"))

    def test_jvm_source_identity_normalizes_checkout_line_endings(self):
        samples = self.directory / "samples"
        source = samples / "java/src/main/java/VerificationSample.java"
        source.parent.mkdir(parents=True)
        fixture = samples / "java/src/test/java/org/mycodexagent/verification/VerificationSampleTest.java"
        fixture.parent.mkdir(parents=True)
        fixture.write_bytes(b"class VerificationSampleTest {}\r\n")
        hashes = []
        for index, content in enumerate((b"class Sample {\n}\n", b"class Sample {\r\n}\r\n",
                                         b"class Changed {\n}\n")):
            source.write_bytes(content)
            destination = self.directory / str(index)
            destination.mkdir()
            coverage = destination / "build/reports/jacoco/test/jacocoTestReport.xml"
            coverage.parent.mkdir(parents=True)
            coverage.write_text("<report/>", encoding="utf-8")
            with patch.object(smoke, "ROOT", self.directory), patch.object(smoke, "SAMPLES", samples), \
                    patch.object(smoke, "render"), patch.object(smoke, "run"), \
                    patch.object(smoke, "jvm_negative_controls"), patch.object(smoke, "require_junit_reports"):
                smoke.jvm_sample("java", "gradle", destination)
            hashes.append(smoke.REPORT["coveredSources"][0]["sha256"])
            self.assertEqual(smoke.REPORT["fixtureSources"][0]["sha256"],
                             smoke.hashlib.sha256(b"class VerificationSampleTest {}\n").hexdigest())
        self.assertEqual(hashes[0], hashes[1])
        self.assertNotEqual(hashes[0], hashes[2])
        staged = destination / fixture.relative_to(samples / "java")
        staged.write_bytes(b"changed")
        with patch.object(smoke, "SAMPLES", samples), patch.object(smoke, "render"), \
                patch.object(smoke.shutil, "copytree"):
            with self.assertRaisesRegex(RuntimeError, "Staged JVM fixture differs"):
                smoke.jvm_sample("java", "gradle", destination)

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

    def test_dotnet_sdk_is_selected_from_staged_global_json(self):
        with patch.object(smoke, "SOURCE", "template"):
            with patch.object(smoke, "run", return_value=subprocess.CompletedProcess([], 0, "11.0.100")):
                with self.assertRaisesRegex(RuntimeError, "SDK differs"):
                    smoke.dotnet_sample(self.directory)
            sdk = subprocess.CompletedProcess([], 0, smoke.VALUES["dotNetSdkVersion"])
            with patch.object(smoke, "run", side_effect=[sdk, RuntimeError("stop after SDK selection")]):
                with self.assertRaisesRegex(RuntimeError, "stop after SDK selection"):
                    smoke.dotnet_sample(self.directory)
            self.assertEqual(smoke.REPORT["toolVersion"], smoke.VALUES["dotNetSdkVersion"])

    def test_csharp_fixture_control_accepts_normalized_line_endings(self):
        staged = self.directory / "SampleApp/Program.cs"
        staged.parent.mkdir()
        source = smoke.SAMPLES / "cSharp/Program.cs"
        staged.write_bytes(source.read_bytes().replace(b"\r\n", b"\n").replace(b"\n", b"\r\n"))
        results = [subprocess.CompletedProcess([], 0, "CSharp consumer assertion passed."),
                   subprocess.CompletedProcess([], 0, ""), subprocess.CompletedProcess([], 1, "")]
        with patch.object(smoke, "run", side_effect=results):
            smoke.verify_csharp_program(self.directory)
        control = json.loads((self.directory / "csharp-fixture-control.json").read_text(encoding="utf-8"))
        self.assertEqual(control["sha256"], smoke.hashlib.sha256(source.read_bytes().replace(b"\r\n", b"\n")).hexdigest())

    def test_csharp_fixture_control_rejects_invalid_source_and_results(self):
        staged = self.directory / "SampleApp/Program.cs"
        staged.parent.mkdir()
        source = smoke.SAMPLES / "cSharp/Program.cs"
        staged.write_bytes(b"invalid")
        with self.assertRaisesRegex(RuntimeError, "source differs"):
            smoke.verify_csharp_program(self.directory)
        staged.write_bytes(source.read_bytes())
        with patch.object(smoke, "run", return_value=subprocess.CompletedProcess([], 0, "missing")):
            with self.assertRaisesRegex(RuntimeError, "output missing"):
                smoke.verify_csharp_program(self.directory)
        results = [subprocess.CompletedProcess([], 0, "CSharp consumer assertion passed."),
                   subprocess.CompletedProcess([], 0, ""), subprocess.CompletedProcess([], 2, "")]
        with patch.object(smoke, "run", side_effect=results):
            with self.assertRaisesRegex(RuntimeError, "negative control failed"):
                smoke.verify_csharp_program(self.directory)
        self.assertEqual(staged.read_bytes(), source.read_bytes())

    def test_csharp_fixture_control_restores_source_and_records_evidence(self):
        staged = self.directory / "SampleApp/Program.cs"
        staged.parent.mkdir()
        source = smoke.SAMPLES / "cSharp/Program.cs"
        staged.write_bytes(source.read_bytes())

        def consumer(directory, *command, **options):
            if options.get("expect_failure"):
                self.assertIn(b"!= 43", staged.read_bytes())
                return subprocess.CompletedProcess(command, 1, "")
            return subprocess.CompletedProcess(command, 0, "CSharp consumer assertion passed.")

        with patch.object(smoke, "run", side_effect=consumer):
            smoke.verify_csharp_program(self.directory)
        self.assertEqual(staged.read_bytes(), source.read_bytes())
        control = json.loads((self.directory / "csharp-fixture-control.json").read_text(encoding="utf-8"))
        self.assertEqual(control["negativeExitCode"], 1)
        self.assertNotEqual(control["sha256"], control["alteredSha256"])

        def failed_build(directory, *command, **options):
            if command[1] == "build":
                raise RuntimeError("build failed")
            return subprocess.CompletedProcess(command, 0, "CSharp consumer assertion passed.")

        with patch.object(smoke, "run", side_effect=failed_build):
            with self.assertRaisesRegex(RuntimeError, "build failed"):
                smoke.verify_csharp_program(self.directory)
        self.assertEqual(staged.read_bytes(), source.read_bytes())

    def test_maven_retries_only_central_throttling_with_isolated_settings(self):
        calls = []

        def invoke(directory, *arguments):
            calls.append(arguments)
            if len(calls) == 1:
                smoke.REPORT["commands"].append({"arguments": list(arguments), "exitCode": 1})
                raise subprocess.CalledProcessError(1, arguments, output="Central status code: 429, reason phrase: Too Many Requests")
            self.assertEqual((directory / "isolated-maven-settings.xml").read_text(encoding="utf-8"), smoke.MAVEN_SETTINGS)
            smoke.REPORT["commands"].append({"arguments": list(arguments), "exitCode": 0})

        with patch.object(smoke, "run", side_effect=invoke):
            smoke.maven_verify(self.directory)
        self.assertEqual(calls, [("mvn", "-B", "verify"),
                                 ("mvn", "-B", "-s", "isolated-maven-settings.xml", "verify")])
        self.assertIn("https://repo1.maven.org/maven2/", smoke.MAVEN_SETTINGS)
        self.assertEqual(smoke.REPORT["commands"][0]["failureReason"], "maven-central-http-429")

    def test_gradle_retries_only_verified_central_throttling(self):
        calls = []

        def consumer(directory, *command):
            calls.append(command)
            smoke.REPORT["commands"].append({"arguments": list(command), "exitCode": int(len(calls) == 1)})
            if len(calls) == 1:
                raise subprocess.CalledProcessError(1, command, output="Could not GET https://repo.maven.apache.org/maven2/example. Received status code 429")

        with patch.object(smoke, "run", side_effect=consumer):
            smoke.gradle_check(self.directory)
        self.assertEqual(calls[1], ("gradle", "--no-daemon", "--init-script", "isolated-gradle-mirror.init.gradle", "check"))
        self.assertEqual((self.directory / "isolated-gradle-mirror.init.gradle").read_text(encoding="utf-8"), smoke.GRADLE_MIRROR_INIT)
        self.assertEqual(smoke.REPORT["commands"][0]["failureReason"], "gradle-central-http-429")

    def test_gradle_rejects_unrelated_throttling(self):
        error = subprocess.CalledProcessError(1, "gradle", output="GET https://example.org/ failed with status code 429")
        with patch.object(smoke, "run", side_effect=error) as run:
            with self.assertRaises(subprocess.CalledProcessError):
                smoke.gradle_check(self.directory)
            self.assertEqual(run.call_count, 1)

    def test_maven_third_mirror_only_after_two_throttled_attempts(self):
        def invoke(directory, *arguments):
            calls.append(arguments)
            smoke.REPORT["commands"].append({"arguments": list(arguments), "exitCode": int(len(calls) < 3)})
            if len(calls) == 1:
                raise subprocess.CalledProcessError(1, arguments, output="Central status code: 429")
            if len(calls) == 2:
                raise subprocess.CalledProcessError(1, arguments, output="[WARNING] GET request to https://repo1.maven.org/maven2/org/example failed due to status 429.")
            self.assertIn("https://maven-central.storage-download.googleapis.com/maven2/",
                          (directory / "isolated-maven-settings.xml").read_text(encoding="utf-8"))

        calls = []
        with patch.object(smoke, "run", side_effect=invoke):
            smoke.maven_verify(self.directory)
        self.assertEqual(len(calls), 3)
        self.assertEqual(smoke.REPORT["commands"][1]["failureReason"], "maven-alternate-http-429")

    def test_maven_does_not_retry_foreign_alternate_429(self):
        first = subprocess.CalledProcessError(1, "mvn", output="Central status code: 429")
        second = subprocess.CalledProcessError(1, "mvn", output="GET https://example.org/maven2/ failed due to status 429.")
        smoke.REPORT["commands"].append({"arguments": ["mvn", "-B", "verify"], "exitCode": 1})
        with patch.object(smoke, "run", side_effect=[first, second]) as run:
            with self.assertRaises(subprocess.CalledProcessError) as caught:
                smoke.maven_verify(self.directory)
            self.assertIs(caught.exception, second)
            self.assertEqual(run.call_count, 2)

    def test_maven_does_not_retry_unrelated_failures(self):
        for diagnostic in ("Central status code: 503", "private repository status code: 429", "compilation failed"):
            with self.subTest(diagnostic=diagnostic):
                error = subprocess.CalledProcessError(1, "mvn", output=diagnostic)
                with patch.object(smoke, "run", side_effect=error) as run:
                    with self.assertRaises(subprocess.CalledProcessError):
                        smoke.maven_verify(self.directory)
                    self.assertEqual(run.call_count, 1)
        self.assertFalse((self.directory / "isolated-maven-settings.xml").exists())

    def test_maven_retry_failure_propagates(self):
        smoke.REPORT["commands"].append({"arguments": ["mvn", "-B", "verify"], "exitCode": 1})
        throttled = subprocess.CalledProcessError(1, "mvn", output="Central status code: 429")
        failed = subprocess.CalledProcessError(1, "mvn", output="mirror unavailable")
        with patch.object(smoke, "run", side_effect=[throttled, failed]):
            with self.assertRaises(subprocess.CalledProcessError) as caught:
                smoke.maven_verify(self.directory)
        self.assertIs(caught.exception, failed)

    def test_all_template_placeholders_have_values(self):
        for language in ("c", "cpp", "cSharp", "java", "kotlin"):
            for source in (smoke.TEMPLATES / language).rglob("*"):
                if source.is_file():
                    destination = self.directory / source.name
                    smoke.render(source, destination)
                    self.assertNotRegex(destination.read_text(encoding="utf-8"), r"@[A-Za-z][A-Za-z0-9]*@")

    def test_jvm_staging_uses_shipped_configuration(self):
        for source in ("template", "sample"):
            destination = self.directory / source
            destination.mkdir()

            def inspect(directory, *command):
                self.assertTrue((directory / "pom.xml").is_file())
                self.assertEqual(command, ("mvn", "-B", "verify"))
                for scope in ("main", "test"):
                    relative = Path("src") / scope / "kotlin/org/mycodexagent/verification"
                    filename = "VerificationSample" + ("Test" if scope == "test" else "") + ".kt"
                    self.assertEqual((directory / relative / filename).read_bytes(),
                                     (smoke.SAMPLES / "kotlin" / relative / filename).read_bytes())
                    self.assertFalse((directory / "src" / scope / "java").exists())
                raise RuntimeError("stop before invoking Maven")

            with patch.object(smoke, "SOURCE", source), patch.object(smoke, "run", side_effect=inspect):
                with self.assertRaisesRegex(RuntimeError, "stop before"):
                    smoke.jvm_sample("kotlin", "maven", destination)


if __name__ == "__main__":
    unittest.main()
