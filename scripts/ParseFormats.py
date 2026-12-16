"""Validate tracked structured documents with real parsers."""

from __future__ import annotations

import json
import pathlib
import subprocess
import sys
import tomllib
import xml.etree.ElementTree as ElementTree
from collections.abc import Iterable

try:
    import yaml
except ImportError:  # Report a machine-readable prerequisite failure to the caller.
    yaml = None


SUPPORTED_SUFFIXES = {".toml", ".json", ".yaml", ".yml", ".xml", ".props", ".targets"}


def reject_duplicate_json_pairs(pairs: Iterable[tuple[str, object]]) -> dict[str, object]:
    """JSON object hook that rejects duplicate keys instead of silently replacing them."""
    value: dict[str, object] = {}
    for key, item in pairs:
        if key in value:
            raise ValueError(f"duplicate JSON key: {key}")
        value[key] = item
    return value


def validate_semantics(relative: str, parsed: object) -> None:
    """Check approved consumer-specific fields after syntax parsing."""
    if relative == "config.toml":
        if not isinstance(parsed, dict):
            raise ValueError("Codex config must be a TOML table.")
        if parsed.get("approval_policy") != "on-request":
            raise ValueError("Codex config requires approval_policy=on-request.")
        if parsed.get("sandbox_mode") != "workspace-write":
            raise ValueError("Codex config requires sandbox_mode=workspace-write.")
        sandbox = parsed.get("sandbox_workspace_write")
        if not isinstance(sandbox, dict) or sandbox.get("network_access") is not True:
            raise ValueError("Codex config requires sandbox_workspace_write.network_access=true.")
        agents = parsed.get("agents")
        if not isinstance(agents, dict) or agents.get("enabled") is not True or agents.get("max_concurrent_threads_per_session") != 6:
            raise ValueError("Codex config requires enabled agents and a concurrency limit of six.")
        servers = parsed.get("mcp_servers")
        docs = servers.get("openaiDeveloperDocs") if isinstance(servers, dict) else None
        if not isinstance(docs, dict) or docs.get("url") != "https://developers.openai.com/mcp":
            raise ValueError("Codex config requires the official OpenAI Docs MCP endpoint.")
        if "model" in parsed or "model_reasoning_effort" in parsed:
            raise ValueError("The main Codex model and reasoning effort must remain user-selected.")
    elif relative.startswith("agents/") and relative.endswith(".toml"):
        if not isinstance(parsed, dict):
            raise ValueError("Agent definition must be a TOML table.")
        required = ("name", "description", "model", "model_reasoning_effort", "developer_instructions")
        if any(not isinstance(parsed.get(key), str) or not parsed[key].strip() for key in required):
            raise ValueError("Agent definition is missing a required nonempty string field.")
        if parsed["model"] != "gpt-6-luna":
            raise ValueError("Agent model does not match the approved model identifier.")
        if parsed["model_reasoning_effort"] not in {"low", "medium", "high"}:
            raise ValueError("Agent reasoning effort is not an approved value.")
    elif relative == "hooks/hooks.json":
        if not isinstance(parsed, dict) or not isinstance(parsed.get("hooks"), dict):
            raise ValueError("Hook configuration must contain a hooks object.")
        allowed_events = {
            "PreToolUse", "PermissionRequest", "PostToolUse", "PreCompact", "PostCompact",
            "SessionStart", "SessionEnd", "SubagentStart", "SubagentStop", "UserPromptSubmit",
            "Stop", "Interrupt",
        }
        for event, groups in parsed["hooks"].items():
            if event not in allowed_events or not isinstance(groups, list):
                raise ValueError(f"Hook event or matcher group has an unsupported type: {event}.")
            for group in groups:
                if not isinstance(group, dict) or not isinstance(group.get("hooks"), list) or not group["hooks"]:
                    raise ValueError(f"Hook event {event} requires a nonempty handler list.")
                for handler in group["hooks"]:
                    if (
                        not isinstance(handler, dict)
                        or handler.get("type") != "command"
                        or not isinstance(handler.get("command"), str)
                        or not handler["command"].strip()
                        or not isinstance(handler.get("commandWindows"), str)
                        or not handler["commandWindows"].strip()
                    ):
                        raise ValueError(f"Hook event {event} requires a command and a Windows command override.")
                    timeout = handler.get("timeout")
                    if not isinstance(timeout, int) or isinstance(timeout, bool) or timeout < 1 or timeout > (3 if event == "SessionEnd" else 30):
                        raise ValueError(f"Hook event {event} timeout is outside the approved limit.")


