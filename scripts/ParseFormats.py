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

for relative in filter(None, tracked):
    path = root / pathlib.PurePosixPath(relative)
    suffix = path.suffix.lower()
    if suffix not in {".toml", ".json", ".yaml", ".yml", ".xml", ".props", ".targets"}:
        continue
    try:
        content = path.read_bytes().decode("utf-8-sig", errors="strict")
        if suffix == ".toml":
            tomllib.loads(content)
        elif suffix == ".json":
            json.loads(content, object_pairs_hook=reject_duplicate_json_pairs)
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
        results.append({"path": relative, "parser": "skill-frontmatter", "status": "pass"})
    except Exception as error:
        results.append({"path": relative, "parser": "skill-frontmatter", "status": "fail", "error": str(error)})

print(json.dumps({"available": True, "pythonVersion": python_version, "yamlVersion": yaml_version, "results": results}, ensure_ascii=False))
raise SystemExit(1 if any(item["status"] == "fail" for item in results) else 0)
