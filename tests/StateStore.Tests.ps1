BeforeAll {
    $ModulePath = Join-Path $PSScriptRoot '..\scripts\StateStore.psm1'
    Import-Module $ModulePath -Force
}

Describe 'MyCodexAgent state store' {
    BeforeEach {
        $script:ProjectRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $ProjectRoot
        & git -C $ProjectRoot init --quiet
        Set-Content -LiteralPath (Join-Path $ProjectRoot '.gitignore') -Value '.codex/state/' -NoNewline
        & git -C $ProjectRoot -c user.name='Pester Fixture' -c user.email='fixture@example.invalid' commit --allow-empty --quiet -m 'fixture baseline'
        $script:StateRoot = Initialize-StateStore -RepositoryRoot $ProjectRoot -Confirm:$false
        $script:WorkId = 'thr_test-01'
    }

    It 'creates the ignored state directory and writes UTF-8 without a BOM' {
        $state = [ordered]@{ workId = $WorkId; branch = 'codex/test'; commit = 'abc123'; policyRevision = 'v1'; phase = 'test'; tasks = @(); nextAction = 'continue'; approvals = @() }
        Save-WorkState -StateRoot $StateRoot -WorkId $WorkId -State $state -Confirm:$false

        $file = Join-Path $StateRoot "$WorkId.json"
        (Test-Path -LiteralPath $file) | Should -BeTrue
        $bytes = [IO.File]::ReadAllBytes($file)
        $bytes[0] | Should -Not -Be 0xEF
        (Test-WorkState -StateRoot $StateRoot -WorkId $WorkId).IsValid | Should -BeTrue
    }

    It 'uses UTC timestamps and the supported schema version' {
        $state = [ordered]@{ workId = $WorkId; branch = 'codex/test'; commit = 'abc123'; policyRevision = 'v1'; phase = 'test'; tasks = @(); nextAction = 'continue'; approvals = @() }
        Save-WorkState -StateRoot $StateRoot -WorkId $WorkId -State $state -Confirm:$false
        $statePath = Join-Path $StateRoot "$WorkId.json"
        $loaded = (Test-WorkState -StateRoot $StateRoot -WorkId $WorkId).State
        $loaded.schemaVersion | Should -Be 1
        $serializedState = Get-Content -LiteralPath $statePath -Raw
        $serializedState | Should -Match '"updatedAt"\s*:\s*"\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z"'
        if ($loaded.updatedAt -is [DateTime]) { $loaded.updatedAt.Kind | Should -Be ([DateTimeKind]::Utc) }
    }

    It 'rejects a mismatched work ID and unsafe work ID syntax' {
        $state = [ordered]@{ workId = 'other'; branch = 'codex/test'; commit = 'abc123'; policyRevision = 'v1'; phase = 'test'; tasks = @(); nextAction = 'continue'; approvals = @() }
        { Save-WorkState -StateRoot $StateRoot -WorkId $WorkId -State $state -Confirm:$false } | Should -Throw
        { Test-WorkState -StateRoot $StateRoot -WorkId '../outside' } | Should -Throw
    }

    It 'rejects missing required state values before replacing a valid state' {
        $state = [ordered]@{ workId = $WorkId; branch = ''; commit = 'abc123'; policyRevision = 'v1'; phase = 'test'; tasks = @(); nextAction = 'continue'; approvals = @() }
        { Save-WorkState -StateRoot $StateRoot -WorkId $WorkId -State $state -Confirm:$false } | Should -Throw
        (Test-Path -LiteralPath (Join-Path $StateRoot "$WorkId.json")) | Should -BeFalse
    }

    It 'requires Git ignore rules before creating a state directory' {
        $otherProject = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $otherProject
        & git -C $otherProject init --quiet
        { Initialize-StateStore -RepositoryRoot $otherProject -Confirm:$false } | Should -Throw
        (Test-Path -LiteralPath (Join-Path $otherProject '.codex')) | Should -BeFalse
    }

    It 'preserves one healthy generation and reports recovery without restoring implicitly' {
        $first = [ordered]@{ workId = $WorkId; branch = 'codex/test'; commit = 'one'; policyRevision = 'v1'; phase = 'one'; tasks = @(); nextAction = 'continue'; approvals = @() }
        Save-WorkState -StateRoot $StateRoot -WorkId $WorkId -State $first -Confirm:$false
        $second = [ordered]@{ workId = $WorkId; branch = 'codex/test'; commit = 'two'; policyRevision = 'v1'; phase = 'two'; tasks = @(); nextAction = 'continue'; approvals = @() }
        Save-WorkState -StateRoot $StateRoot -WorkId $WorkId -State $second -Confirm:$false
        [IO.File]::WriteAllText((Join-Path $StateRoot "$WorkId.json"), '{broken', [Text.UTF8Encoding]::new($false))

        $status = Test-WorkState -StateRoot $StateRoot -WorkId $WorkId
        $status.IsValid | Should -BeTrue
        $status.Source | Should -Be 'previous'
        $status.State.commit | Should -Be 'one'
        (Get-Content -Raw (Join-Path $StateRoot "$WorkId.json")) | Should -Be '{broken'
    }

    It 'reports the previous generation when the current file is missing' {
        $first = [ordered]@{ workId = $WorkId; branch = 'codex/test'; commit = 'one'; policyRevision = 'v1'; phase = 'one'; tasks = @(); nextAction = 'continue'; approvals = @() }
        $second = [ordered]@{ workId = $WorkId; branch = 'codex/test'; commit = 'two'; policyRevision = 'v1'; phase = 'two'; tasks = @(); nextAction = 'continue'; approvals = @() }
        Save-WorkState -StateRoot $StateRoot -WorkId $WorkId -State $first -Confirm:$false
        Save-WorkState -StateRoot $StateRoot -WorkId $WorkId -State $second -Confirm:$false
        Remove-Item -LiteralPath (Join-Path $StateRoot "$WorkId.json")

        $status = Test-WorkState -StateRoot $StateRoot -WorkId $WorkId
        $status.IsValid | Should -BeTrue
        $status.Source | Should -Be 'previous'
        $status.State.commit | Should -Be 'one'
    }

    It 'rejects unknown schema and never infers missing approval records' {
        $file = Join-Path $StateRoot "$WorkId.json"
        $invalid = [ordered]@{ schemaVersion = 99; workId = $WorkId; updatedAt = [DateTimeOffset]::UtcNow.ToString('o'); branch = 'codex/test'; commit = 'abc123'; policyRevision = 'v1'; phase = 'test'; tasks = @(); nextAction = 'continue'; approvals = @() }
        [IO.File]::WriteAllText($file, (ConvertTo-Json $invalid -Depth 8), [Text.UTF8Encoding]::new($false))
        $status = Test-WorkState -StateRoot $StateRoot -WorkId $WorkId
        $status.IsValid | Should -BeFalse

        $invalid.schemaVersion = 1
        $invalid.Remove('approvals')
        [IO.File]::WriteAllText($file, (ConvertTo-Json $invalid -Depth 8), [Text.UTF8Encoding]::new($false))
        (Test-WorkState -StateRoot $StateRoot -WorkId $WorkId).IsValid | Should -BeFalse
    }

    It 'reports both generations invalid without deleting either file' {
        $state = [ordered]@{ workId = $WorkId; branch = 'codex/test'; commit = 'one'; policyRevision = 'v1'; phase = 'one'; tasks = @(); nextAction = 'continue'; approvals = @() }
        Save-WorkState -StateRoot $StateRoot -WorkId $WorkId -State $state -Confirm:$false
        $state.commit = 'two'
        Save-WorkState -StateRoot $StateRoot -WorkId $WorkId -State $state -Confirm:$false
        [IO.File]::WriteAllText((Join-Path $StateRoot "$WorkId.json"), '{bad-current', [Text.UTF8Encoding]::new($false))
        [IO.File]::WriteAllText((Join-Path $StateRoot "$WorkId.previous.json"), '{bad-previous', [Text.UTF8Encoding]::new($false))

        $status = Test-WorkState -StateRoot $StateRoot -WorkId $WorkId
        $status.IsValid | Should -BeFalse
        $status.Error | Should -Match 'previous state are invalid'
        (Test-Path -LiteralPath (Join-Path $StateRoot "$WorkId.json")) | Should -BeTrue
        (Test-Path -LiteralPath (Join-Path $StateRoot "$WorkId.previous.json")) | Should -BeTrue
    }

    It 'requires a nonempty Git verification before restoring a previous generation' {
        $first = [ordered]@{ workId = $WorkId; branch = 'codex/test'; commit = 'one'; policyRevision = 'v1'; phase = 'one'; tasks = @(); nextAction = 'continue'; approvals = @() }
        Save-WorkState -StateRoot $StateRoot -WorkId $WorkId -State $first -Confirm:$false
        $second = [ordered]@{ workId = $WorkId; branch = 'codex/test'; commit = 'two'; policyRevision = 'v1'; phase = 'two'; tasks = @(); nextAction = 'continue'; approvals = @() }
        Save-WorkState -StateRoot $StateRoot -WorkId $WorkId -State $second -Confirm:$false
        [IO.File]::WriteAllText((Join-Path $StateRoot "$WorkId.json"), 'broken', [Text.UTF8Encoding]::new($false))

        { Restore-WorkState -StateRoot $StateRoot -WorkId $WorkId -VerifiedBranch '' -VerifiedCommit '' -Confirm:$false } | Should -Throw
        $branch = (& git -C $ProjectRoot branch --show-current).Trim()
        $commit = (& git -C $ProjectRoot rev-parse HEAD).Trim()
        { Restore-WorkState -StateRoot $StateRoot -WorkId $WorkId -VerifiedBranch $branch -VerifiedCommit $commit -WhatIf } | Should -Not -Throw
        { Restore-WorkState -StateRoot $StateRoot -WorkId $WorkId -VerifiedBranch $branch -VerifiedCommit 'wrong' -WhatIf } | Should -Throw
        (Get-Content -Raw (Join-Path $StateRoot "$WorkId.json")) | Should -Be 'broken'
    }

    It 'refuses state roots outside .codex/state' {
        $otherRoot = Join-Path $ProjectRoot 'state'
        $null = New-Item -ItemType Directory -Path $otherRoot
        { Test-WorkState -StateRoot $otherRoot -WorkId $WorkId } | Should -Throw
    }

    It 'keeps records for different work IDs separate' {
        $first = [ordered]@{ workId = 'thr_first'; branch = 'codex/test'; commit = 'one'; policyRevision = 'v1'; phase = 'one'; tasks = @(); nextAction = 'continue'; approvals = @() }
        $second = [ordered]@{ workId = 'thr_second'; branch = 'codex/test'; commit = 'two'; policyRevision = 'v1'; phase = 'two'; tasks = @(); nextAction = 'continue'; approvals = @() }
        Save-WorkState -StateRoot $StateRoot -WorkId 'thr_first' -State $first -Confirm:$false
        Save-WorkState -StateRoot $StateRoot -WorkId 'thr_second' -State $second -Confirm:$false

        (Test-WorkState -StateRoot $StateRoot -WorkId 'thr_first').State.commit | Should -Be 'one'
        (Test-WorkState -StateRoot $StateRoot -WorkId 'thr_second').State.commit | Should -Be 'two'
    }

    It 'returns a missing-state diagnostic without writing a file' {
        $status = Test-WorkState -StateRoot $StateRoot -WorkId 'thr_missing'
        $status.IsValid | Should -BeFalse
        $status.Error | Should -Match 'missing'
        (Test-Path -LiteralPath (Join-Path $StateRoot 'thr_missing.json')) | Should -BeFalse
    }

    It 'rejects a missing state root and symbolic-link state roots' {
        $missingRoot = Join-Path $ProjectRoot 'missing-state'
        { Test-WorkState -StateRoot $missingRoot -WorkId $WorkId } | Should -Throw

        $target = Join-Path $TestDrive 'state-link-target'
        $linkParent = Join-Path $TestDrive '.codex'
        $linkPath = Join-Path $linkParent 'state'
        $null = New-Item -ItemType Directory -Path $target -Force
        $null = New-Item -ItemType Directory -Path $linkParent -Force
        $null = New-Item -ItemType Junction -Path $linkPath -Target $target
        { Test-WorkState -StateRoot $linkPath -WorkId $WorkId } | Should -Throw
    }

    It 'rejects state files reached through a symbolic-link .codex parent' {
        $linkedCodex = Join-Path $TestDrive 'linked-codex-target'
        $linkedState = Join-Path $linkedCodex 'state'
        $null = New-Item -ItemType Directory -Path $linkedState -Force
        Remove-Item -LiteralPath (Join-Path $ProjectRoot '.codex') -Recurse -Force
        $null = New-Item -ItemType Junction -Path (Join-Path $ProjectRoot '.codex') -Target $linkedCodex

        { Test-WorkState -StateRoot (Join-Path $ProjectRoot '.codex/state') -WorkId $WorkId } | Should -Throw
    }

    It 'rejects a state file that is itself a symbolic link' {
        $statePath = Join-Path $StateRoot "$WorkId.json"
        $targetPath = Join-Path $TestDrive 'linked-state-target.json'
        [IO.File]::WriteAllText($targetPath, '{}', [Text.UTF8Encoding]::new($false))
        [IO.File]::CreateSymbolicLink($statePath, $targetPath) | Should -Not -BeNullOrEmpty

        $status = Test-WorkState -StateRoot $StateRoot -WorkId $WorkId

        $status.IsValid | Should -BeFalse
        $status.Error | Should -Match 'symbolic link or junction'
    }

    It 'rejects non-object JSON and missing required fields' {
        $statePath = Join-Path $StateRoot "$WorkId.json"
        [IO.File]::WriteAllText($statePath, '[]', [Text.UTF8Encoding]::new($false))
        (Test-WorkState -StateRoot $StateRoot -WorkId $WorkId).IsValid | Should -BeFalse
        Remove-Item -LiteralPath $statePath

        $validState = [ordered]@{ workId = $WorkId; branch = 'codex/test'; commit = 'abc'; policyRevision = 'v1'; phase = 'test'; tasks = @(); nextAction = 'continue'; approvals = @() }
        Save-WorkState -StateRoot $StateRoot -WorkId $WorkId -State $validState -Confirm:$false
        $validState = (Test-WorkState -StateRoot $StateRoot -WorkId $WorkId).State
        foreach ($field in @('branch', 'commit', 'policyRevision', 'phase', 'tasks', 'nextAction', 'approvals')) {
            $invalidState = [ordered]@{}
            foreach ($key in $validState.Keys) { $invalidState[$key] = $validState[$key] }
            $invalidState.Remove($field)
            [IO.File]::WriteAllText($statePath, (ConvertTo-Json -InputObject $invalidState -Depth 8), [Text.UTF8Encoding]::new($false))
            (Test-WorkState -StateRoot $StateRoot -WorkId $WorkId).IsValid | Should -BeFalse
        }
    }

    It 'rejects malformed timestamps, missing text, and non-array state collections' {
        $statePath = Join-Path $StateRoot "$WorkId.json"
        $baseState = [ordered]@{ workId = $WorkId; branch = 'codex/test'; commit = 'abc'; policyRevision = 'v1'; phase = 'test'; tasks = @(); nextAction = 'continue'; approvals = @() }
        Save-WorkState -StateRoot $StateRoot -WorkId $WorkId -State $baseState -Confirm:$false
        $validState = (Test-WorkState -StateRoot $StateRoot -WorkId $WorkId).State
        $invalidStates = @(
            @{ Field = 'updatedAt'; Value = 'not-a-timestamp' },
            @{ Field = 'updatedAt'; Value = '2026-99-99T99:99:99Z' },
            @{ Field = 'branch'; Value = '' },
            @{ Field = 'tasks'; Value = 'not an array' },
            @{ Field = 'approvals'; Value = 'not an array' }
        )
        foreach ($case in $invalidStates) {
            $invalidState = [ordered]@{}
            foreach ($key in $validState.Keys) { $invalidState[$key] = $validState[$key] }
            $invalidState[$case.Field] = $case.Value
            [IO.File]::WriteAllText($statePath, (ConvertTo-Json -InputObject $invalidState -Depth 8), [Text.UTF8Encoding]::new($false))
            (Test-WorkState -StateRoot $StateRoot -WorkId $WorkId).IsValid | Should -BeFalse
        }
    }

    It 'initializes only safe Git repositories and preserves tracked state files' {
        $missingRepository = Join-Path $TestDrive 'missing-repository'
        { Initialize-StateStore -RepositoryRoot $missingRepository -Confirm:$false } | Should -Throw

        $linkedRepositoryTarget = Join-Path $TestDrive 'linked-repository-target'
        $linkedRepositoryPath = Join-Path $TestDrive 'linked-repository-path'
        $null = New-Item -ItemType Directory -Path $linkedRepositoryTarget
        $null = New-Item -ItemType Junction -Path $linkedRepositoryPath -Target $linkedRepositoryTarget
        { Initialize-StateStore -RepositoryRoot $linkedRepositoryPath -Confirm:$false } | Should -Throw

        $notRepository = Join-Path $TestDrive 'not-a-repository'
        $null = New-Item -ItemType Directory -Path $notRepository
        { Initialize-StateStore -RepositoryRoot $notRepository -Confirm:$false } | Should -Throw

        $trackedRepository = Join-Path $TestDrive 'tracked-state-repository'
        $null = New-Item -ItemType Directory -Path $trackedRepository
        & git -C $trackedRepository init --quiet
        Set-Content -LiteralPath (Join-Path $trackedRepository '.gitignore') -Value '.codex/state/' -NoNewline
        & git -C $trackedRepository add .gitignore
        & git -C $trackedRepository -c user.name='Pester Fixture' -c user.email='fixture@example.invalid' commit --quiet -m 'fixture baseline'
        $trackedStateRoot = Join-Path $trackedRepository '.codex/state'
        $null = New-Item -ItemType Directory -Path $trackedStateRoot -Force
        Set-Content -LiteralPath (Join-Path $trackedStateRoot 'tracked.json') -Value '{}' -NoNewline
        & git -C $trackedRepository add -f '.codex/state/tracked.json'
        { Initialize-StateStore -RepositoryRoot $trackedRepository -Confirm:$false } | Should -Throw

        $linkedRepository = Join-Path $TestDrive 'linked-codex-repository'
        $null = New-Item -ItemType Directory -Path $linkedRepository
        & git -C $linkedRepository init --quiet
        Set-Content -LiteralPath (Join-Path $linkedRepository '.gitignore') -Value '.codex/state/' -NoNewline
        $targetCodex = Join-Path $TestDrive 'linked-codex-root'
        $null = New-Item -ItemType Directory -Path (Join-Path $targetCodex 'state') -Force
        $null = New-Item -ItemType Junction -Path (Join-Path $linkedRepository '.codex') -Target $targetCodex
        { Initialize-StateStore -RepositoryRoot $linkedRepository -Confirm:$false } | Should -Throw

        $junctionRepository = Join-Path $TestDrive 'junction-state-repository'
        $null = New-Item -ItemType Directory -Path $junctionRepository
        & git -C $junctionRepository init --quiet
        Set-Content -LiteralPath (Join-Path $junctionRepository '.gitignore') -Value '.codex/state/' -NoNewline
        $junctionCodex = Join-Path $junctionRepository '.codex'
        $junctionTarget = Join-Path $TestDrive 'junction-state-target'
        $null = New-Item -ItemType Directory -Path $junctionCodex
        $null = New-Item -ItemType Directory -Path $junctionTarget
        $null = New-Item -ItemType Junction -Path (Join-Path $junctionCodex 'state') -Target $junctionTarget
        { Initialize-StateStore -RepositoryRoot $junctionRepository -Confirm:$false } | Should -Throw -ExpectedMessage '*symbolic link or junction*'
    }

    It 'creates optional task and approval arrays and honors WhatIf' {
        $state = [ordered]@{ workId = $WorkId; branch = 'codex/test'; commit = 'abc'; policyRevision = 'v1'; phase = 'test'; nextAction = 'continue' }
        Save-WorkState -StateRoot $StateRoot -WorkId $WorkId -State $state -Confirm:$false
        $state.tasks | Should -Be @()
        $state.approvals | Should -Be @()

        $whatIfState = [ordered]@{ workId = 'thr_whatif'; branch = 'codex/test'; commit = 'abc'; policyRevision = 'v1'; phase = 'test'; nextAction = 'continue'; tasks = @(); approvals = @() }
        Save-WorkState -StateRoot $StateRoot -WorkId 'thr_whatif' -State $whatIfState -WhatIf
        (Test-Path -LiteralPath (Join-Path $StateRoot 'thr_whatif.json')) | Should -BeFalse
    }

    It 'times out cleanly when another process holds the state lock' {
        InModuleScope StateStore -Parameters @{ StateRoot = $StateRoot; WorkId = $WorkId } {
            $LockPath = Join-Path $StateRoot "$WorkId.lock"
            $Lock = [IO.File]::Open($LockPath, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
            try {
                { Enter-StateLock -Path $LockPath -TimeoutSeconds 1 } | Should -Throw -ExpectedMessage '*Timed out waiting*'
            }
            finally { $Lock.Dispose() }
        }
    }

    It 'restores a previous generation only after Git identity is verified' {
        $first = [ordered]@{ workId = $WorkId; branch = 'codex/test'; commit = 'one'; policyRevision = 'v1'; phase = 'first'; tasks = @(); nextAction = 'continue'; approvals = @(@{ id = 'approval-1'; decision = 'approved' }) }
        $second = [ordered]@{ workId = $WorkId; branch = 'codex/test'; commit = 'two'; policyRevision = 'v1'; phase = 'second'; tasks = @(); nextAction = 'continue'; approvals = @() }
        Save-WorkState -StateRoot $StateRoot -WorkId $WorkId -State $first -Confirm:$false
        Save-WorkState -StateRoot $StateRoot -WorkId $WorkId -State $second -Confirm:$false
        [IO.File]::WriteAllText((Join-Path $StateRoot "$WorkId.json"), 'broken', [Text.UTF8Encoding]::new($false))
        $branch = (& git -C $ProjectRoot branch --show-current).Trim()
        $commit = (& git -C $ProjectRoot rev-parse HEAD).Trim()

        Restore-WorkState -StateRoot $StateRoot -WorkId $WorkId -VerifiedBranch $branch -VerifiedCommit $commit -Confirm:$false

        $restored = (Test-WorkState -StateRoot $StateRoot -WorkId $WorkId).State
        $restored.phase | Should -Be 'first'
        $restored.branch | Should -Be $branch
        $restored.commit | Should -Be $commit
        $restored.approvals.Count | Should -Be 1
        $restored.approvals[0].id | Should -Be 'approval-1'
        $restored.approvals[0].decision | Should -Be 'approved'
    }

    It 'reports an invalid previous state when the current state is missing' {
        $previousPath = Join-Path $StateRoot "$WorkId.previous.json"
        [IO.File]::WriteAllText($previousPath, '{invalid', [Text.UTF8Encoding]::new($false))

        $status = Test-WorkState -StateRoot $StateRoot -WorkId $WorkId

        $status.IsValid | Should -BeFalse
        $status.Error | Should -Match 'Current state is missing and previous state is invalid'
    }

    It 'rejects a state file whose embedded work ID does not match the requested ID' {
        $statePath = Join-Path $StateRoot "$WorkId.json"
        $state = [ordered]@{ workId = 'different'; schemaVersion = 1; updatedAt = [DateTimeOffset]::UtcNow.ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'"); branch = 'codex/test'; commit = 'abc'; policyRevision = 'v1'; phase = 'test'; tasks = @(); nextAction = 'continue'; approvals = @() }
        [IO.File]::WriteAllText($statePath, (ConvertTo-Json -InputObject $state -Depth 8), [Text.UTF8Encoding]::new($false))

        (Test-WorkState -StateRoot $StateRoot -WorkId $WorkId).IsValid | Should -BeFalse
    }

    It 'rejects state restoration when the previous generation is unavailable' {
        $branch = (& git -C $ProjectRoot branch --show-current).Trim()
        $commit = (& git -C $ProjectRoot rev-parse HEAD).Trim()

        { Restore-WorkState -StateRoot $StateRoot -WorkId $WorkId -VerifiedBranch $branch -VerifiedCommit $commit -Confirm:$false } | Should -Throw -ExpectedMessage '*valid previous generation*'
        { Restore-WorkState -StateRoot $StateRoot -WorkId $WorkId -VerifiedBranch ' ' -VerifiedCommit $commit -Confirm:$false } | Should -Throw -ExpectedMessage '*Verified Git branch and commit are required*'
    }

    It 'rejects restoration from a detached Git checkout' {
        $branch = (& git -C $ProjectRoot branch --show-current).Trim()
        $commit = (& git -C $ProjectRoot rev-parse HEAD).Trim()
        & git -C $ProjectRoot checkout --detach --quiet $commit
        try {
            { Restore-WorkState -StateRoot $StateRoot -WorkId $WorkId -VerifiedBranch $branch -VerifiedCommit $commit -Confirm:$false } | Should -Throw -ExpectedMessage '*attached branch and commit*'
        }
        finally { & git -C $ProjectRoot checkout --quiet $branch }
    }

    It 'removes a temporary restore file when replacing the current path fails' {
        $first = [ordered]@{ workId = $WorkId; branch = 'codex/test'; commit = 'one'; policyRevision = 'v1'; phase = 'first'; tasks = @(); nextAction = 'continue'; approvals = @() }
        $second = [ordered]@{ workId = $WorkId; branch = 'codex/test'; commit = 'two'; policyRevision = 'v1'; phase = 'second'; tasks = @(); nextAction = 'continue'; approvals = @() }
        Save-WorkState -StateRoot $StateRoot -WorkId $WorkId -State $first -Confirm:$false
        Save-WorkState -StateRoot $StateRoot -WorkId $WorkId -State $second -Confirm:$false
        $currentPath = Join-Path $StateRoot "$WorkId.json"
        [IO.File]::WriteAllText($currentPath, 'broken', [Text.UTF8Encoding]::new($false))
        [IO.File]::SetAttributes($currentPath, [IO.FileAttributes]::ReadOnly)
        $branch = (& git -C $ProjectRoot branch --show-current).Trim()
        $commit = (& git -C $ProjectRoot rev-parse HEAD).Trim()

        try {
            { Restore-WorkState -StateRoot $StateRoot -WorkId $WorkId -VerifiedBranch $branch -VerifiedCommit $commit -Confirm:$false } | Should -Throw
            @(Get-ChildItem -LiteralPath $StateRoot -Filter ".$WorkId.restore.*.tmp").Count | Should -Be 0
        }
        finally { [IO.File]::SetAttributes($currentPath, [IO.FileAttributes]::Normal) }
    }

    It 'rechecks Git identity after acquiring the restore lock' {
        $first = [ordered]@{ workId = $WorkId; branch = 'codex/test'; commit = 'one'; policyRevision = 'v1'; phase = 'first'; tasks = @(); nextAction = 'continue'; approvals = @() }
        $second = [ordered]@{ workId = $WorkId; branch = 'codex/test'; commit = 'two'; policyRevision = 'v1'; phase = 'second'; tasks = @(); nextAction = 'continue'; approvals = @() }
        Save-WorkState -StateRoot $StateRoot -WorkId $WorkId -State $first -Confirm:$false
        Save-WorkState -StateRoot $StateRoot -WorkId $WorkId -State $second -Confirm:$false
        [IO.File]::WriteAllText((Join-Path $StateRoot "$WorkId.json"), 'broken', [Text.UTF8Encoding]::new($false))
        $branch = (& git -C $ProjectRoot branch --show-current).Trim()
        $otherBranch = 'codex/changed-during-restore'
        & git -C $ProjectRoot branch $otherBranch
        $commit = (& git -C $ProjectRoot rev-parse HEAD).Trim()

        try {
            InModuleScope StateStore -Parameters @{ StateRoot = $StateRoot; WorkId = $WorkId; RepositoryRoot = $ProjectRoot; OtherBranch = $otherBranch; VerifiedBranch = $branch; VerifiedCommit = $commit } {
                Mock Enter-StateLock {
                    & git -C $RepositoryRoot checkout --quiet $OtherBranch
                    return [IO.File]::Open($Path, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
                }

                { Restore-WorkState -StateRoot $StateRoot -WorkId $WorkId -VerifiedBranch $VerifiedBranch -VerifiedCommit $VerifiedCommit -Confirm:$false } | Should -Throw -ExpectedMessage '*Git changed while acquiring the state lock*'
            }
        }
        finally { & git -C $ProjectRoot checkout --quiet $branch }
    }

    It 'backs up and replaces a generation when atomic replace is unavailable' {
        InModuleScope StateStore -Parameters @{ FixtureRoot = $TestDrive } {
            $CurrentPath = Join-Path $FixtureRoot 'current.json'
            $PreviousPath = Join-Path $FixtureRoot 'previous.json'
            $TemporaryPath = Join-Path $FixtureRoot 'temporary.json'
            [IO.File]::WriteAllText($CurrentPath, 'old-generation')
            [IO.File]::WriteAllText($TemporaryPath, 'new-generation')

            Set-WorkStateGeneration -CurrentPath $CurrentPath -PreviousPath $PreviousPath -TemporaryPath $TemporaryPath -ReplaceSupported $false -Confirm:$false

            [IO.File]::ReadAllText($PreviousPath) | Should -Be 'old-generation'
            [IO.File]::ReadAllText($CurrentPath) | Should -Be 'new-generation'
            (Test-Path -LiteralPath $TemporaryPath) | Should -BeFalse

            $WhatIfCurrentPath = Join-Path $FixtureRoot 'whatif-current.json'
            $WhatIfPreviousPath = Join-Path $FixtureRoot 'whatif-previous.json'
            $WhatIfTemporaryPath = Join-Path $FixtureRoot 'whatif-temporary.json'
            [IO.File]::WriteAllText($WhatIfCurrentPath, 'old-generation')
            [IO.File]::WriteAllText($WhatIfTemporaryPath, 'new-generation')
            Set-WorkStateGeneration -CurrentPath $WhatIfCurrentPath -PreviousPath $WhatIfPreviousPath -TemporaryPath $WhatIfTemporaryPath -ReplaceSupported $false -WhatIf
            [IO.File]::ReadAllText($WhatIfCurrentPath) | Should -Be 'old-generation'
            (Test-Path -LiteralPath $WhatIfPreviousPath) | Should -BeFalse
        }
    }
}
