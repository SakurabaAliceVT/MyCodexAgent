# Isolated Codex Hook manual test

This procedure tests the project-local Hook trust prompt without writing to the normal user Codex home or any existing project. It creates a fresh repository and a separate `CODEX_HOME` under the system temporary directory. Codex credentials, if needed, are entered through Codex in that temporary home and removed by cleanup; do not copy credentials from the regular Codex home.

## Prepare the disposable repository

From the repository root, run:

```powershell
pwsh -NoProfile -File docs/verification/Prepare-HookManualTest.ps1
```

The script creates a unique temporary Git repository containing only `.codex/hooks.json`, `.gitignore`, `scripts/Invoke-StateHook.ps1`, and `scripts/StateStore.psm1`, then makes an isolated local commit. It also creates an empty temporary Codex home. Copy the emitted `repository`, `codexHome`, and `commit` values into the test notes. Do not push this repository.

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

## Restore / cleanup

Exit Codex and close the PowerShell window using the temporary `CODEX_HOME`. Then run the emitted cleanup command. The cleanup helper refuses paths outside the system temporary directory and directories without its marker file. Confirm both emitted paths no longer exist. The script does not alter or remove the regular `%USERPROFILE%\.codex` directory.
