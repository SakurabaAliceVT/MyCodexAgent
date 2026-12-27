"""Apply the shipped compiler templates to isolated sample projects and run their consumers."""
import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TEMPLATES = ROOT / "templates/languages"
SAMPLES = ROOT / "docs/verification/samples/languages"
SOURCE = "template"
REPORT = {"appliedTemplates": [], "commands": [], "metrics": {}, "rawReports": []}

# Reproducible smoke-test selections. Update together with the toolchain.
VALUES = dict(projectName="sample", groupId="org.mycodexagent", artifactId="sample",
              projectVersion="1.0.0", dotNetSdkVersion="10.0.403", coverletVersion="6.0.4",
              junitVersion="5.10.1", mockitoVersion="5.15.2", jacocoVersion="0.8.12",
              compilerPluginVersion="3.13.0", kotlinMavenCompilerPluginVersion="3.10.1",
              javaMavenResourcesPluginVersion="3.5.0", kotlinMavenResourcesPluginVersion="3.3.0",
              mavenCleanPluginVersion="3.5.0", kotlinMavenJarPluginVersion="3.3.0",
              surefireVersion="3.5.2",
              checkstylePluginVersion="3.6.0", checkstyleVersion="10.21.1",
              pmdVersion="7.8.0", spotbugsPluginVersion="6.0.26", spotbugsVersion="4.8.6",
              kotlinVersion="2.0.21", detektVersion="1.23.7", detektMavenPluginVersion="1.23.8",
              ktlintPluginVersion="12.1.2", ktlintVersion="1.3.1", coroutinesTestVersion="1.9.0",
              mavenAntrunVersion="3.1.0", plexusUtilsVersion="3.6.1", plexusUtils4Version="4.0.3", commonsIoVersion="2.14.0",
              commonsLang3Version="3.18.0", mavenReportingVersion="3.1.0", ktlintMavenPluginVersion="3.7.1",
              buildHelperPluginVersion="3.6.1", vcpkgBaseline="0" * 40)

INVALID_CHECKSTYLE = (b'<?xml version="1.0"?>\n'
                      b'<!DOCTYPE module PUBLIC "-//Checkstyle//DTD Checkstyle Configuration 1.3//EN" '
                      b'"https://checkstyle.org/dtds/configuration_1_3.dtd">\n'
                      b'<module name="Checker"><module name="MYCODEX_CONFIG_PROBE"/></module>')

MAVEN_429 = re.compile(r"(?:\bstatus(?: code)?\s*:?\s*429\b|\bHTTP(?:/\d(?:\.\d)?)?\s+429\b|\b429\s+Too Many Requests\b)", re.IGNORECASE)
MAVEN_SETTINGS = '''<?xml version="1.0" encoding="UTF-8"?>
<settings xmlns="http://maven.apache.org/SETTINGS/1.2.0">
  <mirrors><mirror><id>central-alternate</id><mirrorOf>central</mirrorOf>
    <url>https://repo1.maven.org/maven2/</url></mirror></mirrors>
</settings>
'''

GRADLE_MIRROR_INIT = '''settingsEvaluated { settings ->
    settings.pluginManagement.repositories {
        maven { url = uri("https://maven-central.storage-download.googleapis.com/maven2/") }
        gradlePluginPortal()
    }
}
allprojects {
    repositories.whenObjectAdded { repository ->
        if (repository instanceof org.gradle.api.artifacts.repositories.MavenArtifactRepository &&
            repository.url.toString().startsWith("https://repo.maven.apache.org/maven2")) {
            repository.url = uri("https://maven-central.storage-download.googleapis.com/maven2/")
        }
    }
}
'''


def gradle_check(directory):
    try:
        run(directory, "gradle", "--no-daemon", "check")
    except subprocess.CalledProcessError as failure:
        lines = (failure.stdout or "").splitlines()
        diagnostic = next((line.strip() for line in lines if MAVEN_429.search(line) and
                           "https://repo.maven.apache.org/maven2/" in line.lower()), None)
        if not diagnostic:
            raise
        REPORT["commands"][-1].update(failureReason="gradle-central-http-429", failureDiagnostic=diagnostic[:2048])
        (directory / "isolated-gradle-mirror.init.gradle").write_text(GRADLE_MIRROR_INIT, encoding="utf-8")
        run(directory, "gradle", "--no-daemon", "--init-script", "isolated-gradle-mirror.init.gradle", "check")


def maven_verify(directory):
    """Retry Central throttling once using a project-local mirror configuration."""
    try:
        run(directory, "mvn", "-B", "verify")
    except subprocess.CalledProcessError as failure:
        diagnostic = next((line.strip() for line in (failure.stdout or "").splitlines()
                           if MAVEN_429.search(line) and
                           ("repo.maven.apache.org" in line or "central" in line.lower())), None)
        if not diagnostic:
            raise
        REPORT["commands"][-1].update(failureReason="maven-central-http-429",
                                      failureDiagnostic=diagnostic[:2048])
        (directory / "isolated-maven-settings.xml").write_text(MAVEN_SETTINGS, encoding="utf-8")
        try:
            run(directory, "mvn", "-B", "-s", "isolated-maven-settings.xml", "verify")
        except subprocess.CalledProcessError as alternate_failure:
            diagnostic = next((line.strip() for line in (alternate_failure.stdout or "").splitlines()
                               if MAVEN_429.search(line) and
                               ("central-alternate" in line.lower() or "https://repo1.maven.org/maven2/" in line.lower())), None)
            if not diagnostic:
                raise
            REPORT["commands"][-1].update(failureReason="maven-alternate-http-429",
                                          failureDiagnostic=diagnostic[:2048])
            settings = MAVEN_SETTINGS.replace("central-alternate", "central-google").replace(
                "https://repo1.maven.org/maven2/", "https://maven-central.storage-download.googleapis.com/maven2/")
            (directory / "isolated-maven-settings.xml").write_text(settings, encoding="utf-8")
            run(directory, "mvn", "-B", "-s", "isolated-maven-settings.xml", "verify")

