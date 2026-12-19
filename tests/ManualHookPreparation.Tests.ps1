BeforeAll {
    $script:PreparationScript = (Resolve-Path (Join-Path $PSScriptRoot '..\docs\verification\Prepare-HookManualTest.ps1')).Path
    Import-Module (Join-Path $PSScriptRoot '../scripts/ManualHookAcl.psm1') -Force
}

Describe 'Isolated Hook manual-test preparation' {
    It 'accepts an explicitly selected safe base and binds cleanup to that base' {
        $safeBase = Join-Path $env:USERPROFILE ('safe-hook-base-' + [guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $safeBase
        $baseAcl = Get-Acl -LiteralPath $safeBase
        $baseAcl.SetAccessRuleProtection($true, $false)
        foreach ($rule in @($baseAcl.Access)) { $baseAcl.RemoveAccessRuleAll($rule) }
        $trustedPrincipals = @(
            [Security.Principal.WindowsIdentity]::GetCurrent().User,
            [Security.Principal.SecurityIdentifier]::new('S-1-5-18'),
            [Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')
        )
        foreach ($principal in $trustedPrincipals) {
            $rule = [Security.AccessControl.FileSystemAccessRule]::new(
                $principal,
                [Security.AccessControl.FileSystemRights]::FullControl,
                [Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit',
                [Security.AccessControl.PropagationFlags]::None,
                [Security.AccessControl.AccessControlType]::Allow
            )
            $baseAcl.SetAccessRule($rule)
        }
        Set-Acl -LiteralPath $safeBase -AclObject $baseAcl

        $id = [guid]::NewGuid().ToString('N')
        $testRoot = Join-Path $safeBase ('MyCodexAgent-HookTest-' + $id)
        $shortHome = Join-Path $safeBase ('MCA-HOME-' + $id)
        $scriptPath = $script:PreparationScript
        $json = & (Get-Command pwsh).Source -NoProfile -NonInteractive -File $scriptPath -TestBasePath $safeBase -TestRoot $testRoot -CodexHomePath $shortHome
        $LASTEXITCODE | Should -Be 0
        $prepared = ($json -join "`n") | ConvertFrom-Json
        $prepared.repository | Should -Be $testRoot
        $prepared.codexHome | Should -Be $shortHome
        $prepared.cleanupCommand | Should -BeLike "*-TestRoot '$testRoot' -CodexHomePath '$shortHome' -TestBasePath '$safeBase'"
        $repoMarker = [IO.File]::ReadAllText((Join-Path $testRoot '.mycodexagent-hook-test'))
        $homeMarker = [IO.File]::ReadAllText((Join-Path $shortHome '.mycodexagent-codex-home'))
        $token = Get-ManualTestBaseToken -Path $safeBase
        $repoMarker | Should -Match ([regex]::Escape('|base=' + $token) + '$')
        $homeMarker | Should -Match ([regex]::Escape('|base=' + $token) + '$')

        $wrongBase = Join-Path $env:USERPROFILE ('wrong-hook-base-' + [guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $wrongBase
        $wrongBaseAcl = Get-Acl -LiteralPath $wrongBase
        $wrongBaseAcl.SetAccessRuleProtection($true, $false)
        foreach ($rule in @($wrongBaseAcl.Access)) { $wrongBaseAcl.RemoveAccessRuleAll($rule) }
        foreach ($principal in $trustedPrincipals) {
            $rule = [Security.AccessControl.FileSystemAccessRule]::new(
                $principal,
                [Security.AccessControl.FileSystemRights]::FullControl,
                [Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit',
                [Security.AccessControl.PropagationFlags]::None,
                [Security.AccessControl.AccessControlType]::Allow
            )
            $wrongBaseAcl.SetAccessRule($rule)
        }
        Set-Acl -LiteralPath $wrongBase -AclObject $wrongBaseAcl
        $rejectedWrongBase = & (Get-Command pwsh).Source -NoProfile -NonInteractive -File $scriptPath -Cleanup -TestBasePath $wrongBase -TestRoot $testRoot -CodexHomePath $shortHome 2>&1
        $LASTEXITCODE | Should -Not -Be 0
        ($rejectedWrongBase -join "`n") | Should -Match 'direct child of the selected safe test base'
        (Test-Path -LiteralPath $testRoot -PathType Container) | Should -BeTrue
        (Test-Path -LiteralPath $shortHome -PathType Container) | Should -BeTrue

        $unsafeBase = Join-Path $env:USERPROFILE ('unsafe-hook-base-' + [guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $unsafeBase
        $unsafeAcl = Get-Acl -LiteralPath $unsafeBase
        $unsafeAcl.SetAccessRuleProtection($true, $false)
        foreach ($rule in @($unsafeAcl.Access)) { $unsafeAcl.RemoveAccessRuleAll($rule) }
        foreach ($principal in $trustedPrincipals) {
            $rule = [Security.AccessControl.FileSystemAccessRule]::new(
                $principal,
                [Security.AccessControl.FileSystemRights]::FullControl,
                [Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit',
                [Security.AccessControl.PropagationFlags]::None,
                [Security.AccessControl.AccessControlType]::Allow
            )
            $unsafeAcl.SetAccessRule($rule)
        }
        $unsafeRule = [Security.AccessControl.FileSystemAccessRule]::new(
            [Security.Principal.SecurityIdentifier]::new('S-1-5-32-545'),
            [Security.AccessControl.FileSystemRights]::Modify,
            [Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit',
            [Security.AccessControl.PropagationFlags]::None,
            [Security.AccessControl.AccessControlType]::Allow
        )
        $unsafeAcl.AddAccessRule($unsafeRule)
        Set-Acl -LiteralPath $unsafeBase -AclObject $unsafeAcl
        $unsafeTarget = Join-Path $unsafeBase ('MyCodexAgent-HookTest-' + [guid]::NewGuid().ToString('N'))
        $unsafeHome = Join-Path $unsafeBase ('MCA-HOME-' + [guid]::NewGuid().ToString('N'))
        $rejectedUnsafeBase = & (Get-Command pwsh).Source -NoProfile -NonInteractive -File $scriptPath -TestBasePath $unsafeBase -TestRoot $unsafeTarget -CodexHomePath $unsafeHome 2>&1
        $LASTEXITCODE | Should -Not -Be 0
        ($rejectedUnsafeBase -join "`n") | Should -Match 'refusing'
        (Test-Path -LiteralPath $unsafeTarget) | Should -BeFalse
        (Test-Path -LiteralPath $unsafeHome) | Should -BeFalse

        & (Get-Command pwsh).Source -NoProfile -NonInteractive -File $scriptPath -Cleanup -TestBasePath $safeBase -TestRoot $testRoot -CodexHomePath $shortHome
        $LASTEXITCODE | Should -Be 0
        (Test-Path -LiteralPath $testRoot) | Should -BeFalse
        (Test-Path -LiteralPath $shortHome) | Should -BeFalse
        Remove-Item -LiteralPath $wrongBase -Recurse -Force
        Remove-Item -LiteralPath $unsafeBase -Recurse -Force
        Remove-Item -LiteralPath $safeBase -Recurse -Force
    }

    It 'refuses a selected base when an ancestor has an unsafe ACL or is a reparse point' {
        $trustedPrincipals = @(
            [Security.Principal.WindowsIdentity]::GetCurrent().User,
            [Security.Principal.SecurityIdentifier]::new('S-1-5-18'),
            [Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')
        )
        $setDirectoryAcl = {
            param([string]$Path, [bool]$AddUnsafeUsersRule)
            $acl = Get-Acl -LiteralPath $Path
            $acl.SetAccessRuleProtection($true, $false)
            foreach ($existingRule in @($acl.Access)) { $acl.RemoveAccessRuleAll($existingRule) }
            foreach ($principal in $trustedPrincipals) {
                $trustedRule = [Security.AccessControl.FileSystemAccessRule]::new(
                    $principal,
                    [Security.AccessControl.FileSystemRights]::FullControl,
                    [Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit',
                    [Security.AccessControl.PropagationFlags]::None,
                    [Security.AccessControl.AccessControlType]::Allow
                )
                $acl.SetAccessRule($trustedRule)
            }
            if ($AddUnsafeUsersRule) {
                $unsafeRule = [Security.AccessControl.FileSystemAccessRule]::new(
                    [Security.Principal.SecurityIdentifier]::new('S-1-5-32-545'),
                    [Security.AccessControl.FileSystemRights]::Modify,
                    [Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit',
                    [Security.AccessControl.PropagationFlags]::None,
                    [Security.AccessControl.AccessControlType]::Allow
                )
                $acl.AddAccessRule($unsafeRule)
            }
            Set-Acl -LiteralPath $Path -AclObject $acl
        }.GetNewClosure()

        $unsafeParent = Join-Path $env:USERPROFILE ('hook-base-parent-acl-' + [guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $unsafeParent
        & $setDirectoryAcl $unsafeParent $true
        $baseBelowUnsafeParent = Join-Path $unsafeParent 'safe-base'
        $null = New-Item -ItemType Directory -Path $baseBelowUnsafeParent
        & $setDirectoryAcl $baseBelowUnsafeParent $false
        $repoBelowUnsafeParent = Join-Path $baseBelowUnsafeParent ('MyCodexAgent-HookTest-' + [guid]::NewGuid().ToString('N'))
        $homeBelowUnsafeParent = $repoBelowUnsafeParent + '-CODEX_HOME'
        $aclRejected = & (Get-Command pwsh).Source -NoProfile -NonInteractive -File $script:PreparationScript -TestBasePath $baseBelowUnsafeParent -TestRoot $repoBelowUnsafeParent 2>&1
        $LASTEXITCODE | Should -Not -Be 0
        $aclMessage = (($aclRejected -join ' ') -replace "`e\[[0-9;]*m", '' -replace '\s+', ' ')
        $aclMessage | Should -Match 'nontrusted[\s\S]{0,100}principal rights'
        (Test-Path -LiteralPath $repoBelowUnsafeParent) | Should -BeFalse
        (Test-Path -LiteralPath $homeBelowUnsafeParent) | Should -BeFalse

        $actualParent = Join-Path $env:USERPROFILE ('hook-base-reparse-target-' + [guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $actualParent
        $baseInTarget = Join-Path $actualParent 'safe-base'
        $null = New-Item -ItemType Directory -Path $baseInTarget
        & $setDirectoryAcl $baseInTarget $false
        $baseLink = Join-Path $env:USERPROFILE ('hook-base-reparse-link-' + [guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Junction -Path $baseLink -Target $actualParent
        $baseThroughLink = Join-Path $baseLink 'safe-base'
        $repoThroughLink = Join-Path $baseThroughLink ('MyCodexAgent-HookTest-' + [guid]::NewGuid().ToString('N'))
        $homeThroughLink = $repoThroughLink + '-CODEX_HOME'
        $reparseRejected = & (Get-Command pwsh).Source -NoProfile -NonInteractive -File $script:PreparationScript -TestBasePath $baseThroughLink -TestRoot $repoThroughLink 2>&1
        $LASTEXITCODE | Should -Not -Be 0
        $reparseMessage = (($reparseRejected -join ' ') -replace "`e\[[0-9;]*m", '' -replace '\s+', ' ')
        $reparseMessage | Should -Match 'selected test base or an ancestor contains a symbolic link or junction'
        (Test-Path -LiteralPath $repoThroughLink) | Should -BeFalse
        (Test-Path -LiteralPath $homeThroughLink) | Should -BeFalse

        Remove-Item -LiteralPath $baseLink -Force
        Remove-Item -LiteralPath $actualParent -Recurse -Force
        Remove-Item -LiteralPath $unsafeParent -Recurse -Force
    }

    It 'creates and cleans a paired short CODEX_HOME without touching collisions or mismatched paths' {
        $manualTestBase = [Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        $id = [guid]::NewGuid().ToString('N')
        $testRoot = Join-Path $manualTestBase ('MyCodexAgent-HookTest-' + $id)
        $shortHome = Join-Path $manualTestBase ('MCA-HOME-' + $id)
        $json = & (Get-Command pwsh).Source -NoProfile -NonInteractive -File $script:PreparationScript -TestRoot $testRoot -CodexHomePath $shortHome
        $LASTEXITCODE | Should -Be 0
        $prepared = ($json -join "`n") | ConvertFrom-Json
        $prepared.repository | Should -Be $testRoot
        $prepared.codexHome | Should -Be $shortHome
        $prepared.codexHome.Length | Should -BeLessThan $testRoot.Length
        $prepared.cleanupCommand | Should -BeLike "*-TestRoot '$testRoot' -CodexHomePath '$shortHome'"
        $tokens = $null
        $parseErrors = $null
        [void][Management.Automation.Language.Parser]::ParseInput($prepared.cleanupCommand, [ref]$tokens, [ref]$parseErrors)
        $parseErrors.Count | Should -Be 0

        $repoMarker = [IO.File]::ReadAllText((Join-Path $testRoot '.mycodexagent-hook-test'))
        $homeMarker = [IO.File]::ReadAllText((Join-Path $shortHome '.mycodexagent-codex-home'))
        $repoMarker | Should -Be "MyCodexAgent isolated Hook test repository|repo=MyCodexAgent-HookTest-$id|home=MCA-HOME-$id"
        $homeMarker | Should -Be "MyCodexAgent isolated Codex home|repo=MyCodexAgent-HookTest-$id|home=MCA-HOME-$id"
        $preparedBranch = (git -C $testRoot branch --show-current).Trim()
        $LASTEXITCODE | Should -Be 0
        $preparedBranch | Should -Not -BeNullOrEmpty
        $ignoreSource = git -C $testRoot check-ignore --no-index -v -- '.codex/state/manual-test-probe.json'
        $LASTEXITCODE | Should -Be 0
        ($ignoreSource -join "`n") | Should -Match '(?m)^\.gitignore:'
        foreach ($path in @($testRoot, $shortHome)) {
            $acl = Get-Acl -LiteralPath $path
            $acl.AreAccessRulesProtected | Should -BeTrue
            $item = Get-Item -LiteralPath $path -Force
            [int]($item.Attributes -band [IO.FileAttributes]::ReparsePoint) | Should -Be 0
        }

        $mismatchedHome = Join-Path $manualTestBase ('MCA-HOME-' + [guid]::NewGuid().ToString('N'))
        $rejectedCleanup = & (Get-Command pwsh).Source -NoProfile -NonInteractive -File $script:PreparationScript -Cleanup -TestRoot $testRoot -CodexHomePath $mismatchedHome 2>&1
        $LASTEXITCODE | Should -Not -Be 0
        ($rejectedCleanup -join "`n") | Should -Match 'marked MyCodexAgent Hook test directory'
        (Test-Path -LiteralPath $testRoot -PathType Container) | Should -BeTrue
        (Test-Path -LiteralPath $shortHome -PathType Container) | Should -BeTrue

        $homeMarkerPath = Join-Path $shortHome '.mycodexagent-codex-home'
        $expectedHomeMarker = [IO.File]::ReadAllText($homeMarkerPath)
        [IO.File]::WriteAllText($homeMarkerPath, 'MyCodexAgent isolated Codex home|repo=other|home=other', [Text.UTF8Encoding]::new($false))
        $forgedMarkerCleanup = & (Get-Command pwsh).Source -NoProfile -NonInteractive -File $script:PreparationScript -Cleanup -TestRoot $testRoot -CodexHomePath $shortHome 2>&1
        $LASTEXITCODE | Should -Not -Be 0
        ($forgedMarkerCleanup -join "`n") | Should -Match 'CODEX_HOME marker is invalid'
        (Test-Path -LiteralPath $testRoot -PathType Container) | Should -BeTrue
        (Test-Path -LiteralPath $shortHome -PathType Container) | Should -BeTrue
        [IO.File]::WriteAllText($homeMarkerPath, $expectedHomeMarker, [Text.UTF8Encoding]::new($false))

        & (Get-Command pwsh).Source -NoProfile -NonInteractive -File $script:PreparationScript -Cleanup -TestRoot $testRoot -CodexHomePath $shortHome
        $LASTEXITCODE | Should -Be 0
        (Test-Path -LiteralPath $testRoot) | Should -BeFalse
        (Test-Path -LiteralPath $shortHome) | Should -BeFalse
    }

    It 'refuses a pre-existing short-home collision before creating the paired repository' {
        $manualTestBase = [Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        $id = [guid]::NewGuid().ToString('N')
        $testRoot = Join-Path $manualTestBase ('MyCodexAgent-HookTest-' + $id)
        $shortHome = Join-Path $manualTestBase ('MCA-HOME-' + $id)
        $null = New-Item -ItemType Directory -Path $shortHome
        $sentinel = Join-Path $shortHome 'preserve.txt'
        [IO.File]::WriteAllText($sentinel, 'preserve')

        $rejected = & (Get-Command pwsh).Source -NoProfile -NonInteractive -File $script:PreparationScript -TestRoot $testRoot -CodexHomePath $shortHome 2>&1
        $LASTEXITCODE | Should -Not -Be 0
        ($rejected -join "`n") | Should -Match 'already exists'
        (Test-Path -LiteralPath $sentinel -PathType Leaf) | Should -BeTrue
        (Test-Path -LiteralPath $testRoot) | Should -BeFalse

        Remove-Item -LiteralPath $shortHome -Recurse -Force
    }

    It 'protects the temporary Codex home, escapes emitted commands, and refuses reparse-point cleanup' {
        $manualTestBase = [Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        $testRoot = Join-Path $manualTestBase ('MyCodexAgent-HookTest-' + [guid]::NewGuid().ToString('N'))
        $json = & (Get-Command pwsh).Source -NoProfile -NonInteractive -File $script:PreparationScript -TestRoot $testRoot
        $LASTEXITCODE | Should -Be 0
        $prepared = ($json -join "`n") | ConvertFrom-Json
        $prepared.repository | Should -Be $testRoot
        $prepared.codexHome | Should -Be ($testRoot + '-CODEX_HOME')
        (Test-Path -LiteralPath (Join-Path $testRoot 'scripts/StateHook.psm1') -PathType Leaf) | Should -BeTrue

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
        $currentSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        $permittedOwners = @($currentSid, 'S-1-5-32-544')
        foreach ($acl in @($homeAcl, $repositoryAcl)) {
            ([Security.Principal.NTAccount]::new($acl.Owner).Translate([Security.Principal.SecurityIdentifier]).Value) | Should -BeIn $permittedOwners
        }
        $allowedSids = @(
            $currentSid,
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

        $junctionTarget = Join-Path $TestDrive 'hook-root-junction-target'
        $junctionPath = Join-Path $manualTestBase ('MyCodexAgent-HookTest-' + [guid]::NewGuid().ToString('N'))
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

        $collisionTarget = Join-Path $TestDrive 'hook-creation-race-target'
        $null = New-Item -ItemType Directory -Path $collisionTarget
        $collisionSentinel = Join-Path $collisionTarget 'must-survive.txt'
        [IO.File]::WriteAllText($collisionSentinel, 'preserve')
        $collisionPath = Join-Path $manualTestBase ('MyCodexAgent-HookTest-' + [guid]::NewGuid().ToString('N'))
        $collisionHome = $collisionPath + '-CODEX_HOME'
        $null = New-Item -ItemType Junction -Path $collisionPath -Target $collisionTarget
        $collisionRejected = & (Get-Command pwsh).Source -NoProfile -NonInteractive -File $script:PreparationScript -TestRoot $collisionPath 2>&1
        $LASTEXITCODE | Should -Not -Be 0
        ($collisionRejected -join "`n") | Should -Match 'already exists'
        (Test-Path -LiteralPath $collisionSentinel -PathType Leaf) | Should -BeTrue
        (Test-Path -LiteralPath $collisionHome) | Should -BeFalse
        Remove-Item -LiteralPath $collisionPath -Force
        Remove-Item -LiteralPath $collisionTarget -Recurse -Force

        $invalidName = Join-Path $manualTestBase ('MyCodexAgent-HookTest-invalid-' + [guid]::NewGuid().ToString('N'))
        $invalidHome = $invalidName + '-CODEX_HOME'
        $null = New-Item -ItemType Directory -Path $invalidName
        $null = New-Item -ItemType Directory -Path $invalidHome
        [IO.File]::WriteAllText((Join-Path $invalidName '.mycodexagent-hook-test'), 'MyCodexAgent isolated Hook test repository')
        [IO.File]::WriteAllText((Join-Path $invalidHome '.mycodexagent-codex-home'), 'MyCodexAgent isolated Codex home')
        $invalidNameRejected = & (Get-Command pwsh).Source -NoProfile -NonInteractive -File $script:PreparationScript -Cleanup -TestRoot $invalidName 2>&1
        $LASTEXITCODE | Should -Not -Be 0
        ($invalidNameRejected -join "`n") | Should -Match 'exact MyCodexAgent-HookTest'
        (Test-Path -LiteralPath $invalidName) | Should -BeTrue
        Remove-Item -LiteralPath $invalidName -Recurse -Force
        Remove-Item -LiteralPath $invalidHome -Recurse -Force

        & "$env:SystemRoot\System32\icacls.exe" $testRoot '/grant' '*S-1-5-32-545:(M)' | Out-Null
        $LASTEXITCODE | Should -Be 0
        $unsafeAclRejected = & (Get-Command pwsh).Source -NoProfile -NonInteractive -File $script:PreparationScript -Cleanup -TestRoot $testRoot 2>&1
        $LASTEXITCODE | Should -Not -Be 0
        ($unsafeAclRejected -join "`n") | Should -Match 'unexpected access rule'
        (Test-Path -LiteralPath $testRoot) | Should -BeTrue
        & "$env:SystemRoot\System32\icacls.exe" $testRoot '/remove:g' '*S-1-5-32-545' | Out-Null
        $LASTEXITCODE | Should -Be 0

        & "$env:SystemRoot\System32\icacls.exe" $testRoot '/inheritance:e' | Out-Null
        $LASTEXITCODE | Should -Be 0
        $inheritedAclRejected = & (Get-Command pwsh).Source -NoProfile -NonInteractive -File $script:PreparationScript -Cleanup -TestRoot $testRoot 2>&1
        $LASTEXITCODE | Should -Not -Be 0
        ($inheritedAclRejected -join "`n") | Should -Match 'inherited ACLs'
        (Test-Path -LiteralPath $testRoot) | Should -BeTrue
        & "$env:SystemRoot\System32\icacls.exe" $testRoot '/inheritance:r' | Out-Null
        $LASTEXITCODE | Should -Be 0

        & (Get-Command pwsh).Source -NoProfile -NonInteractive -File $script:PreparationScript -Cleanup -TestRoot $testRoot
        $LASTEXITCODE | Should -Be 0
        (Test-Path -LiteralPath $prepared.repository) | Should -BeFalse
        (Test-Path -LiteralPath $prepared.codexHome) | Should -BeFalse
        (Test-Path -LiteralPath $sentinel) | Should -BeTrue
    }
}
