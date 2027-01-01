#!/usr/bin/env sh
# Unexecuted PATH lookup proposal. It does not execute the located tools.
set -u
for tool in git pwsh python3 node npm java javac mvn gradle cmake cc c++ go rustc cargo dotnet lua bash flyway codex; do
    if command -v "$tool" >/dev/null 2>&1; then
        printf '%s: ' "$tool"
        command -v "$tool"
    else
        printf '%s: unavailable\n' "$tool"
    fi
done