def render(source, destination):
    text = source.read_text(encoding="utf-8")
    text = re.sub(r"@([A-Za-z][A-Za-z0-9]*)@", lambda m: VALUES[m[1]], text)
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_text(text, encoding="utf-8")
    REPORT["appliedTemplates"].append(source.relative_to(ROOT).as_posix())


def configuration(language, name):
    sample = SAMPLES / language / name
    return sample if SOURCE == "sample" and sample.is_file() else TEMPLATES / language / name


def run(directory, *command, expect_failure=False, record=True):
    print("+", *command, flush=True)
    executable = shutil.which(command[0])
    if executable is None:
        raise FileNotFoundError(f"Required tool is unavailable: {command[0]}")
    environment = os.environ.copy()
    environment.update(DOTNET_COVERAGE_TELEMETRY_OPTOUT="1", DOTNET_COVERAGE_NOLOGO="1")
    if command[0] == "dotnet":
        environment.update(DOTNET_GENERATE_ASPNET_CERTIFICATE="false",
                           DOTNET_CLI_HOME=str(directory / ".dotnet-home"),
                           NUGET_PACKAGES=str(directory / ".nuget-packages"),
                           DOTNET_NOLOGO="true", DOTNET_CLI_TELEMETRY_OPTOUT="true")
    result = subprocess.run((executable, *command[1:]), cwd=directory, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, text=True, errors="replace", timeout=900,
                            env=environment)
    print(result.stdout, flush=True)
    if expect_failure:
        if result.returncode == 0:
            raise RuntimeError("Invalid configuration was accepted by its consumer")
    else:
        if record:
            REPORT["commands"].append({"arguments": list(command), "exitCode": result.returncode})
        result.check_returncode()
    return result


def configuration_probes(language, tool, directory):
    """Prove each staged configuration is read by its actual consumer using a rejection control."""
    if tool == "cmake":
        specs = [("CMakeLists.txt", "CMakeLists.txt",
                  ("cmake", "--preset", "windows-msvc-x64", "-DCMAKE_EXE_LINKER_FLAGS=/PROFILE"),
                  b'\nmessage(FATAL_ERROR "MYCODEX_CONFIG_PROBE")\n')]
    elif tool == "dotnet":
        specs = [
            ("Directory.Build.props", "Directory.Build.props",
             ("dotnet", "msbuild", "Tests/Sample.Tests.csproj", "-getProperty:Nullable,ImplicitUsings,Deterministic,EnableNETAnalyzers,AnalysisLevel,AllowUnsafeBlocks,TreatWarningsAsErrors"), b"<Project>"),
            ("Directory.Build.targets", "Directory.Build.targets",
             ("dotnet", "msbuild", "Tests/Sample.Tests.csproj", "-getProperty:CollectCoverage,CoverletOutputFormat,Threshold,ThresholdType,ThresholdStat"), b"<Project>"),
            ("global.json", "global.json", ("dotnet", "--version"),
             b'{"sdk":{"version":"99.0.999","rollForward":"disable"}}'),
        ]
        if SOURCE == "sample":
            specs.append(("VerificationSample.csproj", "SampleApp/VerificationSample.csproj",
                          ("dotnet", "msbuild", "SampleApp/VerificationSample.csproj", "-getProperty:TargetFramework"), b"<Project>"))
    elif tool == "gradle":
        specs = [
            ("build.gradle.kts", "build.gradle.kts", ("gradle", "--no-daemon", "help"),
             b'\nthrow GradleException("MYCODEX_CONFIG_PROBE")\n'),
            ("gradle.properties", "gradle.properties", ("gradle", "--no-daemon", "help"),
             b"\norg.gradle.java.home=MYCODEX_CONFIG_PROBE\n"),
        ]
        if language == "java":
            specs.append(("config/checkstyle/checkstyle.xml", "config/checkstyle/checkstyle.xml",
                          ("gradle", "--no-daemon", "checkstyleMain"), INVALID_CHECKSTYLE))
        else:
            specs.append(("detekt.yml", "detekt.yml", ("gradle", "--no-daemon", "detekt"),
                          b"MYCODEX_CONFIG_PROBE: [ }\n"))
    elif tool == "maven":
        specs = [("pom.xml", "pom.xml", ("mvn", "-B", "validate"), b"<project>")]
        if language == "java":
            specs.append(("config/checkstyle/checkstyle.xml", "config/checkstyle/checkstyle.xml",
                          ("mvn", "-B", "checkstyle:check"), INVALID_CHECKSTYLE))
    else:
        raise ValueError("Unsupported configuration consumer")
    checks = []
    for name, staged_name, command, invalid in specs:
        if tool == "maven" and (directory / "isolated-maven-settings.xml").is_file():
            command = (*command[:2], "-s", "isolated-maven-settings.xml", *command[2:])
        if tool == "gradle" and (directory / "isolated-gradle-mirror.init.gradle").is_file():
            command = (*command[:2], "--init-script", "isolated-gradle-mirror.init.gradle", *command[2:])
        source = SAMPLES / language / name if SOURCE == "sample" and (SAMPLES / language / name).is_file() else TEMPLATES / language / name
        staged = directory / staged_name
        rendered = re.sub(r"@([A-Za-z][A-Za-z0-9]*)@", lambda m: VALUES[m[1]], source.read_text(encoding="utf-8"))
        actual = staged.read_text(encoding="utf-8")
        if not (actual.startswith(rendered) if tool == "cmake" and SOURCE == "template" else actual == rendered):
            raise RuntimeError(f"Staged configuration differs from source: {name}")
        original = staged.read_bytes()
        positive = run(directory, *command, record=False)
        if tool == "dotnet" and name == "global.json" and positive.stdout.strip() != json.loads(actual)["sdk"]["version"]:
            raise RuntimeError("Selected .NET SDK differs from global.json")
        if tool == "dotnet" and name in ("Directory.Build.props", "Directory.Build.targets"):
            properties = json.loads(positive.stdout)["Properties"]
            expected = {element.tag: element.text for element in ET.fromstring(actual).findall("./PropertyGroup/*")}
            if any(properties.get(key) != value for key, value in expected.items()):
                raise RuntimeError(f"MSBuild did not apply {name}")
        try:
            staged.write_bytes(invalid)
            negative = run(directory, *command, expect_failure=True, record=False)
        finally:
            staged.write_bytes(original)
        diagnostic = next((line for line in negative.stdout.splitlines()
                           if Path(name).name.lower() in line.lower() or "mycodex_config_probe" in line.lower()), "")
        if not diagnostic:
            raise RuntimeError(f"Consumer failure did not identify the altered configuration: {name}")
        checks.append({"path": source.relative_to(ROOT).as_posix(),
                       "sha256": hashlib.sha256(source.read_bytes().replace(b"\r\n", b"\n")).hexdigest(),
                       "stagedPath": staged_name, "arguments": list(command), "positiveExitCode": positive.returncode,
                       "negativeExitCode": negative.returncode, "diagnostic": diagnostic.strip()})
    report = directory / "compiled-configuration-probes.json"
    report.write_text(json.dumps(checks, indent=2), encoding="utf-8")


