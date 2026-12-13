BeforeAll {
    $script:ModulePath = Join-Path $PSScriptRoot '..\scripts\StateStore.psm1'
    $script:HookPath = (Resolve-Path (Join-Path $PSScriptRoot '..\scripts\Invoke-StateHook.ps1')).Path
    Import-Module $script:ModulePath -Force

    function Invoke-TestHook {
        param([Parameter(Mandatory)][string]$RepositoryRoot, [Parameter(Mandatory)][string]$SessionId, [string]$Source = 'resume')
        $start = [Diagnostics.ProcessStartInfo]::new((Get-Command pwsh).Source)
        foreach ($argument in @('-NoProfile', '-NonInteractive', '-File', $script:HookPath)) { $start.ArgumentList.Add($argument) }
        $start.WorkingDirectory = $RepositoryRoot
        $start.RedirectStandardInput = $true
        $start.RedirectStandardOutput = $true
        $start.RedirectStandardError = $true
        $start.UseShellExecute = $false
        $process = [Diagnostics.Process]::Start($start)
        try {
            $payload = [ordered]@{ session_id = $SessionId; cwd = $RepositoryRoot; hook_event_name = 'SessionStart'; source = $Source }
            $process.StandardInput.Write((ConvertTo-Json -InputObject $payload -Compress))
            $process.StandardInput.Close()
            $stdout = $process.StandardOutput.ReadToEnd()
            $stderr = $process.StandardError.ReadToEnd()
            $process.WaitForExit()
            return [pscustomobject]@{ ExitCode = $process.ExitCode; Stdout = $stdout; Stderr = $stderr }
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
}
