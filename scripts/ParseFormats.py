"""Standard-library TOML/JSON/XML checks and PyYAML syntax checks for Test-Repository.ps1."""

from __future__ import annotations

import json
import pathlib
import subprocess
import sys
import tomllib
import xml.etree.ElementTree as ElementTree

try:
    import yaml
except ImportError:
    print(json.dumps({"available": False, "error": "PyYAML 6.0.4 is required for YAML syntax checks."}))
    raise SystemExit(2)


root = pathlib.Path(sys.argv[1]).resolve()
python_version = sys.version.split()[0]
yaml_version = yaml.__version__
tracked = subprocess.run(
    ["git", "-C", str(root), "ls-files", "-z"], check=True, capture_output=True
).stdout.decode("utf-8").split("\0")
results = []


def reject_duplicate_json_pairs(pairs):
    value = {}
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
        allowed_events = {"PreToolUse", "PermissionRequest", "PostToolUse", "PreCompact", "PostCompact", "SessionStart", "SessionEnd", "SubagentStart", "SubagentStop", "UserPromptSubmit", "Stop", "Interrupt"}
        for event, groups in parsed["hooks"].items():
            if event not in allowed_events or not isinstance(groups, list):
                raise ValueError(f"Hook event or matcher group has an unsupported type: {event}.")
            for group in groups:
                if not isinstance(group, dict) or not isinstance(group.get("hooks"), list) or not group["hooks"]:
                    raise ValueError(f"Hook event {event} requires a nonempty handler list.")
                for handler in group["hooks"]:
                    if not isinstance(handler, dict) or handler.get("type") != "command" or not isinstance(handler.get("commandWindows"), str) or not handler["commandWindows"].strip():
                        raise ValueError(f"Hook event {event} requires a Windows command handler.")
                    timeout = handler.get("timeout")
                    if not isinstance(timeout, int) or isinstance(timeout, bool) or timeout < 1 or timeout > (3 if event == "SessionEnd" else 30):
                        raise ValueError(f"Hook event {event} timeout is outside the approved limit.")

for relative in filter(None, tracked):
    path = root / pathlib.PurePosixPath(relative)
    suffix = path.suffix.lower()
    if suffix not in {".toml", ".json", ".yaml", ".yml", ".xml", ".props", ".targets"}:
        continue
    try:
        content = path.read_bytes().decode("utf-8-sig", errors="strict")
        if suffix == ".toml":
            parsed = tomllib.loads(content)
            validate_semantics(relative, parsed)
        elif suffix == ".json":
            parsed = json.loads(content, object_pairs_hook=reject_duplicate_json_pairs)
            validate_semantics(relative, parsed)
        elif suffix in {".yaml", ".yml"}:
            list(yaml.safe_load_all(content))
        else:
            ElementTree.fromstring(content)
        results.append({"path": relative, "parser": suffix.lstrip("."), "status": "pass"})
    except Exception as error:  # The message is parser output only; never include file contents.
        results.append({"path": relative, "parser": suffix.lstrip("."), "status": "fail", "error": str(error)})

for manifest in sorted((root / "skills").glob("*/SKILL.md")):
    relative = manifest.relative_to(root).as_posix()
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
        if not content.split("---", 2)[2].strip():
            raise ValueError("Skill instructions must not be empty.")
        results.append({"path": relative, "parser": "skill-frontmatter", "status": "pass"})
    except Exception as error:
        results.append({"path": relative, "parser": "skill-frontmatter", "status": "fail", "error": str(error)})

print(json.dumps({"available": True, "pythonVersion": python_version, "yamlVersion": yaml_version, "results": results}, ensure_ascii=False))
raise SystemExit(1 if any(item["status"] == "fail" for item in results) else 0)