def require_junit_reports(directory):
    reports = list(directory.glob("TEST-*.xml"))
    if not reports:
        raise RuntimeError(f"No JUnit test reports in {directory}")
    count = 0
    for report in reports:
        root = ET.parse(report).getroot()
        count += int(root.get("tests", "0")) - int(root.get("skipped", "0"))
        if int(root.get("failures", "0")) or int(root.get("errors", "0")):
            raise RuntimeError(f"Failed tests in {report}")
    if count < 1:
        raise RuntimeError("No executed JUnit tests")
    REPORT["metrics"]["testsExecuted"] = count


def record_cmake_preset(directory, language, source):
    """Record the selected preset and values actually present in the CMake cache."""
    preset = json.loads((directory / "CMakePresets.json").read_text(encoding="utf-8"))
    selected = next(item for item in preset["configurePresets"] if item["name"] == "windows-msvc-x64")
    cache = {}
    for line in (directory / "out/build/windows-msvc-x64/CMakeCache.txt").read_text(encoding="utf-8").splitlines():
        if "=" in line and ":" in line.split("=", 1)[0] and not line.startswith(("#", "//")):
            key, value = line.split("=", 1)
            cache[key.split(":", 1)[0]] = value
    standard = "CMAKE_C_STANDARD" if language == "c" else "CMAKE_CXX_STANDARD"
    expected = {"CMAKE_GENERATOR": selected["generator"], "CMAKE_GENERATOR_PLATFORM": selected["architecture"],
                "BUILD_TESTING": "ON", standard: "17" if language == "c" else "23"}
    observed = {key: cache.get(key) for key in expected}
    if observed != expected:
        raise RuntimeError(f"CMake did not apply the selected preset: {observed}")
    if source.read_text(encoding="utf-8") != (directory / "CMakePresets.json").read_text(encoding="utf-8"):
        raise RuntimeError("Rendered CMake preset differs from the source")
    (directory / "cmake-cache-selection.json").write_text(json.dumps({
        "path": source.relative_to(ROOT).as_posix(), "sha256": hashlib.sha256(source.read_bytes()).hexdigest(),
        "preset": selected["name"], "cache": observed,
    }), encoding="utf-8")


def native_coverage_tool():
    """Locate the coverage console installed with Visual Studio 2022 Enterprise."""
    locator = Path(os.environ["ProgramFiles(x86)"]) / "Microsoft Visual Studio/Installer/vswhere.exe"
    result = subprocess.run([str(locator), "-latest", "-products", "*", "-version", "[17.0,18.0)",
                             "-property", "installationPath"], capture_output=True, text=True,
                            errors="replace", timeout=60, check=True)
    installation = result.stdout.strip()
    if not installation:
        raise RuntimeError("Visual Studio 2022 is unavailable for native coverage")
    tool = Path(installation) / "Common7/IDE/Extensions/Microsoft/CodeCoverage.Console/Microsoft.CodeCoverage.Console.exe"
    if not tool.is_file():
        raise FileNotFoundError(f"Visual Studio native coverage console is unavailable: {tool}")
    return tool


def native_coverage(language, directory):
    """Instrument the built test and bind its source-specific Cobertura report."""
    extension = "c" if language == "c" else "cpp"
    source = SAMPLES / language / "tests" / ("test." + extension)
    staged = directory / "tests" / ("test." + extension)
    if source.read_bytes() != staged.read_bytes():
        raise RuntimeError("Native test source differs from its sample")
    target = "sample_test" if SOURCE == "template" else f"{language}_template_test"
    executable = directory / "out/build/windows-msvc-x64/Debug" / (target + ".exe")
    tool = native_coverage_tool()
    run(directory, str(tool), "instrument", str(executable))
    report = directory / "native-coverage.cobertura.xml"
    run(directory, str(tool), "collect", "--output", str(report), "--output-format", "cobertura", str(executable))
    root = ET.parse(report).getroot()
    classes = [item for item in root.findall(".//class")
               if Path(item.get("filename", "")).resolve() == staged.resolve()]
    if root.tag != "coverage" or len(classes) != 1:
        raise RuntimeError("Missing or duplicate native test source coverage")
    lines = classes[0].findall("./lines/line")
    methods = classes[0].findall("./methods/method")
    covered_lines = sum(int(line.get("hits", "0")) > 0 for line in lines)
    covered_methods = sum(any(int(line.get("hits", "0")) > 0 for line in method.findall("./lines/line"))
                          for method in methods)
    if not lines or covered_lines != len(lines) or not methods or covered_methods != len(methods):
        raise RuntimeError("Incomplete native test source coverage")
    REPORT["coveredSources"] = [{"path": source.relative_to(ROOT).as_posix(),
                                 "sha256": hashlib.sha256(source.read_bytes().replace(b"\r\n", b"\n")).hexdigest()}]
    REPORT["metrics"].update(coverageLinesCovered=covered_lines, coverageLinesTotal=len(lines),
                             coverageMethodsCovered=covered_methods, coverageMethodsTotal=len(methods))


