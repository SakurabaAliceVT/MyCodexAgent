"""Exercise language configuration templates in disposable projects. Missing tools fail closed.

Requires Python with pytest, pytest-cov, ruff and mypy for python; Go and pwsh for go;
Cargo, rustfmt, clippy, cargo-llvm-cov and pwsh for rust; Lua, luacheck and stylua
for lua; Bash and ShellCheck for shellScript; Flyway with H2 support for sql;
PowerShell, Pester and PSScriptAnalyzer for powerShell.
"""
import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import tomllib
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TEMPLATES = ROOT / "templates/languages"
REPORT = {"appliedTemplates": [], "commands": [], "metrics": {}, "rawReports": [], "configurationChecks": []}


def write(root, name, content):
    target = root / name
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(content, encoding="utf-8", newline="\n")


def apply(root, language, name, destination=None):
    source = TEMPLATES / language / name
    target = root / (destination or name)
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(source, target)
    REPORT["appliedTemplates"].append(source.relative_to(ROOT).as_posix())


def run(root, *args):
    executable = shutil.which(args[0])
    if not executable:
        raise FileNotFoundError(f"Required tool unavailable: {args[0]}")
    result = subprocess.run([executable, *args[1:]], cwd=root, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, text=True, errors="replace", timeout=900)
    REPORT["commands"].append({"arguments": list(args), "exitCode": result.returncode})
    print(result.stdout, flush=True)
    result.check_returncode()
    return result.stdout


# Deliberately invalid configurations used only in the disposable project.
INVALID_CONFIG = {
    "pyproject.toml": "[invalid\n",
    "rustfmt.toml": "[invalid\n",
    "stylua.toml": "[invalid\n",
    ".luacheckrc": 'error("MYCODEXAGENT_INVALID_CONFIG")\n',
    ".shellcheckrc": "invalid-directive\n",
    "flyway.conf": "flyway.mycodexagentInvalidSetting=true\n",
    "PSScriptAnalyzerSettings.psd1": "@{ Invalid = \n",
}


def probe_configuration(root, name, command_arguments):
    """Require the same consumer to reject a deliberately invalid configuration."""
    target = root / name
    original = target.read_bytes()
    try:
        target.write_text(INVALID_CONFIG[name], encoding="utf-8", newline="\n")
        executable = shutil.which(command_arguments[0])
        if not executable:
            raise FileNotFoundError(f"Required tool unavailable: {command_arguments[0]}")
        result = subprocess.run([executable, *command_arguments[1:]], cwd=root, stdout=subprocess.PIPE,
                                stderr=subprocess.STDOUT, text=True, errors="replace", timeout=900)
        output = result.stdout
        # ShellCheck silently accepts unknown shell values on some versions.
        # A malformed directive must produce its configuration parse diagnostic.
        diagnostic = (re.search(r"SC1134", output) and ".shellcheckrc" in output) if name == ".shellcheckrc" else re.search(
            r"error|invalid|failed|parse|unknown|unsupported", output, re.I)
        if result.returncode <= 0 or not diagnostic:
            raise RuntimeError(f"Consumer did not reject invalid configuration: {name}: {output[:300]}")
        return {"arguments": list(command_arguments), "exitCode": result.returncode, "output": output[:4096]}
    finally:
        target.write_bytes(original)


