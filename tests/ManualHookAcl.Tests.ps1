BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '../scripts/ManualHookAcl.psm1') -Force
    $script:UntrustedSid = [Security.Principal.SecurityIdentifier]::new('S-1-5-32-545')
    $script:RaceRights = [Security.AccessControl.FileSystemRights]::CreateFiles -bor
        [Security.AccessControl.FileSystemRights]::CreateDirectories -bor
        [Security.AccessControl.FileSystemRights]::WriteData -bor
        [Security.AccessControl.FileSystemRights]::Delete -bor
        [Security.AccessControl.FileSystemRights]::DeleteSubdirectoriesAndFiles -bor
        [Security.AccessControl.FileSystemRights]::ChangePermissions -bor
        [Security.AccessControl.FileSystemRights]::TakeOwnership
}

Describe 'Manual Hook ACL inheritance policy' {
    It 'normalizes test-base paths without trimming a volume root' {
        $driveRoot = [IO.Path]::GetPathRoot($TestDrive)
        ConvertTo-ManualTestFullPath -Path $driveRoot | Should -Be $driveRoot

        $pathWithSeparator = (Join-Path $TestDrive 'safe-base') + [IO.Path]::DirectorySeparatorChar
        ConvertTo-ManualTestFullPath -Path $pathWithSeparator | Should -Be ([IO.Path]::GetFullPath((Join-Path $TestDrive 'safe-base')))
    }

    It 'creates a stable, path-specific base marker token' {
        $basePath = Join-Path $TestDrive 'safe-base'
        $equivalentPath = $basePath + [IO.Path]::DirectorySeparatorChar
        $token = Get-ManualTestBaseToken -Path $basePath
        $token | Should -Match '^[0-9a-f]{64}$'
        (Get-ManualTestBaseToken -Path $equivalentPath) | Should -Be $token
        (Get-ManualTestBaseToken -Path (Join-Path $TestDrive 'other-base')) | Should -Not -Be $token
    }

    It 'rejects an inherit-only child-directory ACE that grants a path race right' {
        $rule = [Security.AccessControl.FileSystemAccessRule]::new(
            $script:UntrustedSid,
            [Security.AccessControl.FileSystemRights]::CreateDirectories -bor [Security.AccessControl.FileSystemRights]::DeleteSubdirectoriesAndFiles,
            [Security.AccessControl.InheritanceFlags]::ContainerInherit,
            [Security.AccessControl.PropagationFlags]::InheritOnly,
            [Security.AccessControl.AccessControlType]::Allow
        )

        Test-ManualTestAclRuleIsUnsafe -Rule $rule -RelevantRights $script:RaceRights | Should -BeTrue
    }

    It 'rejects an inherit-only child-object ACE with a dangerous granted right' {
        $rule = [Security.AccessControl.FileSystemAccessRule]::new(
            $script:UntrustedSid,
            [Security.AccessControl.FileSystemRights]::ChangePermissions,
            [Security.AccessControl.InheritanceFlags]::ObjectInherit,
            [Security.AccessControl.PropagationFlags]::InheritOnly,
            [Security.AccessControl.AccessControlType]::Allow
        )

        Test-ManualTestAclRuleIsUnsafe -Rule $rule -RelevantRights $script:RaceRights | Should -BeTrue
    }

    It 'ignores deny ACEs and allow ACEs without path-race rights' {
        $denyRule = [Security.AccessControl.FileSystemAccessRule]::new(
            $script:UntrustedSid,
            [Security.AccessControl.FileSystemRights]::DeleteSubdirectoriesAndFiles,
            [Security.AccessControl.InheritanceFlags]::ContainerInherit,
            [Security.AccessControl.PropagationFlags]::InheritOnly,
            [Security.AccessControl.AccessControlType]::Deny
        )
        $nonPropagatingRule = [Security.AccessControl.FileSystemAccessRule]::new(
            $script:UntrustedSid,
            [Security.AccessControl.FileSystemRights]::Read,
            [Security.AccessControl.InheritanceFlags]::None,
            [Security.AccessControl.PropagationFlags]::InheritOnly,
            [Security.AccessControl.AccessControlType]::Allow
        )

        Test-ManualTestAclRuleIsUnsafe -Rule $denyRule -RelevantRights $script:RaceRights | Should -BeFalse
        Test-ManualTestAclRuleIsUnsafe -Rule $nonPropagatingRule -RelevantRights $script:RaceRights | Should -BeFalse
    }
}
