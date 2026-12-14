BeforeAll {
    $script:ModulePath = Join-Path $PSScriptRoot '..\scripts\StateStore.psm1'
    $script:HookModulePath = Join-Path $PSScriptRoot '..\scripts\StateHook.psm1'
    $script:HookPath = (Resolve-Path (Join-Path $PSScriptRoot '..\scripts\Invoke-StateHook.ps1')).Path
    Import-Module $script:ModulePath -Force
    Import-Module $script:HookModulePath -Force

    function Invoke-TestHook {
        param([Parameter(Mandatory)][string]$RepositoryRoot, [Parameter(Mandatory)][string]$SessionId, [string]$Source = 'resume', [AllowNull()][string]$RawInput)
        $start = [Diagnostics.ProcessStartInfo]::new((Get-Command pwsh).Source)
        foreach ($argument in @('-NoProfile', '-NonInteractive', '-File', $script:HookPath)) { $start.ArgumentList.Add($argument) }
        $start.WorkingDirectory = $RepositoryRoot
        $start.RedirectStandardInput = $true
        $start.RedirectStandardOutput = $true
        $start.RedirectStandardError = $true
        $start.UseShellExecute = $false
        $process = [Diagnostics.Process]::Start($start)
        try {
            if ([string]::IsNullOrEmpty($RawInput)) {
                $payload = [ordered]@{ session_id = $SessionId; cwd = $RepositoryRoot; hook_event_name = 'SessionStart'; source = $Source }
                $RawInput = ConvertTo-Json -InputObject $payload -Compress
            }
            $process.StandardInput.Write($RawInput)
            $process.StandardInput.Close()
            $stdoutTask = $process.StandardOutput.ReadToEndAsync()
            $stderrTask = $process.StandardError.ReadToEndAsync()
            $timedOut = -not $process.WaitForExit(10000)
            if ($timedOut) { $process.Kill($true); $process.WaitForExit() }
            return [pscustomobject]@{ ExitCode = $process.ExitCode; Stdout = $stdoutTask.GetAwaiter().GetResult(); Stderr = $stderrTask.GetAwaiter().GetResult(); TimedOut = $timedOut }
        }
        finally { $process.Dispose() }
    }
}