def cmake_source_coverage(language, directory):
    """Measure execution of the supported CMake command inventory from CMake's JSON trace."""
    source = TEMPLATES / language / "CMakeLists.txt"
    inventory = {}
    for number, line in enumerate(source.read_text(encoding="utf-8").splitlines(), 1):
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        match = re.fullmatch(r"\s*(cmake_minimum_required|project|set|add_library|target_compile_options)\([^()]*\)\s*", line, re.IGNORECASE)
        if not match:
            raise RuntimeError("CMake source contains commands outside the measured inventory")
        inventory[number] = match[1].lower()
    if not inventory:
        raise RuntimeError("Empty CMake source inventory")
    staged = directory / "CMakeLists.txt"
    trace = directory / "cmake-config-trace.jsonl"
    run(directory, "cmake", "--preset", "windows-msvc-x64", "-DCMAKE_EXE_LINKER_FLAGS=/PROFILE",
        f"--trace-source={staged}", "--trace-format=json-v1", f"--trace-redirect={trace}", record=False)
    records = [json.loads(line) for line in trace.read_text(encoding="utf-8").splitlines()]
    commands = [entry for entry in records if "cmd" in entry]
    trace_source = None
    observed = set()
    for entry in commands:
        name = entry["file"]
        if not isinstance(name, str) or not os.path.samefile(name, staged):
            raise RuntimeError("CMake trace source differs from the staged file")
        normalized = name.replace("\\", "/")
        if trace_source is None:
            trace_source = normalized
        elif normalized != trace_source:
            raise RuntimeError("CMake trace source spelling is inconsistent")
        observed.add((entry["line"], entry["cmd"].lower()))
    if not all(item in observed for item in inventory.items()):
        raise RuntimeError("CMake trace did not execute every source command")
    REPORT["cmakeSourceCoverage"] = {"path": source.relative_to(ROOT).as_posix(),
        "sha256": hashlib.sha256(source.read_bytes().replace(b"\r\n", b"\n")).hexdigest(),
        "statementsCovered": len(inventory), "statementsTotal": len(inventory),
        "stagedSource": trace_source}


def cmake_warning_query(directory, build):
    query = directory / build / ".cmake/api/v1/query"
    query.mkdir(parents=True, exist_ok=True)
    for name in ("codemodel-v2", "toolchains-v1"):
        (query / name).touch()


def cmake_warning_options(directory, build, target, language):
    """Check the compiler options generated for the actual consuming target."""
    reply = directory / build / ".cmake/api/v1/reply"
    indexes = list(reply.glob("index-*.json"))
    if len(indexes) != 1:
        raise RuntimeError("Missing or ambiguous CMake File API index")

    def read(name):
        return json.loads((reply / name).read_text(encoding="utf-8"))

    index = read(indexes[0].name)["reply"]
    model = read(index["codemodel-v2"]["jsonFile"])
    toolchains = read(index["toolchains-v1"]["jsonFile"])["toolchains"]
    compiler_language = "C" if language == "c" else "CXX"
    compilers = [item["compiler"] for item in toolchains if item["language"] == compiler_language]
    configurations = [item for item in model["configurations"] if item["name"] == "Debug"]
    if len(compilers) != 1 or len(configurations) != 1:
        raise RuntimeError("Missing or ambiguous CMake compiler or Debug configuration")
    targets = [item for item in configurations[0]["targets"] if item["name"] == target]
    if len(targets) != 1:
        raise RuntimeError("Missing or ambiguous CMake warning target")
    groups = read(targets[0]["jsonFile"])["compileGroups"]
    fragments = [fragment["fragment"] for group in groups if group["language"] == compiler_language
                 for fragment in group.get("compileCommandFragments", [])]
    compiler = compilers[0]
    compiler_id = compiler["id"]
    msvc = compiler_id == "MSVC" or Path(compiler["path"]).stem.lower() == "clang-cl"
    required = ["/W4"] if msvc else ["-Wall", "-Wextra", "-Wpedantic"]
    if compiler_id not in ("MSVC", "GNU", "Clang", "AppleClang") or not all(
            flag in " ".join(fragments).split() for flag in required):
        raise RuntimeError("CMake target warning options are incomplete or compiler is unsupported")
    evidence = {"target": target, "language": compiler_language, "compilerId": compiler_id,
                "compilerPath": compiler["path"], "fragments": fragments}
    (directory / "cmake-warning-options.json").write_text(json.dumps(evidence, indent=2), encoding="utf-8")


def cmake_sample(language, directory):
    for name in ("CMakeLists.txt", "CMakePresets.json"):
        render(configuration(language, name), directory / name)
    extension = "c" if language == "c" else "cpp"
    (directory / "tests").mkdir()
    shutil.copyfile(SAMPLES / language / "tests" / ("test." + extension),
                    directory / "tests" / ("test." + extension))
    if SOURCE != "sample":
        with (directory / "CMakeLists.txt").open("a", encoding="utf-8") as stream:
            stream.write("\ninclude(CTest)\nif(BUILD_TESTING)\n"
                         f"  add_executable(sample_test tests/test.{extension})\n"
                         "  target_link_libraries(sample_test PRIVATE ${PROJECT_NAME}_warnings)\n"
                         "  add_test(NAME sample_assertion COMMAND sample_test)\nendif()\n")
    run(directory, "cmake", "--list-presets")
    build = "out/build/windows-msvc-x64" if os.name == "nt" else "build"
    cmake_warning_query(directory, build)
    if os.name == "nt":
        run(directory, "cmake", "--preset", "windows-msvc-x64", "-DCMAKE_EXE_LINKER_FLAGS=/PROFILE")
        record_cmake_preset(directory, language, configuration(language, "CMakePresets.json"))
        run(directory, "cmake", "--build", "--preset", "windows-msvc-x64-debug")
        run(directory, "ctest", "--preset", "windows-msvc-x64-debug", "--output-junit", str(directory / "Test.xml"), "--no-tests=error")
    else:
        # Non-Windows portability check. The supplied preset targets MSVC.
        run(directory, "cmake", "-S", ".", "-B", "build", "-DCMAKE_BUILD_TYPE=Debug")
        run(directory, "cmake", "--build", "build", "--config", "Debug")
        run(directory, "ctest", "--test-dir", "build", "-C", "Debug", "--output-on-failure",
            "--no-tests=error", "--output-junit", "Test.xml")
    target = "sample_test" if SOURCE == "template" else f"{language}_template_test"
    cmake_warning_options(directory, build, target, language)
    root = ET.parse(directory / "Test.xml").getroot()
    count = len(root.findall(".//testcase"))
    if count < 1 or int(root.get("failures", "0")) or int(root.get("errors", "0")):
        raise RuntimeError("CTest did not pass any tests")
    REPORT["metrics"]["testsExecuted"] = count
    if os.name == "nt":
        native_coverage(language, directory)
        if SOURCE == "template":
            cmake_source_coverage(language, directory)