def parse_structured_file(relative: str, content: str) -> str:
    """Parse a supported file, perform its semantic checks, and return parser name."""
    suffix = pathlib.PurePosixPath(relative).suffix.lower()
    if suffix not in SUPPORTED_SUFFIXES:
        raise ValueError("unsupported structured-file extension")
    if suffix == ".toml":
        parsed = tomllib.loads(content)
        validate_semantics(relative, parsed)
        return "toml"
    if suffix == ".json":
        parsed = json.loads(content, object_pairs_hook=reject_duplicate_json_pairs)
        validate_semantics(relative, parsed)
        return "json"
    if suffix in {".yaml", ".yml"}:
        if yaml is None:
            raise RuntimeError("PyYAML 6.0.4 is required for YAML syntax checks.")
        list(yaml.safe_load_all(content))
        return suffix[1:]
    ElementTree.fromstring(content)
    return suffix[1:]


def validate_skill_manifest(root: pathlib.Path, manifest: pathlib.Path) -> dict[str, str]:
    """Validate Skill front matter using PyYAML and approved metadata constraints."""
    relative = manifest.relative_to(root).as_posix()
    if yaml is None:
        return {"path": relative, "parser": "skill-frontmatter", "status": "fail", "error": "PyYAML 6.0.4 is required for Skill metadata checks."}
    try:
        content = manifest.read_text(encoding="utf-8-sig")
        if not content.startswith("---\n"):
            raise ValueError("SKILL.md must begin with YAML front matter.")
        parts = content.split("---", 2)
        if len(parts) != 3:
            raise ValueError("SKILL.md front matter is not closed.")
        metadata = yaml.safe_load(parts[1])
        if not isinstance(metadata, dict):
            raise ValueError("Skill front matter must be a YAML mapping.")
        for field in ("name", "description"):
            if not isinstance(metadata.get(field), str) or not metadata[field].strip():
                raise ValueError(f"Skill front matter requires a nonempty string field: {field}.")
        if metadata["name"] != manifest.parent.name:
            raise ValueError("Skill name must match its directory name.")
        if len(metadata["name"]) > 64 or any(character not in "abcdefghijklmnopqrstuvwxyz0123456789-" for character in metadata["name"]):
            raise ValueError("Skill name uses unsupported characters or exceeds 64 characters.")
        if len(metadata["description"]) > 1024:
            raise ValueError("Skill description exceeds 1,024 characters.")
        if not parts[2].strip():
            raise ValueError("Skill instructions must not be empty.")
        return {"path": relative, "parser": "skill-frontmatter", "status": "pass"}
    except (OSError, UnicodeError, ValueError, yaml.YAMLError) as error:
        return {"path": relative, "parser": "skill-frontmatter", "status": "fail", "error": str(error)}


def validate_repository(root: pathlib.Path) -> dict[str, object]:
    """Validate Git-tracked structured documents and Skill metadata below root."""
    root = root.resolve()
    if yaml is None:
        return {"available": False, "error": "PyYAML 6.0.4 is required for YAML syntax checks."}
    try:
        completed = subprocess.run(
            ["git", "-C", str(root), "ls-files", "-z"], check=True, capture_output=True
        )
        tracked = completed.stdout.decode("utf-8").split("\0")
    except (OSError, subprocess.CalledProcessError, UnicodeError) as error:
        return {"available": True, "error": f"Unable to enumerate tracked files: {error}", "results": []}

    results: list[dict[str, str]] = []
    for relative in filter(None, tracked):
        path = root / pathlib.PurePosixPath(relative)
        suffix = path.suffix.lower()
        if suffix not in SUPPORTED_SUFFIXES:
            continue
        try:
            content = path.read_bytes().decode("utf-8-sig", errors="strict")
            parser = parse_structured_file(relative, content)
            results.append({"path": relative, "parser": parser, "status": "pass"})
        except (OSError, UnicodeError, ValueError, RuntimeError, ElementTree.ParseError, tomllib.TOMLDecodeError) as error:
            results.append({"path": relative, "parser": suffix[1:], "status": "fail", "error": str(error)})

    for manifest in sorted((root / "skills").glob("*/SKILL.md")):
        results.append(validate_skill_manifest(root, manifest))
    return {"available": True, "pythonVersion": sys.version.split()[0], "yamlVersion": yaml.__version__, "results": results}


def main(arguments: list[str] | None = None) -> int:
    """Command-line entry point used by the PowerShell repository validator."""
    values = sys.argv[1:] if arguments is None else arguments
    if len(values) != 1:
        print(json.dumps({"available": False, "error": "Expected one repository root argument."}))
        return 2
    report = validate_repository(pathlib.Path(values[0]))
    print(json.dumps(report, ensure_ascii=False))
    if report.get("error"):
        return 2
    return int(any(item["status"] == "fail" for item in report["results"]))


if __name__ == "__main__":
    raise SystemExit(main())
