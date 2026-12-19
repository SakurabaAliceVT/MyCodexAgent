BeforeAll {
    $script:ModulePath = Join-Path $PSScriptRoot '..\scripts\StateStore.psm1'
    $script:HookModulePath = Join-Path $PSScriptRoot '..\scripts\StateHook.psm1'
    $script:HookPath = (Resolve-Path (Join-Path $PSScriptRoot '..\scripts\Invoke-StateHook.ps1')).Path
    . $script:HookPath
    Import-Module $script:HookModulePath -Force
    Import-Module $script:ModulePath -Force

    function Invoke-TestHook {
        param([Parameter(Mandatory)][string]$RepositoryRoot, [Parameter(Mandatory)][string]$SessionId, [string]$Source = 'resume', [AllowNull()][string]$RawInput, [string]$HookEventName = 'SessionStart', [int]$TimeoutMilliseconds = 10000)
        $start = [Diagnostics.ProcessStartInfo]::new((Get-Command pwsh).Source)
        foreach ($argument in @('-NoProfile', '-NonInteractive', '-File', $script:HookPath)) { $start.ArgumentList.Add($argument) }
        $start.WorkingDirectory = $RepositoryRoot
        $start.RedirectStandardInput = $true
        $start.RedirectStandardOutput = $true
        $start.RedirectStandardError = $true
        $start.UseShellExecute = $false
        $timer = [Diagnostics.Stopwatch]::StartNew()
        $process = [Diagnostics.Process]::Start($start)
        try {
            if ([string]::IsNullOrEmpty($RawInput)) {
                $payload = [ordered]@{ session_id = $SessionId; cwd = $RepositoryRoot; hook_event_name = $HookEventName; source = $Source }
                $RawInput = ConvertTo-Json -InputObject $payload -Compress
            }
            $process.StandardInput.Write($RawInput)
            $process.StandardInput.Close()
            $stdoutTask = $process.StandardOutput.ReadToEndAsync()
            $stderrTask = $process.StandardError.ReadToEndAsync()
            $timedOut = -not $process.WaitForExit($TimeoutMilliseconds)
            if ($timedOut) { $process.Kill($true); $process.WaitForExit() }
            $timer.Stop()
            return [pscustomobject]@{ ExitCode = $process.ExitCode; Stdout = $stdoutTask.GetAwaiter().GetResult(); Stderr = $stderrTask.GetAwaiter().GetResult(); TimedOut = $timedOut; ElapsedMilliseconds = $timer.Elapsed.TotalMilliseconds }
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

    It 'completes a valid SessionEnd hook within its three-second configured ceiling' {
        $state = [ordered]@{ workId = 'session_end_fast'; branch = 'codex/test'; commit = 'abc'; policyRevision = 'v1'; phase = 'test'; tasks = @(); nextAction = 'continue'; approvals = @() }
        Save-WorkState -StateRoot $StateRoot -WorkId 'session_end_fast' -State $state -Confirm:$false

        $result = Invoke-TestHook -RepositoryRoot $ProjectRoot -SessionId 'session_end_fast' -HookEventName 'SessionEnd' -TimeoutMilliseconds 3000

        $result.TimedOut | Should -BeFalse
        $result.ElapsedMilliseconds | Should -BeLessThan 3000
        $result.ExitCode | Should -Be 0
        $result.Stderr | Should -BeNullOrEmpty
        ($result.Stdout | ConvertFrom-Json).continue | Should -BeTrue
    }

    It 'creates a minimal unapproved state only for a new startup session' {
        Remove-Item -LiteralPath $StateRoot -Recurse -Force
        & git -C $ProjectRoot -c user.name='MyCodexAgent Hook test' -c user.email='hook-test@example.invalid' -c commit.gpgsign=false commit --allow-empty --quiet -m 'Hook startup test baseline'
        $LASTEXITCODE | Should -Be 0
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

        $response.continue | Should -BeFalse -Because $response.stopReason
        $response.stopReason | Should -Match 'unsupported format'
        $response.systemMessage | Should -Be $response.stopReason
    }

    It 'accepts only the canonical state directory below the repository root' {
        InModuleScope StateHook {
            $repository = [IO.Path]::GetFullPath((Join-Path $TestDrive 'path-check'))
            (Test-StateHookStatePath -Repository $repository -StateRoot (Join-Path $repository '.codex/state')) | Should -BeTrue
            (Test-StateHookStatePath -Repository $repository -StateRoot (Join-Path $repository '..\outside\state')) | Should -BeFalse
            { Assert-StateHookStatePath -Repository $repository -StateRoot (Join-Path $repository '.codex/state') } | Should -Not -Throw
            { Assert-StateHookStatePath -Repository $repository -StateRoot (Join-Path $repository '..\outside\state') } | Should -Throw '*State path escaped the repository*'
        }
    }

    It 'validates a healthy state in-process before the protocol adapter is invoked' {
        $state = [ordered]@{ workId = 'session_direct'; branch = 'codex/test'; commit = 'abc'; policyRevision = 'v1'; phase = 'test'; tasks = @(); nextAction = 'continue'; approvals = @() }
        Save-WorkState -StateRoot $StateRoot -WorkId 'session_direct' -State $state -Confirm:$false
        foreach ($eventName in @('SessionStart', 'PreCompact', 'PostCompact', 'SessionEnd')) {
            $hookEvent = [ordered]@{ session_id = 'session_direct'; cwd = $ProjectRoot; hook_event_name = $eventName }
            if ($eventName -eq 'SessionStart') { $hookEvent.source = 'resume' }

            $response = Invoke-StateHookValidation -HookEvent $hookEvent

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

    It 'fails closed for every non-startup lifecycle event when the state directory is missing' {
        Remove-Item -LiteralPath $StateRoot -Recurse -Force
        foreach ($eventName in @('SessionStart', 'PreCompact', 'PostCompact', 'SessionEnd')) {
            $hookEvent = [ordered]@{ session_id = 'session_resume'; cwd = $ProjectRoot; hook_event_name = $eventName }
            if ($eventName -eq 'SessionStart') { $hookEvent.source = 'resume' }

            $response = Invoke-StateHookValidation -HookEvent $hookEvent

            $response.continue | Should -BeFalse -Because "$eventName must not initialize state implicitly"
            $response.stopReason | Should -Match 'State directory is missing'
        }
        (Test-Path -LiteralPath (Join-Path $ProjectRoot '.codex/state/session_resume.json')) | Should -BeFalse
    }

    It 'fails closed for an empty event, missing fields, invalid session identifiers, and a non-repository cwd' {
        $empty = Invoke-StateHookValidation -HookEvent ([ordered]@{})
        $empty.continue | Should -BeFalse
        $empty.stopReason | Should -Match 'missing session_id'

        foreach ($missingKey in @('session_id', 'cwd', 'hook_event_name')) {
            $hookEvent = [ordered]@{ session_id = 'valid_session'; cwd = $ProjectRoot; hook_event_name = 'PreCompact' }
            $hookEvent.Remove($missingKey)
            $response = Invoke-StateHookValidation -HookEvent $hookEvent
            $response.continue | Should -BeFalse
            $response.stopReason | Should -Match "missing $missingKey"
        }

        $invalidSession = Invoke-StateHookValidation -HookEvent ([ordered]@{ session_id = 'bad/id'; cwd = $ProjectRoot; hook_event_name = 'SessionStart' })
        $invalidSession.continue | Should -BeFalse
        $invalidSession.stopReason | Should -Match 'unsupported format'

        $outside = Invoke-StateHookValidation -HookEvent ([ordered]@{ session_id = 'valid_session'; cwd = $TestDrive; hook_event_name = 'PreCompact' })
        $outside.continue | Should -BeFalse
        $outside.stopReason | Should -Match 'Cannot resolve repository root'
    }

    It 'fails closed when state reading throws an access or I/O error' {
        Mock Test-WorkState -ModuleName StateHook { throw 'synthetic state read access failure' }
        $response = Invoke-StateHookValidation -HookEvent ([ordered]@{ session_id = 'session_io'; cwd = $ProjectRoot; hook_event_name = 'SessionEnd' })

        $response.continue | Should -BeFalse
        $response.stopReason | Should -Match 'synthetic state read access failure'
    }

    It 'initializes state in-process only for a committed startup event' {
        & git -C $ProjectRoot -c user.name='MyCodexAgent Hook test' -c user.email='hook-test@example.invalid' -c commit.gpgsign=false commit --allow-empty --quiet -m 'Hook startup test baseline'
        $LASTEXITCODE | Should -Be 0
        Remove-Item -LiteralPath $StateRoot -Recurse -Force
        $response = Invoke-StateHookValidation -HookEvent ([ordered]@{ session_id = 'session_inprocess_startup'; cwd = $ProjectRoot; hook_event_name = 'SessionStart'; source = 'startup' })

        $response.continue | Should -BeTrue
        (Test-WorkState -StateRoot (Join-Path $ProjectRoot '.codex/state') -WorkId 'session_inprocess_startup').IsValid | Should -BeTrue
    }

    It 'rejects tracked and unignored state in-process' {
        $state = [ordered]@{ workId = 'session_policy'; branch = 'codex/test'; commit = 'abc'; policyRevision = 'v1'; phase = 'test'; tasks = @(); nextAction = 'continue'; approvals = @() }
        Save-WorkState -StateRoot $StateRoot -WorkId 'session_policy' -State $state -Confirm:$false
        & git -C $ProjectRoot add -f -- '.codex/state/session_policy.json'
        $LASTEXITCODE | Should -Be 0
        $tracked = Invoke-StateHookValidation -HookEvent ([ordered]@{ session_id = 'session_policy'; cwd = $ProjectRoot; hook_event_name = 'SessionEnd' })
        $tracked.continue | Should -BeFalse
        $tracked.stopReason | Should -Match 'must not be tracked'

        & git -C $ProjectRoot rm --cached --quiet -- '.codex/state/session_policy.json'
        $LASTEXITCODE | Should -Be 0
        Set-Content -LiteralPath (Join-Path $ProjectRoot '.gitignore') -Value 'other/' -NoNewline
        $unignored = Invoke-StateHookValidation -HookEvent ([ordered]@{ session_id = 'session_policy'; cwd = $ProjectRoot; hook_event_name = 'SessionEnd' })
        $unignored.continue | Should -BeFalse
        $unignored.stopReason | Should -Match 'must be ignored by Git'
    }

    It 'requests explicit restoration for a damaged current generation with a valid previous generation in-process' {
        $first = [ordered]@{ workId = 'session_restore'; branch = 'codex/test'; commit = 'one'; policyRevision = 'v1'; phase = 'one'; tasks = @(); nextAction = 'continue'; approvals = @() }
        $second = [ordered]@{ workId = 'session_restore'; branch = 'codex/test'; commit = 'two'; policyRevision = 'v1'; phase = 'two'; tasks = @(); nextAction = 'continue'; approvals = @() }
        Save-WorkState -StateRoot $StateRoot -WorkId 'session_restore' -State $first -Confirm:$false
        Save-WorkState -StateRoot $StateRoot -WorkId 'session_restore' -State $second -Confirm:$false
        [IO.File]::WriteAllText((Join-Path $StateRoot 'session_restore.json'), '{broken', [Text.UTF8Encoding]::new($false))
        $response = Invoke-StateHookValidation -HookEvent ([ordered]@{ session_id = 'session_restore'; cwd = $ProjectRoot; hook_event_name = 'PostCompact' })

        $response.continue | Should -BeFalse
        $response.stopReason | Should -Match 'previous generation is readable'
    }

    It 'denies a damaged current generation when no valid previous generation can be read' {
        $state = [ordered]@{ workId = 'session_no_previous'; branch = 'codex/test'; commit = 'one'; policyRevision = 'v1'; phase = 'one'; tasks = @(); nextAction = 'continue'; approvals = @() }
        Save-WorkState -StateRoot $StateRoot -WorkId 'session_no_previous' -State $state -Confirm:$false
        Remove-Item -LiteralPath (Join-Path $StateRoot 'session_no_previous.previous.json') -ErrorAction SilentlyContinue
        [IO.File]::WriteAllText((Join-Path $StateRoot 'session_no_previous.json'), '{broken', [Text.UTF8Encoding]::new($false))
        $response = Invoke-StateHookValidation -HookEvent ([ordered]@{ session_id = 'session_no_previous'; cwd = $ProjectRoot; hook_event_name = 'SessionEnd' })

        $response.continue | Should -BeFalse
        $response.stopReason | Should -Match 'invalid and no previous generation exists'
    }

    It 'converts a non-object protocol payload and input-reader exceptions into denial responses' {
        foreach ($raw in @('null', '"event"', '42', '')) {
            $outputLines = [Collections.Generic.List[string]]::new()
            $exitCode = Invoke-StateHookProtocol -ReadInput { $raw } -WriteOutput { param($line) $outputLines.Add($line) }
            $exitCode | Should -Be 0
            $outputLines.Count | Should -Be 1
            ($outputLines[0] | ConvertFrom-Json).continue | Should -BeFalse
        }

        $outputLines = [Collections.Generic.List[string]]::new()
        $exitCode = Invoke-StateHookProtocol -ReadInput { throw 'synthetic stdin failure' } -WriteOutput { param($line) $outputLines.Add($line) }
        $exitCode | Should -Be 0
        $outputLines.Count | Should -Be 1
        $response = $outputLines[0] | ConvertFrom-Json
        $response.continue | Should -BeFalse
        $response.stopReason | Should -Match 'synthetic stdin failure'
    }

    It 'propagates output-writer failures because no protocol response can be delivered' {
        { Invoke-StateHookProtocol -ReadInput { '{' } -WriteOutput { throw 'synthetic stdout failure' } } | Should -Throw '*synthetic stdout failure*'
    }

    It 'writes a positive protocol response after validating a healthy lifecycle event' {
        $state = [ordered]@{ workId = 'session_protocol'; branch = 'codex/test'; commit = 'abc'; policyRevision = 'v1'; phase = 'test'; tasks = @(); nextAction = 'continue'; approvals = @() }
        Save-WorkState -StateRoot $StateRoot -WorkId 'session_protocol' -State $state -Confirm:$false
        $payload = ConvertTo-Json -InputObject ([ordered]@{ session_id = 'session_protocol'; cwd = $ProjectRoot; hook_event_name = 'PostCompact' }) -Compress
        $outputLines = [Collections.Generic.List[string]]::new()
        $exitCode = Invoke-StateHookProtocol -ReadInput { $payload } -WriteOutput { param($line) $outputLines.Add($line) }

        $exitCode | Should -Be 0
        $outputLines.Count | Should -Be 1
        ($outputLines[0] | ConvertFrom-Json).continue | Should -BeTrue
    }

    It 'console adapter emits one success response and returns zero in-process' {
        $state = [ordered]@{ workId = 'session_console'; branch = 'codex/test'; commit = 'abc'; policyRevision = 'v1'; phase = 'test'; tasks = @(); nextAction = 'continue'; approvals = @() }
        Save-WorkState -StateRoot $StateRoot -WorkId 'session_console' -State $state -Confirm:$false
        $payload = ConvertTo-Json -InputObject ([ordered]@{ session_id = 'session_console'; cwd = $ProjectRoot; hook_event_name = 'PreCompact' }) -Compress
        $lines = [Collections.Generic.List[string]]::new()

        $exitCode = Invoke-StateHookConsole -ReadInput { $payload } -WriteOutput { param($line) $lines.Add($line) }

        $exitCode | Should -Be 0
        $lines.Count | Should -Be 1
        ($lines[0] | ConvertFrom-Json).continue | Should -BeTrue
    }

    It 'console adapter emits a denial for malformed input and returns zero in-process' {
        $lines = [Collections.Generic.List[string]]::new()

        $exitCode = Invoke-StateHookConsole -ReadInput { '{' } -WriteOutput { param($line) $lines.Add($line) }

        $exitCode | Should -Be 0
        $lines.Count | Should -Be 1
        $response = $lines[0] | ConvertFrom-Json
        $response.continue | Should -BeFalse
        $response.stopReason | Should -Match 'JSON'
    }

    It 'console adapter preserves writer exceptions for the process boundary' {
        { Invoke-StateHookConsole -ReadInput { '{' } -WriteOutput { throw 'console writer failed' } } | Should -Throw '*console writer failed*'
    }

    It 'entry adapter invokes console protocol and returns its zero exit code' {
        $lines = [Collections.Generic.List[string]]::new()
        $code = Invoke-StateHookEntry -InvocationName 'process' -ReadInput { '{' } -WriteOutput { param($line) $lines.Add($line) }

        $code | Should -Be 0
        $lines.Count | Should -Be 1
        ($lines[0] | ConvertFrom-Json).continue | Should -BeFalse
    }

    It 'console defaults use the process standard input and output streams' {
        $state = [ordered]@{ workId = 'session_console_streams'; branch = 'codex/test'; commit = 'abc'; policyRevision = 'v1'; phase = 'test'; tasks = @(); nextAction = 'continue'; approvals = @() }
        Save-WorkState -StateRoot $StateRoot -WorkId 'session_console_streams' -State $state -Confirm:$false
        $payload = ConvertTo-Json -InputObject ([ordered]@{ session_id = 'session_console_streams'; cwd = $ProjectRoot; hook_event_name = 'PreCompact' }) -Compress
        $oldIn = [Console]::In
        $oldOut = [Console]::Out
        $writer = [IO.StringWriter]::new()
        try {
            [Console]::SetIn([IO.StringReader]::new($payload))
            [Console]::SetOut($writer)
            $exitCode = Invoke-StateHookEntry -InvocationName 'process'
        }
        finally {
            [Console]::SetIn($oldIn)
            [Console]::SetOut($oldOut)
            $writer.Dispose()
        }

        $exitCode | Should -Be 0
        ($writer.ToString() | ConvertFrom-Json).continue | Should -BeTrue
    }

    It 'does not fabricate an initial state when startup has no committed Git revision' {
        Remove-Item -LiteralPath $StateRoot -Recurse -Force
        $response = Invoke-StateHookValidation -HookEvent ([ordered]@{ session_id = 'session_uncommitted'; cwd = $ProjectRoot; hook_event_name = 'SessionStart'; source = 'startup' })

        $response.continue | Should -BeFalse
        $response.stopReason | Should -Match 'attached Git branch and commit'
        (Test-Path -LiteralPath (Join-Path $ProjectRoot '.codex/state/session_uncommitted.json')) | Should -BeFalse
    }
}
