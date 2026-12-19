# Isolated Codex Hook manual test

This procedure tests the project-local Hook trust prompt without writing to the normal user Codex home or any existing project. It creates a fresh repository and a separate `CODEX_HOME` as sibling directories directly under the current user's `%LOCALAPPDATA%`. It does not change ACLs on `%LOCALAPPDATA%`, other existing user directories, or the regular Codex home. Do not copy credentials from the regular Codex home.

Before creating either directory, the helper checks `%LOCALAPPDATA%` and every ancestor for reparse points, resolvable trusted owners, and ACL rights that could change an ancestor's DACL/owner, replace a path component, or race creation in `%LOCALAPPDATA%`. Unresolvable ACL principals and nontrusted allow rules with relevant rights cause a fail-closed refusal. After creation, it verifies that each directory is a plain directory owned by the current user or the trusted local Administrators group (for an elevated runner), then disables inherited ACLs and verifies the resulting rules before copying repository content. If any check cannot be completed, preparation fails closed and no ACL on an existing user directory is changed. Do not work around a refusal by loosening ACLs or moving the test to the system temporary directory; have the parent ACL reviewed through the normal project process.

## Prepare the disposable repository

From the repository root, run:

```powershell
pwsh -NoProfile -File docs/verification/Prepare-HookManualTest.ps1
```

The script creates a unique disposable Git repository under `%LOCALAPPDATA%` containing only `.codex/hooks.json`, `.gitignore`, `scripts/Invoke-StateHook.ps1`, `scripts/StateHook.psm1`, and `scripts/StateStore.psm1`, then makes an isolated local commit. By default, it also creates the existing empty sibling `CODEX_HOME` and preserves that behavior. For an explicitly requested short home, pass `-CodexHomePath` with a direct child of `%LOCALAPPDATA%` named `MCA-HOME` or `MCA-HOME-<32 hex GUID>`. The helper refuses collisions, protects both directories before writing markers or copying repository content, and emits a cleanup command bound to the matched marker pair. Copy the emitted `repository`, `codexHome`, and `commit` values into the test notes. Verify both paths are beneath the current user's `%LOCALAPPDATA%` and are the helper's newly created paths. Do not push this repository.

## Trust and run the normal path

In the same PowerShell window, use the emitted paths:

```powershell
$env:CODEX_HOME = '<emitted codexHome>'
codex --no-daemon --cd '<emitted repository>'
```

If the isolated home asks for authentication, sign in through the normal Codex flow. The temporary home may receive its own auth/config data; do not copy any files from the regular home. In Codex, run `/hooks`, inspect the displayed `.codex/hooks.json` entries and command paths, and trust only this exact test definition. Then start a new session in the repository.

Expected normal result: Codex invokes the SessionStart `startup` event; the hook completes successfully; a minimal `.codex/state/<session>.json` appears, is ignored by Git, has schema version 1 and empty task/approval collections, and contains no inferred approval. Confirm `git status --short` shows no tracked state file or other test changes. Run `/compact` once; the configured pre/post compact checks should complete without a hook error. Exit Codex normally to exercise SessionEnd.

## Check an abnormal input safely

Close the Codex session first. This direct child-process probe exercises fail-closed input parsing; it is not evidence that Codex emitted a malformed event:

```powershell
'[]' | pwsh -NoProfile -NonInteractive -File '<emitted repository>\scripts\Invoke-StateHook.ps1'
```

Expected result: one JSON response with `continue` set to `false`; the command exits without creating or changing state. Never corrupt the real state file during this test. Corrupt/missing state and recovery cases are already covered by the isolated Pester fixtures; actual Codex resume/restore behavior remains a separate manual test.

## Evidence to record

Record only: Windows build, `codex --version`, PowerShell version, isolated repository commit, whether `/hooks` showed the exact reviewed project source, whether the normal startup/compact/end events produced the expected result, whether the malformed-input probe returned `continue: false`, and the final `git status --short`. Do not include the session ID, prompts, transcript, auth data, or full state JSON. Label direct child-process results separately from observed Codex events.

## Candidate acceptance with CLI and Desktop

Run the existing preparation helper from the clean candidate checkout. Use the generated private fixture and its separate home. Record the candidate SHA, Windows build and architecture, Codex version and PowerShell version.