def record_configuration(root, language, name, command_arguments):
    """Bind a successful consumer command to the exact applied configuration."""
    source = TEMPLATES / language / name
    applied = root / name
    # Text source identity normalizes CRLF to LF across checkout platforms.
    source_hash = hashlib.sha256(source.read_bytes().replace(b"\r\n", b"\n")).hexdigest()
    source_bytes = source.read_bytes()
    applied_bytes = applied.read_bytes()
    if language == "shellScript" and name == ".shellcheckrc":
        # ShellCheck runs on Linux; preserve the template content while using LF.
        source_bytes = source_bytes.replace(b"\r\n", b"\n")
        applied_bytes = applied_bytes.replace(b"\r\n", b"\n")
    if applied_bytes != source_bytes:
        raise RuntimeError(f"Applied configuration differs from its template: {name}")
    if name.endswith(".toml"):
        tomllib.loads(applied.read_text(encoding="utf-8"))
    matches = [index for index, command in enumerate(REPORT["commands"])
               if command["exitCode"] == 0 and command["arguments"] == command_arguments]
    if len(matches) != 1:
        raise RuntimeError(f"Missing or duplicate successful configuration consumer: {name}")
    probe = probe_configuration(root, name, command_arguments)
    REPORT["configurationChecks"].append({
        "path": source.relative_to(ROOT).as_posix(), "sha256": source_hash,
        "commandIndex": matches[0], "syntaxParsed": True, "assertionsPassed": 1, "invalidConfigProbe": probe,
    })


def probe_ruff_quotes(root):
    """Verify the configured quote style and its valid opposite with Ruff."""
    config = root / "pyproject.toml"
    probe = root / "quote_probe.py"
    original = config.read_bytes()
    try:
        probe.write_bytes(b'pattern = "hello"\r\n')
        run(root, sys.executable, "-m", "ruff", "format", "--config", "pyproject.toml", probe.name)
        if probe.read_text(encoding="utf-8").strip() != "pattern = 'hello'":
            raise RuntimeError("Ruff did not apply single quotes")
        old = b'quote-style = "single"'
        if original.count(old) != 1:
            raise RuntimeError("Ruff quote setting is missing or duplicated")
        config.write_bytes(original.replace(old, b'quote-style = "double"'))
        probe.write_bytes(b"pattern = 'hello'\r\n")
        run(root, sys.executable, "-m", "ruff", "format", "--config", "pyproject.toml", probe.name)
        if probe.read_text(encoding="utf-8").strip() != 'pattern = "hello"':
            raise RuntimeError("Ruff did not apply the changed quote setting")
    finally:
        config.write_bytes(original)
        probe.unlink(missing_ok=True)


def python_sample(root):
    apply(root, "python", "pyproject.toml")
    write(root, "src/sample.py", "def add(left: int, right: int) -> int:\n    if left == 0:\n        return right\n    return left + right\n")
    write(root, "tests/test_sample.py", "from sample import add\n\n\ndef test_add() -> None:\n    assert add(20, 22) == 42\n    assert add(0, 22) == 22\n")
    for source in (root / "src/sample.py", root / "tests/test_sample.py"):
        source.write_bytes(source.read_bytes().replace(b"\n", b"\r\n"))
    probe_ruff_quotes(root)
    check = (sys.executable, "-m", "ruff", "check", "--config", "pyproject.toml", "src", "tests")
    run(root, *check)
    run(root, sys.executable, "-m", "ruff", "format", "--config", "pyproject.toml", "--check", "src", "tests")
    run(root, sys.executable, "-m", "mypy", "--config-file", "pyproject.toml", "src", "tests")
    run(root, sys.executable, "-m", "pytest", "-c", "pyproject.toml", "--cov-config=pyproject.toml",
        "--cov=src", "--cov-report=json:coverage.json", "--cov-report=term", "--junitxml=results.xml", "-o", "pythonpath=src")
    record_configuration(root, "python", "pyproject.toml", list(check))
    totals = json.loads((root / "coverage.json").read_text(encoding="utf-8"))["totals"]
    suites = ET.parse(root / "results.xml").getroot()
    count = sum(int(suite.get("tests", "0")) - int(suite.get("skipped", "0"))
                for suite in suites.findall("testsuite"))
    if count < 1:
        raise RuntimeError("No executed Python tests")
    REPORT["metrics"]["testsExecuted"] = count
    REPORT["metrics"].update(coveredLines=totals["covered_lines"], totalLines=totals["num_statements"],
                             coveredBranches=totals["covered_branches"], totalBranches=totals["num_branches"])
    if totals["num_statements"] < 1 or totals["missing_lines"] or totals["missing_branches"]:
        raise RuntimeError("Incomplete Python coverage")


