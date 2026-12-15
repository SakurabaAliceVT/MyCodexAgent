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
              compilerPluginVersion="3.13.0", surefireVersion="3.5.2",
              checkstylePluginVersion="3.6.0", checkstyleVersion="10.21.1",
              pmdVersion="7.8.0", spotbugsPluginVersion="6.0.26", spotbugsVersion="4.8.6",
              kotlinVersion="2.0.21", detektVersion="1.23.7",
              ktlintPluginVersion="12.1.2", ktlintVersion="1.3.1", coroutinesTestVersion="1.9.0",
              vcpkgBaseline="0" * 40)


def render(source, destination):
    text = source.read_text(encoding="utf-8")
    text = re.sub(r"@([A-Za-z][A-Za-z0-9]*)@", lambda m: VALUES[m[1]], text)
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_text(text, encoding="utf-8")
    REPORT["appliedTemplates"].append(source.relative_to(ROOT).as_posix())


def configuration(language, name):
    sample = SAMPLES / language / name
    return sample if SOURCE == "sample" and sample.is_file() else TEMPLATES / language / name


def run(directory, *command):
    print("+", *command, flush=True)
    executable = shutil.which(command[0])
    if executable is None:
        raise FileNotFoundError(f"Required tool is unavailable: {command[0]}")
    environment = os.environ.copy()
    if command[0] == "dotnet":
        environment.update(DOTNET_GENERATE_ASPNET_CERTIFICATE="false",
                           DOTNET_CLI_HOME=str(directory / ".dotnet-home"),
                           NUGET_PACKAGES=str(directory / ".nuget-packages"),
                           DOTNET_NOLOGO="true", DOTNET_CLI_TELEMETRY_OPTOUT="true")
    result = subprocess.run((executable, *command[1:]), cwd=directory, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, text=True, errors="replace", timeout=900,
                            env=environment)
    print(result.stdout, flush=True)
    REPORT["commands"].append({"arguments": list(command), "exitCode": result.returncode})
    result.check_returncode()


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
                         "  add_test(NAME sample_assertion COMMAND sample_test)\nendif()\n")
    run(directory, "cmake", "--list-presets")
    if os.name == "nt":
        run(directory, "cmake", "--preset", "windows-msvc-x64")
        record_cmake_preset(directory, language, configuration(language, "CMakePresets.json"))
        run(directory, "cmake", "--build", "--preset", "windows-msvc-x64-debug")
        run(directory, "ctest", "--preset", "windows-msvc-x64-debug", "--output-junit", str(directory / "Test.xml"), "--no-tests=error")
    else:
        # Non-Windows portability check. The supplied preset targets MSVC.
        run(directory, "cmake", "-S", ".", "-B", "build", "-DCMAKE_BUILD_TYPE=Debug")
        run(directory, "cmake", "--build", "build", "--config", "Debug")
        run(directory, "ctest", "--test-dir", "build", "-C", "Debug", "--output-on-failure",
            "--no-tests=error", "--output-junit", "Test.xml")
    root = ET.parse(directory / "Test.xml").getroot()
    count = len(root.findall(".//testcase"))
    if count < 1 or int(root.get("failures", "0")) or int(root.get("errors", "0")):
        raise RuntimeError("CTest did not pass any tests")
    REPORT["metrics"]["testsExecuted"] = count


def dotnet_sample(directory):
    for name in ("Directory.Build.props", "Directory.Build.targets", "global.json"):
        render(configuration("cSharp", name), directory / name)
    editorconfig = (SAMPLES / "cSharp/.editorconfig" if SOURCE == "sample"
                    else TEMPLATES / "cSharp/editorconfig.fragment")
    render(editorconfig, directory / ".editorconfig")
    if SOURCE == "sample":
        sample = directory / "SampleApp"
        render(SAMPLES / "cSharp/VerificationSample.csproj", sample / "VerificationSample.csproj")
        shutil.copyfile(SAMPLES / "cSharp/Program.cs", sample / "Program.cs")
        run(directory, "dotnet", "format", "whitespace", "SampleApp/VerificationSample.csproj")
        run(directory, "dotnet", "format", "whitespace", "SampleApp/VerificationSample.csproj", "--verify-no-changes")
        run(directory, "dotnet", "run", "--project", "SampleApp/VerificationSample.csproj")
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
    if language == "kotlin" and tool == "maven":
        # Maven's Kotlin extension uses the Java source roots in this template.
        for scope in ("main", "test"):
            (directory / "src" / scope / "kotlin").rename(directory / "src" / scope / "java")
        test = next((directory / "src/test/java").rglob("*.kt"))
        test.write_text(test.read_text(encoding="utf-8").replace("import kotlin.test.Test",
                        "import org.junit.jupiter.api.Test"), encoding="utf-8")
    if tool == "gradle":
        run(directory, "gradle", "--no-daemon", "check")
        require_junit_reports(directory / "build/test-results/test")
        coverage = directory / "build/reports/jacoco/test/jacocoTestReport.xml"
    else:
        run(directory, "mvn", "-B", "verify")
        require_junit_reports(directory / "target/surefire-reports")
        coverage = directory / "target/site/jacoco/jacoco.xml"
    if not coverage.is_file() or ET.parse(coverage).getroot().tag != "report":
        raise RuntimeError("Missing JaCoCo XML report")
    counters = ET.parse(coverage).getroot().findall("counter")
    for counter in counters:
        kind = counter.get("type", "").lower()
        REPORT["metrics"][kind + "Covered"] = int(counter.get("covered", "0"))
        REPORT["metrics"][kind + "Total"] = int(counter.get("covered", "0")) + int(counter.get("missed", "0"))
    source = next((SAMPLES / language / "src/main").rglob("VerificationSample.*"))
    REPORT["coveredSources"] = [{"path": source.relative_to(ROOT).as_posix(),
                                 "sha256": hashlib.sha256(source.read_bytes()).hexdigest()}]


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
                REPORT["status"] = "passed"
            finally:
                if evidence:
                    for pattern in ("**/TEST-*.xml", "**/coverage.cobertura.xml", "**/*.trx",
                                    "**/reports/spotbugs/*.xml",
                                    "**/*.dump", "**/*.dumpstream",
                                    "**/jacoco.xml", "**/jacocoTestReport.xml", "**/Test.xml",
                                    "**/cmake-cache-selection.json"):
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
