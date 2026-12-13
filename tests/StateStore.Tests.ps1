BeforeAll {
    $ModulePath = Join-Path $PSScriptRoot '..\scripts\StateStore.psm1'
    Import-Module $ModulePath -Force
}

Describe 'MyCodexAgent state store' {
    BeforeEach {
        $script:ProjectRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $ProjectRoot
        & git -C $ProjectRoot init --quiet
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
        $loaded = (Test-WorkState -StateRoot $StateRoot -WorkId $WorkId).State
        $loaded.schemaVersion | Should -Be 1
        $loaded.updatedAt | Should -Match 'Z$'
    }

    It 'rejects a mismatched work ID and unsafe work ID syntax' {
        $state = [ordered]@{ workId = 'other'; branch = 'codex/test'; commit = 'abc123'; policyRevision = 'v1'; phase = 'test'; tasks = @(); nextAction = 'continue'; approvals = @() }
        { Save-WorkState -StateRoot $StateRoot -WorkId $WorkId -State $state -Confirm:$false } | Should -Throw
        { Test-WorkState -StateRoot $StateRoot -WorkId '../outside' } | Should -Throw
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
}
