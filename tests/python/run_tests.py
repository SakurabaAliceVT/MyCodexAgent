"""Run the required Python test set and emit a deterministic JSON result."""

from __future__ import annotations

import argparse
import json
import pathlib
import subprocess
import sys
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
TEST_ROOT = pathlib.Path(__file__).resolve().parent


def main() -> int:
    arguments = argparse.ArgumentParser()
    arguments.add_argument("--report", required=True, type=pathlib.Path)
    options = arguments.parse_args()
    manifest_path = ROOT / "docs" / "verification" / "requiredPythonTests.txt"
    errors: list[str] = []
    try:
        manifest = manifest_path.read_text(encoding="utf-8").splitlines()
    except (OSError, UnicodeError) as error:
        manifest = []
        errors.append(f"Required Python test manifest cannot be read: {error}")
    registered = [line for line in manifest if line and not line.startswith("#")]
    if not registered:
        errors.append("Required Python test manifest is empty.")
    if len(set(registered)) != len(registered):
        errors.append("Required Python test manifest has duplicate identifiers.")
    if any(value != value.strip() or "\t" in value for value in registered):
        errors.append("Required Python test manifest contains malformed identifiers.")

    sys.path.insert(0, str(TEST_ROOT))
    suite = unittest.defaultTestLoader.discover(str(TEST_ROOT), pattern="test*.py")

    def identifiers(test_suite: unittest.TestSuite) -> list[str]:
        found: list[str] = []
        for item in test_suite:
            if isinstance(item, unittest.TestSuite):
                found.extend(identifiers(item))
            else:
                found.append(item.id())
        return found

    discovered = sorted(identifiers(suite))
    if not discovered:
        errors.append("Python test discovery found no tests.")
    if sorted(registered) != discovered:
        errors.append("Required Python test identifiers do not exactly match discovered tests.")
    result = unittest.TextTestRunner(verbosity=2).run(suite)
    report = {
        "schemaVersion": 1,
        "commit": subprocess.run(["git", "-C", str(ROOT), "rev-parse", "HEAD"], check=True, capture_output=True, text=True).stdout.strip(),
        "discovered": discovered,
        "testsRun": result.testsRun,
        "failures": len(result.failures),
        "errors": len(result.errors),
        "skipped": len(result.skipped),
        "expectedFailures": len(result.expectedFailures),
        "unexpectedSuccesses": len(result.unexpectedSuccesses),
        "manifestErrors": errors,
    }
    options.report.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    return int(bool(errors) or result.testsRun == 0 or bool(result.failures or result.errors or result.skipped or result.expectedFailures or result.unexpectedSuccesses))


if __name__ == "__main__":
    raise SystemExit(main())