def verify_csharp_program(directory):
    source = SAMPLES / "cSharp/Program.cs"
    staged = directory / "SampleApp/Program.cs"
    original = staged.read_bytes()
    if original.replace(b"\r\n", b"\n") != source.read_bytes().replace(b"\r\n", b"\n") or original.count(b"!= 42") != 1:
        raise RuntimeError("C# fixture source differs or assertion is missing")
    positive = run(directory, "dotnet", "run", "--project", "SampleApp/VerificationSample.csproj")
    if "CSharp consumer assertion passed." not in positive.stdout:
        raise RuntimeError("C# fixture assertion output missing")
    altered = original.replace(b"!= 42", b"!= 43")
    try:
        staged.write_bytes(altered)
        build = run(directory, "dotnet", "build", "SampleApp/VerificationSample.csproj", record=False)
        negative = run(directory, "dotnet", "run", "--no-build", "--project", "SampleApp/VerificationSample.csproj",
                       expect_failure=True, record=False)
        if negative.returncode != 1 or "CSharp consumer assertion passed." in negative.stdout:
            raise RuntimeError("C# fixture negative control failed")
    finally:
        staged.write_bytes(original)
    evidence = {"path": source.relative_to(ROOT).as_posix(),
                "sha256": hashlib.sha256(original.replace(b"\r\n", b"\n")).hexdigest(),
                "alteredSha256": hashlib.sha256(altered.replace(b"\r\n", b"\n")).hexdigest(),
                "positiveExitCode": positive.returncode, "positiveOutput": positive.stdout.strip(),
                "negativeBuildExitCode": build.returncode, "negativeExitCode": negative.returncode,
                "negativeArguments": ["dotnet", "run", "--no-build", "--project", "SampleApp/VerificationSample.csproj"]}
    (directory / "csharp-fixture-control.json").write_text(json.dumps(evidence, indent=2), encoding="utf-8")


def dotnet_sample(directory):
    for name in ("Directory.Build.props", "Directory.Build.targets", "global.json"):
        render(configuration("cSharp", name), directory / name)
    sdk = run(directory, "dotnet", "--version", record=False).stdout.strip()
    if sdk != json.loads((directory / "global.json").read_text(encoding="utf-8"))["sdk"]["version"]:
        raise RuntimeError("Selected .NET SDK differs from global.json")
    REPORT["toolVersion"] = sdk
    editorconfig = (SAMPLES / "cSharp/.editorconfig" if SOURCE == "sample"
                    else TEMPLATES / "cSharp/editorconfig.fragment")
    render(editorconfig, directory / ".editorconfig")
    if SOURCE == "sample":
        sample = directory / "SampleApp"
        render(SAMPLES / "cSharp/VerificationSample.csproj", sample / "VerificationSample.csproj")
        shutil.copyfile(SAMPLES / "cSharp/Program.cs", sample / "Program.cs")
        run(directory, "dotnet", "format", "whitespace", "SampleApp/VerificationSample.csproj")
        run(directory, "dotnet", "format", "whitespace", "SampleApp/VerificationSample.csproj", "--verify-no-changes")
        verify_csharp_program(directory)
    library = directory / "Library"
    tests = directory / "Tests"
    library.mkdir()
    tests.mkdir()
    (library / "Library.csproj").write_text('<Project Sdk="Microsoft.NET.Sdk"><PropertyGroup><TargetFramework>net10.0</TargetFramework></PropertyGroup></Project>', encoding="utf-8")
    (library / "Arithmetic.cs").write_text("""namespace Sample;

public static class Arithmetic
{
    public static int Add(int left, int right)
    {
        if (left == 0)
        {
            return right;
        }

        return left + right;
    }
}
""", encoding="utf-8")
    (tests / "Sample.Tests.csproj").write_text("""<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup><TargetFramework>net10.0</TargetFramework><IsTestProject>true</IsTestProject><IsPackable>false</IsPackable></PropertyGroup>
  <ItemGroup>
    <ProjectReference Include="../Library/Library.csproj" />
    <PackageReference Include="Microsoft.NET.Test.Sdk" Version="17.14.1" />
    <PackageReference Include="xunit" Version="2.9.3" />
    <PackageReference Include="xunit.runner.visualstudio" Version="3.1.1" PrivateAssets="all" />
  </ItemGroup>
</Project>""", encoding="utf-8")
    (tests / "SampleTests.cs").write_text("""using Xunit;

namespace Sample.Tests;

public sealed class SampleTests
{
    [Theory]
    [InlineData(20, 22, 42)]
    [InlineData(0, 22, 22)]
    public void AddsIntegers(int left, int right, int expected) => Assert.Equal(expected, Arithmetic.Add(left, right));
}
""", encoding="utf-8")
    run(directory, "dotnet", "format", "whitespace", "Library/Library.csproj")
    run(directory, "dotnet", "format", "whitespace", "Library/Library.csproj", "--verify-no-changes")
    run(directory, "dotnet", "test", "Tests/Sample.Tests.csproj", "--configuration", "Debug",
        "--logger", "trx;LogFileName=results.trx")
    results = ET.parse(tests / "TestResults/results.trx").getroot()
    counters = results.find(".//{*}Counters")
    if counters is None or int(counters.get("passed", "0")) < 1:
        raise RuntimeError("No passed .NET tests")
    REPORT["metrics"]["testsExecuted"] = int(counters.get("passed", "0"))
    report = tests / "coverage.cobertura.xml"
    root = ET.parse(report).getroot()
    if int(root.get("lines-valid", "0")) < 1 or float(root.get("line-rate", "0")) < 1:
        raise RuntimeError("Missing or incomplete Coverlet line coverage")
    methods = root.findall(".//class/methods/method")
    REPORT["metrics"].update(coveredLines=int(root.get("lines-covered", "0")),
                             totalLines=int(root.get("lines-valid", "0")),
                             coveredBranches=int(root.get("branches-covered", "0")),
                             totalBranches=int(root.get("branches-valid", "0")),
                             coveredMethods=sum(any(int(line.get("hits", "0")) > 0
                                                    for line in method.findall("./lines/line")) for method in methods),
                             totalMethods=len(methods))