```powershell
$source = (git rev-parse --show-toplevel).Trim()
$candidate = (git -C $source rev-parse HEAD).Trim()
$fixtureId = [guid]::NewGuid().ToString('N')
$repoPath = Join-Path $env:LOCALAPPDATA "MyCodexAgent-HookTest-$fixtureId"
$codexHomePath = Join-Path $env:LOCALAPPDATA 'MCA-HOME'
if (Test-Path -LiteralPath $codexHomePath) { throw 'MCA-HOME already exists. Do not reuse or overwrite it; review the existing path and choose a fresh approved home name.' }
$fixture = (pwsh -NoProfile -File "$source/docs/verification/Prepare-HookManualTest.ps1" -TestRoot $repoPath -CodexHomePath $codexHomePath | ConvertFrom-Json)
if ($LASTEXITCODE -ne 0) { throw 'Isolated fixture preparation failed.' }
$repo = $fixture.repository
$codexHome = $fixture.codexHome
git -C $repo fetch --no-tags $source $candidate
if ($LASTEXITCODE -ne 0) { throw 'Candidate fetch failed' }
git -C $repo checkout --detach FETCH_HEAD
if ($LASTEXITCODE -ne 0) { throw 'Candidate checkout failed' }
git -C $repo switch -c "codex/hook-acceptance-$fixtureId"
if ($LASTEXITCODE -ne 0) { throw 'Could not create an attached local branch for Hook state recording.' }
$ignorePath = Join-Path $repo '.gitignore'
$ignoreText = [IO.File]::ReadAllText($ignorePath)
if ($ignoreText -notmatch '(?m)^\.codex/state/$') {
    $separator = if ($ignoreText.EndsWith("`n")) { '' } else { "`r`n" }
    [IO.File]::WriteAllText($ignorePath, $ignoreText + $separator + ".codex/state/`r`n", [Text.UTF8Encoding]::new($false))
    git -C $repo add -- .gitignore
    if ($LASTEXITCODE -ne 0) { throw 'Could not stage the fixture-only state ignore rule.' }
    git -C $repo -c user.name='MyCodexAgent isolated test' -c user.email='mycodexagent-test@example.invalid' -c commit.gpgsign=false commit --quiet -m 'Prepare isolated Hook state exclusion'
    if ($LASTEXITCODE -ne 0) { throw 'Could not commit the fixture-only state ignore rule.' }
}
$ignoreSource = git -C $repo check-ignore --no-index -v -- .codex/state/hook-ignore-probe.json
if ($LASTEXITCODE -ne 0 -or $ignoreSource -notmatch '^\.gitignore:') { throw 'The isolated candidate repository .gitignore does not ignore Hook state files.' }
$fixtureHead = (git -C $repo rev-parse HEAD).Trim()
$fixtureBranch = (git -C $repo branch --show-current).Trim()
"candidate=$candidate fixtureHead=$fixtureHead fixtureBranch=$fixtureBranch"
New-Item -ItemType Directory -Path "$repo/.codex/agents", "$repo/.agents/skills" -Force | Out-Null
Copy-Item -LiteralPath "$repo/hooks/hooks.json" -Destination "$repo/.codex/hooks.json"
Copy-Item -LiteralPath "$repo/config.toml" -Destination "$repo/.codex/config.toml"
Copy-Item -Path "$repo/agents/*.toml" -Destination "$repo/.codex/agents"
Copy-Item -Path "$repo/skills/*" -Destination "$repo/.agents/skills" -Recurse
$env:CODEX_HOME = $codexHome
codex --no-daemon --cd $repo
```

Record the overlay file hashes and Git status with the candidate SHA. If preparation or ACL checks fail, stop and record the reason. Sign in to the isolated home through the normal Codex flow. Review /hooks and trust only the displayed commands from the fixture. Never copy credentials or bypass trust.

1. Start a session and verify SessionStart startup creates a minimal ignored state with no inferred approval. Exit and use `codex --no-daemon --cd $repo resume --last` to verify SessionStart resume. Run `/compact` and observe PreCompact and PostCompact, then exit to observe SessionEnd. Record unsupported events as unverified. The current event reference is https://learn.chatgpt.com/docs/hooks.
2. Run the malformed input probe above. Use separate disposable fixtures for missing or damaged state and recovery. Verify denial or a restoration request, and no inferred approval. Check timeout and unsupported environments in a child process. Record process probes separately from Codex events. Measure a valid SessionEnd handler from process launch through exit; it must finish within the configured 3-second limit. Record the elapsed time, exit code, and response, and do not infer the Codex dispatcher timeout from a handler-only measurement.
3. Invoke each of the 13 named Agents and 13 Skills on harmless fixture tasks. Record the requested model and effort, the result and main agent control. Check reviewer write restrictions with a disposable file and compare Git status before and after. Record unavailable models and unrecognized definitions as unverified.
4. Run `codex mcp list` and request a documentation lookup through the OpenAI Docs server. Record the observed tool and endpoint, connection result and permission boundary. Exclude credentials.
5. Close other Desktop sessions and launch `codex app $repo` from this isolated environment. Verify the app uses the isolated home and fixture before trusting hooks. Repeat configuration, Agent, Skill, MCP and lifecycle checks. Record an unverified result if isolation cannot be established.
6. In a second disposable project, follow the README manual installation and update steps with a harmless existing configuration and a multi-language fixture. Verify conflicts are reported and existing settings are preserved.

For each check record candidate SHA, OS build and architecture, Codex version and surface, test ID, expected and observed behavior, exit code where available, UTC time and pass/fail/notRun. Keep evidence outside the candidate checkout. Omit authentication data, conversation text, session identifiers and full state JSON.

Close CLI and Desktop sessions and the PowerShell window with the temporary CODEX_HOME. In a fresh window run the helper's emitted cleanupCommand, including `-CodexHomePath` when the short-home path was used. The default cleanup pairs the repository with its sibling `-CODEX_HOME`; the short-home cleanup pairs it with the explicitly supplied `MCA-HOME` or `MCA-HOME-<32 hex GUID>`. Its ownership, ACL, marker and reparse-point checks must succeed. Retain the paths for security review if cleanup refuses. Confirm both generated paths are absent after successful cleanup.

## Restore / cleanup

Exit Codex and close the PowerShell window using the temporary `CODEX_HOME`. Then run the emitted cleanup command, including `-CodexHomePath` for a short home. The default path uses the matching `-CODEX_HOME` sibling; a short home must be the paired `MCA-HOME` or `MCA-HOME-<32 hex GUID>` direct child. Before deletion the cleanup helper verifies both directory owners, protected ACLs, matching markers, and absence of reparse points. Confirm both emitted paths no longer exist. The script does not alter or remove the regular `%USERPROFILE%\.codex` directory, and it does not modify ACLs on pre-existing directories.
