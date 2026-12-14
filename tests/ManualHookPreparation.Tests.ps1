BeforeAll {
    $script:PreparationScript = (Resolve-Path (Join-Path $PSScriptRoot '..\docs\verification\Prepare-HookManualTest.ps1')).Path
}

Describe 'Isolated Hook manual-test preparation' {
    It 'protects the temporary Codex home, escapes emitted commands, and refuses reparse-point cleanup' {
        $testRoot = Join-Path ([IO.Path]::GetTempPath()) ("MyCodexAgent-HookTest-'" + [guid]::NewGuid().ToString('N'))
        $json = & (Get-Command pwsh).Source -NoProfile -NonInteractive -File $script:PreparationScript -TestRoot $testRoot
        $LASTEXITCODE | Should -Be 0
        $prepared = ($json -join "`n") | ConvertFrom-Json
        $prepared.repository | Should -Be $testRoot
        $prepared.codexHome | Should -Be ($testRoot + '-CODEX_HOME')

        $expectedRootLiteral = $testRoot.Replace("'", "''")
        $expectedHomeLiteral = $prepared.codexHome.Replace("'", "''")
        $prepared.codexCommand | Should -BeLike "*`$env:CODEX_HOME = '$expectedHomeLiteral'; codex --no-daemon --cd '$expectedRootLiteral'"
        $prepared.cleanupCommand | Should -BeLike "*-TestRoot '$expectedRootLiteral'"
        $parseTokens = $null
        $parseErrors = $null
        [void][Management.Automation.Language.Parser]::ParseInput($prepared.codexCommand, [ref]$parseTokens, [ref]$parseErrors)
        $parseErrors.Count | Should -Be 0
        [void][Management.Automation.Language.Parser]::ParseInput($prepared.cleanupCommand, [ref]$parseTokens, [ref]$parseErrors)
        $parseErrors.Count | Should -Be 0

        $homeAcl = Get-Acl -LiteralPath $prepared.codexHome
        $homeAcl.AreAccessRulesProtected | Should -BeTrue
        $repositoryAcl = Get-Acl -LiteralPath $prepared.repository
        $repositoryAcl.AreAccessRulesProtected | Should -BeTrue
        $allowedSids = @(
            [Security.Principal.WindowsIdentity]::GetCurrent().User.Value,
            'S-1-5-18',
            'S-1-5-32-544'
        )
        foreach ($acl in @($homeAcl, $repositoryAcl)) {
            foreach ($rule in $acl.Access) {
                $sid = $rule.IdentityReference.Translate([Security.Principal.SecurityIdentifier]).Value
                $sid | Should -BeIn $allowedSids
                $rule.AccessControlType | Should -Be ([Security.AccessControl.AccessControlType]::Allow)
            }
        }

        $outsideRoot = Join-Path $TestDrive 'outside-hook-test-target'
        $null = New-Item -ItemType Directory -Path $outsideRoot
        $sentinel = Join-Path $outsideRoot 'must-survive.txt'
        [IO.File]::WriteAllText($sentinel, 'preserve')
        $linkPath = Join-Path $prepared.repository 'nested-junction'
        $null = New-Item -ItemType Junction -Path $linkPath -Target $outsideRoot
        $rejectedCleanup = & (Get-Command pwsh).Source -NoProfile -NonInteractive -File $script:PreparationScript -Cleanup -TestRoot $testRoot 2>&1
        $LASTEXITCODE | Should -Not -Be 0
        ($rejectedCleanup -join "`n") | Should -Match 'symbolic link or junction'
        (Test-Path -LiteralPath $sentinel -PathType Leaf) | Should -BeTrue
        (Test-Path -LiteralPath $prepared.repository -PathType Container) | Should -BeTrue
        (Test-Path -LiteralPath $prepared.codexHome -PathType Container) | Should -BeTrue

        Remove-Item -LiteralPath $linkPath -Force
        & (Get-Command pwsh).Source -NoProfile -NonInteractive -File $script:PreparationScript -Cleanup -TestRoot $testRoot
        $LASTEXITCODE | Should -Be 0
        (Test-Path -LiteralPath $prepared.repository) | Should -BeFalse
        (Test-Path -LiteralPath $prepared.codexHome) | Should -BeFalse
        (Test-Path -LiteralPath $sentinel) | Should -BeTrue

        $junctionTarget = Join-Path $TestDrive 'hook-root-junction-target'
        $junctionPath = Join-Path ([IO.Path]::GetTempPath()) ('MyCodexAgent-HookTest-junction-' + [guid]::NewGuid().ToString('N'))
        $junctionHome = $junctionPath + '-CODEX_HOME'
        $null = New-Item -ItemType Directory -Path $junctionTarget
        [IO.File]::WriteAllText((Join-Path $junctionTarget '.mycodexagent-hook-test'), 'MyCodexAgent isolated Hook test repository')
        $null = New-Item -ItemType Directory -Path $junctionHome
        [IO.File]::WriteAllText((Join-Path $junctionHome '.mycodexagent-codex-home'), 'MyCodexAgent isolated Codex home')
        $junctionSentinel = Join-Path $junctionTarget 'must-survive.txt'
        [IO.File]::WriteAllText($junctionSentinel, 'preserve')
        $null = New-Item -ItemType Junction -Path $junctionPath -Target $junctionTarget
        $rootRejected = & (Get-Command pwsh).Source -NoProfile -NonInteractive -File $script:PreparationScript -Cleanup -TestRoot $junctionPath 2>&1
        $LASTEXITCODE | Should -Not -Be 0
        ($rootRejected -join "`n") | Should -Match 'plain directory'
        (Test-Path -LiteralPath $junctionSentinel -PathType Leaf) | Should -BeTrue

        Remove-Item -LiteralPath $junctionPath -Force
        Remove-Item -LiteralPath $junctionHome -Recurse -Force
        Remove-Item -LiteralPath $junctionTarget -Recurse -Force
    }
}