def jvm_negative_controls(language, tool, directory):
    """Run rejection probes away from the positive test and coverage reports."""
    with tempfile.TemporaryDirectory(prefix="mycodexagent-jvm-negative-") as temp:
        isolated = Path(temp) / "consumer"
        shutil.copytree(directory, isolated)
        if tool == "maven":
            maven_plugin_security_probe(language, isolated)
            shutil.copyfile(isolated / "maven-plugin-security.json", directory / "maven-plugin-security.json")
        run_jvm_negative_controls(language, tool, isolated)
        shutil.copyfile(isolated / "compiled-jvm-negative-controls.json",
                        directory / "compiled-jvm-negative-controls.json")
        if language == "kotlin" and tool == "maven":
            shutil.copyfile(isolated / "compiled-jvm-mixed-sources.json",
                            directory / "compiled-jvm-mixed-sources.json")


def maven_plugin_security_probe(language, directory):
    """Inspect only selected plugin realms without logging Maven debug output."""
    executable = shutil.which("mvn")
    if not executable:
        raise FileNotFoundError("Required tool is unavailable: mvn")
    arguments = ["mvn", "-X", "-B"]
    if (directory / "isolated-maven-settings.xml").is_file():
        arguments += ["-s", "isolated-maven-settings.xml"]
    arguments.extend(["clean", "verify"])
    if language == "kotlin":
        (directory / "src/main/java").mkdir(parents=True, exist_ok=True)
    process = subprocess.run([executable, *arguments[1:]], cwd=directory, stdout=subprocess.PIPE,
                             stderr=subprocess.STDOUT, text=True, errors="replace", timeout=900)
    if process.returncode != 0:
        raise RuntimeError("Maven plugin realm verification failed")
    expected = {
        "org.apache.maven.plugins:maven-antrun-plugin": {"org.codehaus.plexus:plexus-utils": VALUES["plexusUtilsVersion"]},
    }
    expected.update({
        "org.apache.maven.plugins:maven-clean-plugin": {"org.codehaus.plexus:plexus-utils": VALUES["plexusUtils4Version"]},
        "org.jacoco:jacoco-maven-plugin": {"org.codehaus.plexus:plexus-utils": VALUES["plexusUtilsVersion"],
                                           "commons-io:commons-io": VALUES["commonsIoVersion"]},
        "org.apache.maven.plugins:maven-compiler-plugin": {
            "org.codehaus.plexus:plexus-utils": VALUES["plexusUtils4Version" if language == "java" else "plexusUtilsVersion"],
            "commons-io:commons-io": VALUES["commonsIoVersion"]},
        "org.apache.maven.plugins:maven-resources-plugin": {"org.codehaus.plexus:plexus-utils": VALUES["plexusUtilsVersion"]},
    })
    if language == "java":
        expected["org.apache.maven.plugins:maven-checkstyle-plugin"] = {
            "org.codehaus.plexus:plexus-utils": VALUES["plexusUtils4Version"],
            "org.apache.commons:commons-lang3": VALUES["commonsLang3Version"]}
    if language == "kotlin":
        expected["org.apache.maven.plugins:maven-jar-plugin"] = {
            "org.codehaus.plexus:plexus-utils": VALUES["plexusUtilsVersion"],
            "commons-io:commons-io": VALUES["commonsIoVersion"]}
        expected["org.jetbrains.kotlin:kotlin-maven-plugin"] = {
            "org.codehaus.plexus:plexus-utils": VALUES["plexusUtilsVersion"],
            "commons-io:commons-io": VALUES["commonsIoVersion"]}
        expected["org.apache.maven.plugins:maven-resources-plugin"].update({
            "commons-io:commons-io": VALUES["commonsIoVersion"],
            "org.apache.commons:commons-lang3": VALUES["commonsLang3Version"]})
        expected.update({
            "org.codehaus.mojo:build-helper-maven-plugin": {"org.codehaus.plexus:plexus-utils": VALUES["plexusUtils4Version"]},
            "com.github.ozsie:detekt-maven-plugin": {"org.codehaus.plexus:plexus-utils": VALUES["plexusUtilsVersion"]},
            "com.github.gantsign.maven:ktlint-maven-plugin": {
                "org.codehaus.plexus:plexus-utils": VALUES["plexusUtilsVersion"],
                "commons-io:commons-io": VALUES["commonsIoVersion"],
                "org.apache.commons:commons-lang3": VALUES["commonsLang3Version"]},
        })
    realms = {}
    current = None
    for line in process.stdout.splitlines():
        match = re.search(r"Created new class realm (?:plugin|extension)>([^:\s]+:[^:\s]+):[^\s]+", line)
        if match:
            current = match.group(1)
            if current in expected:
                if current in realms:
                    raise RuntimeError("Duplicate Maven plugin realm")
                realms[current] = {}
        dependency = re.search(r"Included:\s+([^:\s]+:[^:\s]+):jar:([^:\s]+)(?::[^\s]+)?", line)
        if (dependency and current == "com.github.gantsign.maven:ktlint-maven-plugin" and
                dependency.group(1) in {"org.apache.maven.doxia:doxia-site-renderer", "org.apache.velocity:velocity",
                                        "org.apache.velocity:velocity-tools", "commons-lang:commons-lang"}):
            raise RuntimeError("Unsupported Maven site dependency is present in the ktlint realm")
        if dependency and current in expected and dependency.group(1) in expected[current]:
            group = dependency.group(1)
            if group in realms[current]:
                raise RuntimeError("Duplicate Maven plugin dependency")
            realms[current][group] = dependency.group(2)
    if realms != expected:
        raise RuntimeError("Maven plugin realm dependency versions differ from the expected patched versions")
    (directory / "maven-plugin-security.json").write_text(
        json.dumps({"arguments": arguments, "exitCode": process.returncode, "realms": realms}, indent=2),
        encoding="utf-8")