def measure_coverage_script(root, language):
    """Measure the copied PowerShell script with Pester in the same process."""
    source = TEMPLATES / language / "coverage.ps1"
    digest = hashlib.sha256(source.read_bytes().replace(b"\r\n", b"\n")).hexdigest()
    if hashlib.sha256((root / "coverage.ps1").read_bytes().replace(b"\r\n", b"\n")).hexdigest() != digest:
        raise RuntimeError("Coverage script differs from its template")
    write(root, "verify-coverage.ps1", """param([string]$Language, [string]$TestPath)
$ErrorActionPreference = 'Stop'
$c = New-PesterConfiguration
$c.Run.Path = $TestPath
$c.Run.PassThru = $true
$env:INTERPRETED_COVERAGE_LANGUAGE = $Language
$c.CodeCoverage.Enabled = $true
$c.CodeCoverage.Path = (Join-Path (Get-Location).Path 'coverage.ps1')
$c.CodeCoverage.OutputPath = (Join-Path (Get-Location).Path 'coverage.xml')
$c.CodeCoverage.CoveragePercentTarget = 100
$c.TestResult.Enabled = $true
$c.TestResult.OutputPath = (Join-Path (Get-Location).Path 'results.xml')
$r = Invoke-Pester -Configuration $c
if ($r.FailedCount -gt 0 -or $r.PassedCount -lt 1 -or $r.SkippedCount -gt 0) { exit 1 }
""")
    command = ["pwsh", "-NoProfile", "-File", "verify-coverage.ps1", "-Language", language,
               "-TestPath", str(ROOT / "tests/InterpretedCoverage.Tests.ps1")]
    run(root, *command)
    if hashlib.sha256((root / "coverage.ps1").read_bytes().replace(b"\r\n", b"\n")).hexdigest() != digest:
        raise RuntimeError("Coverage script changed during measurement")
    coverage = ET.parse(root / "coverage.xml").getroot()
    for kind in ("INSTRUCTION", "LINE", "METHOD"):
        counter = coverage.find(f"./counter[@type='{kind}']")
        if counter is None or int(counter.get("covered", "0")) < 1 or int(counter.get("missed", "0")) != 0:
            raise RuntimeError(f"Incomplete script coverage: {kind}")
    results = ET.parse(root / "results.xml").getroot()
    if int(results.get("total", "0")) < 1 or any(int(results.get(k, "0")) for k in ("errors", "failures", "skipped", "not-run", "invalid")):
        raise RuntimeError("Invalid script test results")
    REPORT.setdefault("scriptCoverageChecks", []).append({
        "path": source.relative_to(ROOT).as_posix(), "sha256": digest,
        "commandIndex": len(REPORT["commands"]) - 1,
    })


def go_sample(root):
    apply(root, "go", "coverage.ps1")
    write(root, "go.mod", "module example.com/sample\n\ngo 1.22\n")
    write(root, "sample.go", "package sample\n\nfunc Add(a, b int) int { return a + b }\n")
    write(root, "sample_test.go", 'package sample\n\nimport "testing"\n\nfunc TestAdd(t *testing.T) {\n\tif Add(20, 22) != 42 {\n\t\tt.Fatal("unexpected sum")\n\t}\n}\n')
    formatted = run(root, "gofmt", "-l", "sample.go", "sample_test.go")
    if formatted.strip():
        raise RuntimeError("Go formatting differs")
    run(root, "go", "vet", "./...")
    run(root, "go", "test", "-coverprofile=coverage.out", "./...")
    run(root, "go", "tool", "cover", "-func=coverage.out")
    # The template checks the unrounded blocks. Record the metric only after it succeeds.
    run(root, "pwsh", "-NoProfile", "-File", "coverage.ps1")
    REPORT["metrics"]["statementPercent"] = 100
    measure_coverage_script(root, "go")


