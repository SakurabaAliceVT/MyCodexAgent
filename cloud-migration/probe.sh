#!/usr/bin/env sh
# Unexecuted, read-only dependency inventory proposal; no installation or network.
set -u
for tool in git pwsh python3 node npm java javac mvn gradle cmake cc c++ go rustc cargo dotnet lua bash flyway codex; do
    if command -v "$tool" >/dev/null 2>&1; then
        printf '%s: ' "$tool"
        "$tool" --version 2>&1 | head -n 1 || true
    else
        printf '%s: unavailable\n' "$tool"
    fi
done
if command -v pwsh >/dev/null 2>&1; then
    pwsh -NoProfile -Command 'Get-Module -ListAvailable Pester,PSScriptAnalyzer | Select-Object Name,Version'
fi