def run_jvm_negative_controls(language, tool, directory):
    """Require real consumers to reject stale or missing coverage and Kotlin lint violations."""
    if tool == "maven":
        base = ["mvn", "-B"]
        if (directory / "isolated-maven-settings.xml").is_file():
            base += ["-s", "isolated-maven-settings.xml"]
        data = directory / "target/jacoco.exec"
        skip = ["-DskipTests", "verify"]
        agent = ["-Djacoco.skip=true", "verify"]
        detekt = ["verify"]
        ktlint = ["generate-sources", "generate-test-sources",
                  "com.github.gantsign.maven:ktlint-maven-plugin:check"]
    else:
        base = ["gradle", "--no-daemon"]
        if (directory / "isolated-gradle-mirror.init.gradle").is_file():
            base += ["--init-script", "isolated-gradle-mirror.init.gradle"]
        data = directory / "build/jacoco/test.exec"
        skip = ["-x", "test", "jacocoTestCoverageVerification"]
        agent = ["jacocoTestCoverageVerification"]
        detekt = ["detekt"]
        ktlint = ["ktlintMainSourceSetCheck"]
    if not data.is_file() or not data.stat().st_size:
        raise RuntimeError("Missing positive JaCoCo data before negative controls")
    previous = data.read_bytes()
    checks = []

    def reject(name, arguments, diagnostic, seeded=False):
        result = run(directory, *base, *arguments, expect_failure=True, record=False)
        line = next((line.strip() for line in result.stdout.splitlines() if diagnostic in line), None)
        if not line or result.returncode == 0:
            raise RuntimeError(f"Unexpected JVM negative control failure: {name}")
        checks.append({"name": name, "arguments": base + arguments, "exitCode": result.returncode,
                       "diagnostic": line, "staleDataSeeded": seeded})

    data.write_bytes(previous)
    reject("skipped-tests-with-stale-data", skip, "JaCoCo execution data is missing or empty.", True)
    if data.exists():
        raise RuntimeError("Stale JaCoCo data survived the skipped-test control")
    if tool == "gradle":
        build = directory / "build.gradle.kts"
        original = build.read_bytes()
        try:
            build.write_bytes(original + b"\n tasks.test { extensions.configure<JacocoTaskExtension> { isEnabled = false } }\n")
            reject("agent-disabled", agent, "JaCoCo execution data is missing or empty.")
        finally:
            build.write_bytes(original)
    else:
        reject("agent-disabled", agent, "JaCoCo execution data is missing or empty.")
    if language == "kotlin":
        source = directory / "src/main/kotlin/org/mycodexagent/verification/VerificationSample.kt"
        original = source.read_bytes()
        try:
            source.write_bytes(original + b"\nfun BadName(): Int = 1\n")
            reject("detekt-violation", detekt, "FunctionNaming")
            source.write_bytes(original + b"\nval badlyFormatted=1\n")
            reject("ktlint-violation", ktlint, "Missing spacing around")
        finally:
            source.write_bytes(original)
    (directory / "compiled-jvm-negative-controls.json").write_text(
        json.dumps(checks, indent=2), encoding="utf-8")
    if language == "kotlin" and tool == "maven":
        package = "org/mycodexagent/verification"
        kotlin = "package org.mycodexagent.verification\nclass MixedKotlin { fun value(): Int = MixedJava.value() }\n"
        java = ("package org.mycodexagent.verification; public class MixedJava { "
                "public static int value() { return 7; } "
                "public static int useKotlin() { return new MixedKotlin().value(); } }\n")
        test_kotlin = "package org.mycodexagent.verification\nclass MixedKotlinTest { fun value(): Int = MixedJavaTest.value() }\n"
        test_java = ("package org.mycodexagent.verification; public class MixedJavaTest { "
                     "public static int value() { return 7; } "
                     "public static int useKotlin() { return new MixedKotlinTest().value(); } }\n")
        for scope, suffix, content in (("main/kotlin", "MixedKotlin.kt", kotlin),
                                       ("main/java", "MixedJava.java", java),
                                       ("test/kotlin", "MixedKotlinTest.kt", test_kotlin),
                                       ("test/java", "MixedJavaTest.java", test_java)):
            path = directory / "src" / scope / package / suffix
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(content, encoding="utf-8")
        command = base + ["test-compile"]
        result = run(directory, *command, record=False)
        classes = [f"target/{folder}/{package}/{name}.class" for folder, name in (
            ("classes", "MixedKotlin"), ("classes", "MixedJava"),
            ("test-classes", "MixedKotlinTest"), ("test-classes", "MixedJavaTest"))]
        if result.returncode != 0 or not all((directory / path).is_file() for path in classes):
            raise RuntimeError("Mixed Java/Kotlin source compilation is incomplete")
        (directory / "compiled-jvm-mixed-sources.json").write_text(
            json.dumps({"arguments": command, "exitCode": result.returncode, "classes": classes}, indent=2),
            encoding="utf-8")