def rust_sample(root):
    apply(root, "rust", "coverage.ps1")
    apply(root, "rust", "rustfmt.toml")
    write(root, "Cargo.toml", '[package]\nname = "sample"\nversion = "0.1.0"\nedition = "2021"\n')
    write(root, "src/lib.rs", "pub fn add(left: i32, right: i32) -> i32 {\n    left + right\n}\n\n#[cfg(test)]\nmod tests {\n    #[test]\n    fn adds() {\n        assert_eq!(super::add(20, 22), 42);\n    }\n}\n")
    source = root / "src/lib.rs"
    source.write_bytes(source.read_bytes().replace(b"\n", b"\r\n"))
    format_command = ["cargo", "fmt", "--check", "--", "--config-path", "rustfmt.toml"]
    run(root, *format_command)
    record_configuration(root, "rust", "rustfmt.toml", format_command)
    run(root, "cargo", "clippy", "--all-targets", "--all-features", "--", "-D", "warnings")
    run(root, "pwsh", "-NoProfile", "-File", "coverage.ps1")
    run(root, "cargo", "llvm-cov", "--json", "--output-path", "coverage.json")
    measure_coverage_script(root, "rust")
    totals = json.loads((root / "coverage.json").read_text(encoding="utf-8"))["data"][0]["totals"]
    for name in ("lines", "regions", "functions"):
        REPORT["metrics"][name + "Covered"] = totals[name]["covered"]
        REPORT["metrics"][name + "Total"] = totals[name]["count"]


def lua_sample(root):
    apply(root, "lua", ".luacheckrc")
    apply(root, "lua", "stylua.toml")
    write(root, "sample.lua", "local function add(a, b)\n    return a + b\nend\n\nreturn { add = add }\n")
    write(root, "test.lua", 'local sample = require("sample")\n\nassert(sample.add(20, 22) == 42)\n')
    for source in (root / "sample.lua", root / "test.lua"):
        source.write_bytes(source.read_bytes().replace(b"\n", b"\r\n"))
    format_command = ["stylua", "--config-path", "stylua.toml", "--check", "sample.lua", "test.lua"]
    lint_command = ["luacheck", "--config", ".luacheckrc", "sample.lua", "test.lua"]
    run(root, *format_command)
    run(root, *lint_command)
    record_configuration(root, "lua", "stylua.toml", format_command)
    record_configuration(root, "lua", ".luacheckrc", lint_command)
    run(root, "lua", "test.lua")


def shell_sample(root):
    apply(root, "shellScript", ".shellcheckrc")
    config = root / ".shellcheckrc"
    config.write_bytes(config.read_bytes().replace(b"\r\n", b"\n"))
    write(root, "sample.sh", '#!/usr/bin/env bash\nset -euo pipefail\n\nadd() {\n    printf "%s\\n" "$(($1 + $2))"\n}\n')
    write(root, "test.sh", '#!/usr/bin/env bash\nset -euo pipefail\n\n# shellcheck source=sample.sh\nsource ./sample.sh\n[[ "$(add 20 22)" == 42 ]]\n')
    run(root, "bash", "-n", "sample.sh")
    run(root, "bash", "-n", "test.sh")
    # ShellCheck discovers .shellcheckrc in the consumer's working directory.
    lint_command = ["shellcheck", "-x", "sample.sh", "test.sh"]
    run(root, *lint_command)
    record_configuration(root, "shellScript", ".shellcheckrc", lint_command)
    run(root, "bash", "test.sh")


def sql_sample(root):
    apply(root, "sql", "flyway.conf")
    write(root, "db/migration/V1__create_sample.sql", "CREATE TABLE sample (id INTEGER PRIMARY KEY, value_text VARCHAR(20) NOT NULL);\nINSERT INTO sample VALUES (1, 'sample');\n")
    url = "jdbc:h2:file:" + (root / "database").as_posix()
    options = ["-configFiles=flyway.conf", "-url=" + url, "-user=sa", "-password="]
    run(root, "flyway", *options, "migrate")
    record_configuration(root, "sql", "flyway.conf", ["flyway", *options, "migrate"])
    run(root, "flyway", *options, "validate")
    run(root, "flyway", *options, "info")