Describe 'MyCodexAgent lifecycle hook' {
    BeforeEach {
        $script:ProjectRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $ProjectRoot
        & git -C $ProjectRoot init --quiet
        Set-Content -LiteralPath (Join-Path $ProjectRoot '.gitignore') -Value '.codex/state/' -NoNewline
        $script:StateRoot = Initialize-StateStore -RepositoryRoot $ProjectRoot -Confirm:$false
    }

    It 'passes only when a session state has a valid schema' {
        $state = [ordered]@{ workId = 'session_01'; branch = 'codex/test'; commit = 'abc'; policyRevision = 'v1'; phase = 'test'; tasks = @(); nextAction = 'continue'; approvals = @() }
        Save-WorkState -StateRoot $StateRoot -WorkId 'session_01' -State $state -Confirm:$false
        $result = Invoke-TestHook -RepositoryRoot $ProjectRoot -SessionId 'session_01'
        $result.ExitCode | Should -Be 0
        ($result.Stdout | ConvertFrom-Json).continue | Should -BeTrue
    }

    It 'creates a minimal unapproved state only for a new startup session' {
        Remove-Item -LiteralPath $StateRoot -Recurse -Force
        $result = Invoke-TestHook -RepositoryRoot $ProjectRoot -SessionId 'session_new' -Source 'startup'

        $result.ExitCode | Should -Be 0
        $response = $result.Stdout | ConvertFrom-Json
        $response.continue | Should -BeTrue
        $status = Test-WorkState -StateRoot (Join-Path $ProjectRoot '.codex/state') -WorkId 'session_new'
        $status.IsValid | Should -BeTrue
        $status.State.phase | Should -Be 'initialized'
        $status.State.approvals.Count | Should -Be 0

        $currentPath = Join-Path $StateRoot 'session_new.json'
        $previousPath = Join-Path $StateRoot 'session_new.previous.json'
        [IO.File]::Copy($currentPath, $previousPath)
        Remove-Item -LiteralPath $currentPath
        $resumeRequired = Invoke-TestHook -RepositoryRoot $ProjectRoot -SessionId 'session_new' -Source 'startup'
        ($resumeRequired.Stdout | ConvertFrom-Json).continue | Should -BeFalse
        (Test-Path -LiteralPath $currentPath) | Should -BeFalse
        (Test-Path -LiteralPath $previousPath) | Should -BeTrue
    }

    It 'requests restoration when current state is damaged and a previous state exists' {
        $first = [ordered]@{ workId = 'session_01'; branch = 'codex/test'; commit = 'one'; policyRevision = 'v1'; phase = 'one'; tasks = @(); nextAction = 'continue'; approvals = @() }
        $second = [ordered]@{ workId = 'session_01'; branch = 'codex/test'; commit = 'two'; policyRevision = 'v1'; phase = 'two'; tasks = @(); nextAction = 'continue'; approvals = @() }
        Save-WorkState -StateRoot $StateRoot -WorkId 'session_01' -State $first -Confirm:$false
        Save-WorkState -StateRoot $StateRoot -WorkId 'session_01' -State $second -Confirm:$false
        [IO.File]::WriteAllText((Join-Path $StateRoot 'session_01.json'), '{damaged', [Text.UTF8Encoding]::new($false))
        $result = Invoke-TestHook -RepositoryRoot $ProjectRoot -SessionId 'session_01'
        ($result.Stdout | ConvertFrom-Json).continue | Should -BeFalse
    }

    It 'fails closed when state is missing, unignored, or tracked by Git' {
        $missing = Invoke-TestHook -RepositoryRoot $ProjectRoot -SessionId 'session_missing'
        ($missing.Stdout | ConvertFrom-Json).continue | Should -BeFalse
        (Test-Path -LiteralPath (Join-Path $StateRoot 'session_missing.json')) | Should -BeFalse

        foreach ($invalidInput in @('{', '[]', '{"session_id":"../escape","cwd":"ignored","hook_event_name":"SessionStart"}', '{"session_id":"session_01","cwd":"ignored"}')) {
            $invalidResult = Invoke-TestHook -RepositoryRoot $ProjectRoot -SessionId 'unused' -RawInput $invalidInput
            $invalidResult.TimedOut | Should -BeFalse
            $invalidResult.ExitCode | Should -Be 0
            $invalidResult.Stderr | Should -BeNullOrEmpty
            ($invalidResult.Stdout | ConvertFrom-Json).continue | Should -BeFalse
        }

        $state = [ordered]@{ workId = 'session_03'; branch = 'codex/test'; commit = 'abc'; policyRevision = 'v1'; phase = 'test'; tasks = @(); nextAction = 'continue'; approvals = @() }
        Save-WorkState -StateRoot $StateRoot -WorkId 'session_03' -State $state -Confirm:$false
        Set-Content -LiteralPath (Join-Path $ProjectRoot '.gitignore') -Value 'other/' -NoNewline
        $unignored = Invoke-TestHook -RepositoryRoot $ProjectRoot -SessionId 'session_03'
        ($unignored.Stdout | ConvertFrom-Json).continue | Should -BeFalse

        $state = [ordered]@{ workId = 'session_02'; branch = 'codex/test'; commit = 'abc'; policyRevision = 'v1'; phase = 'test'; tasks = @(); nextAction = 'continue'; approvals = @() }
        Save-WorkState -StateRoot $StateRoot -WorkId 'session_02' -State $state -Confirm:$false
        & git -C $ProjectRoot add -f -- '.codex/state/session_02.json'
        $tracked = Invoke-TestHook -RepositoryRoot $ProjectRoot -SessionId 'session_02'
        ($tracked.Stdout | ConvertFrom-Json).continue | Should -BeFalse
    }

    It 'returns a structured denial for malformed event data in the in-process handler' {
        $response = Invoke-StateHookValidation -HookEvent ([ordered]@{ session_id = '../escape'; cwd = $ProjectRoot; hook_event_name = 'SessionStart' })

        $response.continue | Should -BeFalse
        $response.stopReason | Should -Match 'unsupported format'
        $response.systemMessage | Should -Be $response.stopReason
    }

    It 'validates a healthy state in-process before the protocol adapter is invoked' {
        $state = [ordered]@{ workId = 'session_direct'; branch = 'codex/test'; commit = 'abc'; policyRevision = 'v1'; phase = 'test'; tasks = @(); nextAction = 'continue'; approvals = @() }
        Save-WorkState -StateRoot $StateRoot -WorkId 'session_direct' -State $state -Confirm:$false
        foreach ($eventName in @('SessionStart', 'PreCompact', 'SessionEnd')) {
            $hookEvent = [ordered]@{ session_id = 'session_direct'; cwd = $ProjectRoot; hook_event_name = $eventName }
            if ($eventName -eq 'SessionStart') { $hookEvent.source = 'resume' }

            $response = Invoke-StateHookValidation -HookEvent $hookEvent
            if (-not $response.continue) { Write-Host ("Hook event {0} denied: {1}" -f $eventName, $response.stopReason) }

            $response.continue | Should -BeTrue -Because "the $eventName event uses the validated state"
            $response.stopReason | Should -Be 'Work state structure and schema are valid.'
        }
    }

    It 'uses injected protocol streams and returns a failure-safe JSON response' {
        $payload = '{'
        $outputLines = [Collections.Generic.List[string]]::new()
        $exitCode = Invoke-StateHookProtocol -ReadInput { $payload } -WriteOutput { param($line) $outputLines.Add($line) }

        $exitCode | Should -Be 0
        $outputLines.Count | Should -Be 1
        ($outputLines[0] | ConvertFrom-Json).continue | Should -BeFalse
    }
}