def jvm_sample(language, tool, directory):
    if language not in ("java", "kotlin") or tool not in ("gradle", "maven"):
        raise ValueError("JVM sample requires java or kotlin and gradle or maven")
    names = ["build.gradle.kts", "gradle.properties"] if tool == "gradle" else ["pom.xml"]
    if language == "kotlin":
        names.append("detekt.yml")
    else:
        names.append("config/checkstyle/checkstyle.xml")
    for name in names:
        render(configuration(language, name), directory / name)
    if language == "kotlin":
        editorconfig = (SAMPLES / "kotlin/.editorconfig" if SOURCE == "sample"
                        else TEMPLATES / "kotlin/editorconfig.fragment")
        render(editorconfig, directory / ".editorconfig")
    shutil.copytree(SAMPLES / language / "src", directory / "src")
    if tool == "gradle" and SOURCE == "template":
        extension = "java" if language == "java" else "kt"
        fixture = SAMPLES / language / f"src/test/{language}/org/mycodexagent/verification/VerificationSampleTest.{extension}"
        staged = directory / fixture.relative_to(SAMPLES / language)
        content = staged.read_bytes().replace(b"\r\n", b"\n")
        if content != fixture.read_bytes().replace(b"\r\n", b"\n"):
            raise RuntimeError("Staged JVM fixture differs from its source")
        REPORT["fixtureSources"] = [{"path": fixture.relative_to(ROOT).as_posix(),
                                   "sha256": hashlib.sha256(content).hexdigest()}]
    if tool == "gradle":
        gradle_check(directory)
        require_junit_reports(directory / "build/test-results/test")
        coverage = directory / "build/reports/jacoco/test/jacocoTestReport.xml"
    else:
        maven_verify(directory)
        require_junit_reports(directory / "target/surefire-reports")
        coverage = directory / "target/site/jacoco/jacoco.xml"
    if not coverage.is_file() or ET.parse(coverage).getroot().tag != "report":
        raise RuntimeError("Missing JaCoCo XML report")
    counters = ET.parse(coverage).getroot().findall("counter")
    for counter in counters:
        kind = counter.get("type", "").lower()
        REPORT["metrics"][kind + "Covered"] = int(counter.get("covered", "0"))
        REPORT["metrics"][kind + "Total"] = int(counter.get("covered", "0")) + int(counter.get("missed", "0"))
    if SOURCE == "template":
        jvm_negative_controls(language, tool, directory)
    source = next((SAMPLES / language / "src/main").rglob("VerificationSample.*"))
    # Text source identity uses UTF-8 bytes with CRLF normalized to LF.
    REPORT["coveredSources"] = [{"path": source.relative_to(ROOT).as_posix(),
                                 "sha256": hashlib.sha256(source.read_bytes().replace(b"\r\n", b"\n")).hexdigest()}]


def main():
    global SOURCE
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(errors="replace")
    parser = argparse.ArgumentParser()
    parser.add_argument("language", choices=["c", "cpp", "cSharp", "java", "kotlin"])
    parser.add_argument("--tool", choices=["gradle", "maven", "cmake", "dotnet"], default="gradle")
    parser.add_argument("--source", choices=["template", "sample"], default="template")
    parser.add_argument("--evidence-dir", type=Path)
    args = parser.parse_args()
    SOURCE = args.source
    evidence = args.evidence_dir.resolve() if args.evidence_dir else None
    if evidence:
        evidence.mkdir(parents=True, exist_ok=True)
    REPORT.update(source=args.source, language=args.language, tool=args.tool if args.language in ("java", "kotlin") else
                  "dotnet" if args.language == "cSharp" else "cmake", status="failed")
    REPORT.update(commit=os.getenv("GITHUB_SHA"), runId=os.getenv("GITHUB_RUN_ID"),
                  runAttempt=os.getenv("GITHUB_RUN_ATTEMPT"))
    try:
        with tempfile.TemporaryDirectory(prefix="mycodexagent-compiled-") as temp:
            directory = Path(temp)
            tool = {"c": "cmake", "cpp": "cmake", "cSharp": "dotnet"}.get(
                args.language, "mvn" if args.tool == "maven" else "gradle")
            executable = shutil.which(tool)
            if not executable:
                raise FileNotFoundError(f"Required tool is unavailable: {tool}")
            version = subprocess.run([executable, "--version"], cwd=directory, capture_output=True,
                                     text=True, errors="replace", timeout=60, check=True)
            REPORT["toolVersion"] = (version.stdout + version.stderr).strip()
            try:
                if args.language in ("c", "cpp"):
                    cmake_sample(args.language, directory)
                elif args.language == "cSharp":
                    dotnet_sample(directory)
                else:
                    jvm_sample(args.language, args.tool, directory)
                configuration_probes(args.language, REPORT["tool"], directory)
                REPORT["status"] = "passed"
            finally:
                if evidence:
                    for pattern in ("**/TEST-*.xml", "**/coverage.cobertura.xml", "**/*.trx",
                                    "**/reports/spotbugs/*.xml",
                                    "**/*.dump", "**/*.dumpstream",
                                    "**/jacoco.xml", "**/jacocoTestReport.xml", "**/Test.xml",
                                    "**/cmake-cache-selection.json", "**/cmake-warning-options.json", "**/native-coverage.cobertura.xml",
                                    "**/compiled-configuration-probes.json", "**/compiled-jvm-negative-controls.json", "**/compiled-jvm-mixed-sources.json", "**/maven-plugin-security.json", "**/cmake-config-trace.jsonl", "**/csharp-fixture-control.json",
                                    "**/isolated-gradle-mirror.init.gradle"):
                        for source in directory.glob(pattern):
                            relative = source.relative_to(directory)
                            target = evidence / relative
                            target.parent.mkdir(parents=True, exist_ok=True)
                            shutil.copyfile(source, target)
                            REPORT["rawReports"].append({"path": relative.as_posix(),
                                "sha256": hashlib.sha256(target.read_bytes()).hexdigest()})
    except (OSError, RuntimeError, subprocess.SubprocessError, ET.ParseError, ValueError) as error:
        REPORT["error"] = str(error)
    finally:
        output = json.dumps(REPORT, ensure_ascii=False, indent=2)
        if evidence:
            (evidence / "report.json").write_text(output, encoding="utf-8")
        print(output)
    return 0 if REPORT["status"] == "passed" else 1


if __name__ == "__main__":
    sys.exit(main())