def powershell_sample(root):
    apply(root, "powerShell", "PSScriptAnalyzerSettings.psd1")
    sample = ROOT / "docs/verification/samples/languages/powerShell"
    for name in ("src", "tests"):
        shutil.copytree(sample / name, root / name)
    write(root, "verify.ps1", """param([Parameter(Mandatory)][string]$SettingsPath)
$ErrorActionPreference = 'Stop'
$issues = @(Invoke-ScriptAnalyzer -Path ./src -Recurse -Settings $SettingsPath)
if ($issues.Count -gt 0) { $issues | Out-String | Write-Error }
$config = New-PesterConfiguration
$config.Run.Path = './tests'
$config.Run.PassThru = $true
$config.CodeCoverage.Enabled = $true
$config.CodeCoverage.Path = './src'
$config.CodeCoverage.OutputPath = './coverage.xml'
$config.CodeCoverage.CoveragePercentTarget = 100
$config.TestResult.Enabled = $true
$config.TestResult.OutputPath = './results.xml'
$result = Invoke-Pester -Configuration $config
if ($result.FailedCount -gt 0 -or $result.PassedCount -lt 1) { exit 1 }
""")
    command = ["pwsh", "-NoProfile", "-File", "verify.ps1", "-SettingsPath", "PSScriptAnalyzerSettings.psd1"]
    run(root, *command)
    record_configuration(root, "powerShell", "PSScriptAnalyzerSettings.psd1", command)
    results = ET.parse(root / "results.xml").getroot()
    REPORT["metrics"]["testsExecuted"] = int(results.get("total", "0"))
    coverage = ET.parse(root / "coverage.xml").getroot()
    for counter in coverage.findall("counter"):
        kind = counter.get("type", "").lower()
        REPORT["metrics"][kind + "Covered"] = int(counter.get("covered", "0"))
        REPORT["metrics"][kind + "Total"] = int(counter.get("covered", "0")) + int(counter.get("missed", "0"))


SAMPLES = {"python": python_sample, "go": go_sample, "rust": rust_sample, "lua": lua_sample,
           "shellScript": shell_sample, "sql": sql_sample, "powerShell": powershell_sample}


def main():
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(errors="replace")
    parser = argparse.ArgumentParser()
    parser.add_argument("language", choices=SAMPLES)
    parser.add_argument("--evidence-dir", type=Path, required=True)
    args = parser.parse_args()
    evidence = args.evidence_dir.resolve()
    evidence.mkdir(parents=True, exist_ok=True)
    REPORT.update(language=args.language, tool=args.language, status="failed", commit=os.getenv("GITHUB_SHA"),
                  runId=os.getenv("GITHUB_RUN_ID"), runAttempt=os.getenv("GITHUB_RUN_ATTEMPT"))
    try:
        with tempfile.TemporaryDirectory(prefix="mycodexagent-consumer-") as temp:
            root = Path(temp)
            try:
                version_command = {
                    "python": (sys.executable, "--version"), "go": ("go", "version"),
                    "rust": ("cargo", "--version"), "lua": ("lua", "-v"),
                    "shellScript": ("bash", "--version"), "sql": ("flyway", "-v"),
                    "powerShell": ("pwsh", "--version"),
                }[args.language]
                REPORT["toolVersion"] = run(root, *version_command).strip()
                SAMPLES[args.language](root)
                REPORT["status"] = "passed"
            finally:
                for name in ("coverage.json", "coverage.out", "results.xml", "coverage.xml"):
                    source = root / name
                    if source.is_file():
                        target = evidence / name
                        shutil.copyfile(source, target)
                        REPORT["rawReports"].append({"path": name, "sha256": hashlib.sha256(target.read_bytes()).hexdigest()})
    except (OSError, RuntimeError, subprocess.SubprocessError, ValueError) as error:
        REPORT["error"] = str(error)
    (evidence / "report.json").write_text(json.dumps(REPORT, indent=2), encoding="utf-8")
    return 0 if REPORT["status"] == "passed" else 1


if __name__ == "__main__":
    sys.exit(main())
