[CmdletBinding()]
param(
    [Parameter()][string]$RepositoryRoot = (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)),
    [Parameter()][string]$TestRoot,
    [Parameter()][string]$TestBasePath,
    [Parameter()][string]$CodexHomePath,
    [Parameter()][switch]$Cleanup
)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '../../scripts/ManualHookAcl.psm1') -Force

function Protect-ManualTestDirectory {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)

    $acl = Get-Acl -LiteralPath $Path
    $acl.SetAccessRuleProtection($true, $false)
    foreach ($rule in @($acl.Access)) { $acl.RemoveAccessRuleAll($rule) }

    $principals = @(
        [Security.Principal.WindowsIdentity]::GetCurrent().User,
        [Security.Principal.SecurityIdentifier]::new('S-1-5-18'),
        [Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')
    )
    foreach ($principal in $principals) {
        $accessRule = [Security.AccessControl.FileSystemAccessRule]::new(
            $principal,
            [Security.AccessControl.FileSystemRights]::FullControl,
            [Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit',
            [Security.AccessControl.PropagationFlags]::None,
            [Security.AccessControl.AccessControlType]::Allow
        )
        $acl.SetAccessRule($accessRule)
    }
    Set-Acl -LiteralPath $Path -AclObject $acl

    $verifiedAcl = Get-Acl -LiteralPath $Path
    if (-not $verifiedAcl.AreAccessRulesProtected) { throw 'Temporary test directory ACL inheritance could not be disabled.' }
    $allowedSids = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($principal in $principals) { $null = $allowedSids.Add($principal.Value) }
    foreach ($rule in $verifiedAcl.Access) {
        try { $sid = $rule.IdentityReference.Translate([Security.Principal.SecurityIdentifier]).Value }
        catch { throw 'Temporary test directory ACL contains an unresolvable identity.' }
        if ($sid -notin $allowedSids -or $rule.AccessControlType -ne [Security.AccessControl.AccessControlType]::Allow) {
            throw 'Temporary test directory ACL contains an unexpected access rule.'
        }
    }
}

function Get-TrustedManualTestSidSet {
    [CmdletBinding()]
    param()

    $trustedSids = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $null = $trustedSids.Add([Security.Principal.WindowsIdentity]::GetCurrent().User.Value)
    $null = $trustedSids.Add('S-1-5-18')
    $null = $trustedSids.Add('S-1-5-32-544')
    $trustedInstaller = [Security.Principal.NTAccount]::new('NT SERVICE\TrustedInstaller').Translate([Security.Principal.SecurityIdentifier]).Value
    $null = $trustedSids.Add($trustedInstaller)
    return $trustedSids
}

function Assert-ManualTestParentIsSafe {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)

    $resolvedPath = ConvertTo-ManualTestFullPath -Path $Path
    if (-not (Test-Path -LiteralPath $resolvedPath -PathType Container)) {
        throw 'The Hook test base directory must already exist; the helper will not create or modify its ACL.'
    }

    $trustedSids = Get-TrustedManualTestSidSet
    $ancestors = [Collections.Generic.List[string]]::new()
    $currentPath = $resolvedPath
    while (-not [string]::IsNullOrEmpty($currentPath)) {
        $ancestors.Add($currentPath)
        $parentPath = [IO.Path]::GetDirectoryName($currentPath.TrimEnd([IO.Path]::DirectorySeparatorChar))
        if ([string]::IsNullOrEmpty($parentPath) -or $parentPath -eq $currentPath) { break }
        $currentPath = $parentPath
    }
    $ancestors.Reverse()
    $parentRaceRights = [Security.AccessControl.FileSystemRights]::DeleteSubdirectoriesAndFiles -bor
        [Security.AccessControl.FileSystemRights]::Delete -bor
        [Security.AccessControl.FileSystemRights]::ChangePermissions -bor
        [Security.AccessControl.FileSystemRights]::TakeOwnership
    $baseRaceRights = [Security.AccessControl.FileSystemRights]::CreateFiles -bor
        [Security.AccessControl.FileSystemRights]::CreateDirectories -bor
        [Security.AccessControl.FileSystemRights]::WriteData -bor
        [Security.AccessControl.FileSystemRights]::AppendData -bor
        [Security.AccessControl.FileSystemRights]::WriteAttributes -bor
        [Security.AccessControl.FileSystemRights]::WriteExtendedAttributes -bor
        [Security.AccessControl.FileSystemRights]::Delete -bor
        [Security.AccessControl.FileSystemRights]::DeleteSubdirectoriesAndFiles -bor
        [Security.AccessControl.FileSystemRights]::ChangePermissions -bor
        [Security.AccessControl.FileSystemRights]::TakeOwnership
    foreach ($ancestor in $ancestors) {
        $item = Get-Item -LiteralPath $ancestor -Force -ErrorAction Stop
        if (-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
            throw 'The selected test base or an ancestor contains a symbolic link or junction.'
        }
        $acl = Get-Acl -LiteralPath $ancestor
        if ([string]::IsNullOrWhiteSpace($acl.Owner)) { throw 'A test-base ancestor has no verifiable owner.' }
        try { $ownerSid = ([Security.Principal.NTAccount]::new($acl.Owner)).Translate([Security.Principal.SecurityIdentifier]).Value }
        catch { throw 'A test-base ancestor owner could not be resolved.' }
        if ($ownerSid -notin $trustedSids) { throw 'A test-base ancestor has an untrusted owner.' }
        $relevantRights = if ($ancestor -ieq $resolvedPath) { $baseRaceRights } else { $parentRaceRights }
        foreach ($rule in $acl.Access) {
            if ($ancestor -ine $resolvedPath -and ($rule.PropagationFlags -band [Security.AccessControl.PropagationFlags]::InheritOnly) -ne 0) { continue }
            try { $sid = $rule.IdentityReference.Translate([Security.Principal.SecurityIdentifier]).Value }
            catch { throw "Ancestor ACL at '$ancestor' contains an unresolvable principal; safe test creation cannot be verified." }
            if ($sid -notin $trustedSids -and (Test-ManualTestAclRuleIsUnsafe -Rule $rule -RelevantRights $relevantRights)) {
                throw "Ancestor ACL at '$ancestor' grants a nontrusted principal rights that could replace a path component or race test creation; refusing."
            }
        }
    }
}

function Assert-ManualTestDirectoryOwner {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)

    $item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if (-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
        throw 'The newly created test path is not a plain directory.'
    }
    $acl = Get-Acl -LiteralPath $Path
    $currentSid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    try { $ownerSid = ([Security.Principal.NTAccount]::new($acl.Owner)).Translate([Security.Principal.SecurityIdentifier]).Value }
    catch { throw 'The newly created test directory owner could not be resolved.' }
    $permittedOwners = @($currentSid, 'S-1-5-32-544')
    if ($ownerSid -notin $permittedOwners) { throw 'The newly created test directory owner is neither the current user nor the trusted local Administrators group.' }
}

function Assert-ManualTestDirectorySafeToRemove {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)

    Assert-ManualTestDirectoryOwner -Path $Path
    $acl = Get-Acl -LiteralPath $Path
    if (-not $acl.AreAccessRulesProtected) { throw 'Cleanup refuses a test directory with inherited ACLs.' }
    $allowedSids = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $expectedSids = @(
        [Security.Principal.WindowsIdentity]::GetCurrent().User.Value,
        'S-1-5-18',
        'S-1-5-32-544'
    )
    foreach ($sid in $expectedSids) { $null = $allowedSids.Add($sid) }
    $observedSids = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($rule in $acl.Access) {
        try { $sid = $rule.IdentityReference.Translate([Security.Principal.SecurityIdentifier]).Value }
        catch { throw 'Cleanup refuses a test directory ACL with an unresolvable identity.' }
        if ($sid -notin $allowedSids -or $rule.AccessControlType -ne [Security.AccessControl.AccessControlType]::Allow -or
            [int]$rule.FileSystemRights -ne [int][Security.AccessControl.FileSystemRights]::FullControl) {
            throw 'Cleanup refuses a test directory ACL with an unexpected access rule.'
        }
        $null = $observedSids.Add($sid)
    }
    if ($observedSids.Count -ne $allowedSids.Count) { throw 'Cleanup refuses a test directory missing a required protected ACL principal.' }
}

function Assert-ManualTestTreeHasNoReparsePoint {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)

    $rootItem = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if (-not $rootItem.PSIsContainer -or ($rootItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
        throw 'Cleanup refuses a test directory that is not a plain directory.'
    }
    $directories = [Collections.Generic.Stack[string]]::new()
    $directories.Push($rootItem.FullName)
    while ($directories.Count -gt 0) {
        $current = $directories.Pop()
        foreach ($item in Get-ChildItem -LiteralPath $current -Force -ErrorAction Stop) {
            if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
                throw 'Cleanup refuses a test tree containing a symbolic link or junction.'
            }
            if ($item.PSIsContainer) { $directories.Push($item.FullName) }
        }
    }
}

$sourceRoot = [IO.Path]::GetFullPath($RepositoryRoot)
$localAppData = ConvertTo-ManualTestFullPath -Path ([Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData))
$manualTestBase = if ([string]::IsNullOrWhiteSpace($TestBasePath)) { $localAppData } else { ConvertTo-ManualTestFullPath -Path $TestBasePath }
$usesCustomBase = $manualTestBase -ine $localAppData
Assert-ManualTestParentIsSafe -Path $manualTestBase
$baseToken = if ($usesCustomBase) { Get-ManualTestBaseToken -Path $manualTestBase } else { $null }

if ($Cleanup) {
    if ([string]::IsNullOrWhiteSpace($TestRoot)) { throw '-TestRoot is required with -Cleanup.' }
    $targetRoot = ConvertTo-ManualTestFullPath -Path $TestRoot
    $targetName = [IO.Path]::GetFileName($targetRoot)
    if ($targetName -cnotmatch '^MyCodexAgent-HookTest-[0-9a-f]{32}$') {
        throw 'Cleanup requires the exact MyCodexAgent-HookTest-<32 hex GUID> directory name.'
    }
    $markerPath = Join-Path $targetRoot '.mycodexagent-hook-test'
    $usesCustomHome = -not [string]::IsNullOrWhiteSpace($CodexHomePath)
    $homeRoot = if ($usesCustomHome) { ConvertTo-ManualTestFullPath -Path $CodexHomePath } else { $targetRoot + '-CODEX_HOME' }
    $homeMarkerPath = Join-Path $homeRoot '.mycodexagent-codex-home'
    if (-not (Test-Path -LiteralPath $markerPath -PathType Leaf) -or -not (Test-Path -LiteralPath $homeMarkerPath -PathType Leaf)) {
        throw 'Cleanup is restricted to a marked MyCodexAgent Hook test directory under the selected safe test base.'
    }
    if ((ConvertTo-ManualTestFullPath -Path ([IO.Path]::GetDirectoryName($targetRoot))) -ine $manualTestBase) {
        throw 'Cleanup is restricted to a direct child of the selected safe test base.'
    }
    if ($usesCustomHome) {
        $homeName = [IO.Path]::GetFileName($homeRoot)
        if ($homeName -cnotmatch '^MCA-HOME(?:-[0-9a-f]{32})?$' -or
            (ConvertTo-ManualTestFullPath -Path ([IO.Path]::GetDirectoryName($homeRoot))) -ine $manualTestBase -or
            $homeRoot -ieq $targetRoot) {
            throw 'Cleanup requires the paired short CODEX_HOME to be a distinct direct child of the selected safe test base named MCA-HOME or MCA-HOME-<32 hex GUID>.'
        }
    }
    Assert-ManualTestDirectorySafeToRemove -Path $targetRoot
    Assert-ManualTestDirectorySafeToRemove -Path $homeRoot
    Assert-ManualTestTreeHasNoReparsePoint -Path $targetRoot
    Assert-ManualTestTreeHasNoReparsePoint -Path $homeRoot
    foreach ($markerPathToCheck in @($markerPath, $homeMarkerPath)) {
        $markerItem = Get-Item -LiteralPath $markerPathToCheck -Force
        if (($markerItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw 'Cleanup refuses a marker reached through a symbolic link.' }
    }
    $marker = [IO.File]::ReadAllText($markerPath)
    $expectedMarker = if ($usesCustomHome) {
        'MyCodexAgent isolated Hook test repository|repo=' + $targetName + '|home=' + [IO.Path]::GetFileName($homeRoot)
    }
    else { 'MyCodexAgent isolated Hook test repository' }
    if ($usesCustomBase) { $expectedMarker += '|base=' + $baseToken }
    if ($marker -cne $expectedMarker) { throw 'Hook test marker is invalid or does not identify the requested CODEX_HOME.' }
    $homeMarker = [IO.File]::ReadAllText($homeMarkerPath)
    $expectedHomeMarker = if ($usesCustomHome) {
        'MyCodexAgent isolated Codex home|repo=' + $targetName + '|home=' + [IO.Path]::GetFileName($homeRoot)
    }
    else { 'MyCodexAgent isolated Codex home' }
    if ($usesCustomBase) { $expectedHomeMarker += '|base=' + $baseToken }
    if ($homeMarker -cne $expectedHomeMarker) { throw 'Temporary CODEX_HOME marker is invalid or does not identify the requested repository.' }
    Remove-Item -LiteralPath $targetRoot -Recurse -Force
    Remove-Item -LiteralPath $homeRoot -Recurse -Force
    Write-Output 'Removed the isolated Hook test repository and temporary CODEX_HOME.'
    exit 0
}

if ([string]::IsNullOrWhiteSpace($TestRoot)) {
    $TestRoot = Join-Path $manualTestBase ('MyCodexAgent-HookTest-' + [guid]::NewGuid().ToString('N'))
}
$targetRoot = ConvertTo-ManualTestFullPath -Path $TestRoot
$targetName = [IO.Path]::GetFileName($targetRoot)
if ($targetName -cnotmatch '^MyCodexAgent-HookTest-[0-9a-f]{32}$') {
    throw 'The isolated Hook test repository name must be MyCodexAgent-HookTest-<32 hex GUID>.'
}
if ((ConvertTo-ManualTestFullPath -Path ([IO.Path]::GetDirectoryName($targetRoot))) -ine $manualTestBase) {
    throw 'The isolated Hook test repository must be a direct child of the selected safe test base.'
}
if (Test-Path -LiteralPath $targetRoot) { throw 'The requested Hook test repository already exists; choose a new temporary path.' }
$homeRoot = $targetRoot + '-CODEX_HOME'
if (-not [string]::IsNullOrWhiteSpace($CodexHomePath)) {
    $homeRoot = ConvertTo-ManualTestFullPath -Path $CodexHomePath
    $homeName = [IO.Path]::GetFileName($homeRoot)
    if ($homeName -cnotmatch '^MCA-HOME(?:-[0-9a-f]{32})?$') {
        throw 'The short CODEX_HOME must be named MCA-HOME or MCA-HOME-<32 hex GUID>.'
    }
    if ((ConvertTo-ManualTestFullPath -Path ([IO.Path]::GetDirectoryName($homeRoot))) -ine $manualTestBase) {
        throw 'The short CODEX_HOME must be a direct child of the selected safe test base.'
    }
    if ($homeRoot -ieq $targetRoot) { throw 'The repository and CODEX_HOME must be distinct paths.' }
}
if (Test-Path -LiteralPath $homeRoot) { throw 'The requested temporary CODEX_HOME already exists; choose another test path.' }

$null = New-Item -ItemType Directory -Path $targetRoot
Assert-ManualTestDirectoryOwner -Path $targetRoot
Protect-ManualTestDirectory -Path $targetRoot
$null = Get-Item -LiteralPath $manualTestBase -Force -ErrorAction Stop
Assert-ManualTestParentIsSafe -Path $manualTestBase
$null = New-Item -ItemType Directory -Path $homeRoot
Assert-ManualTestDirectoryOwner -Path $homeRoot
Protect-ManualTestDirectory -Path $homeRoot
Assert-ManualTestDirectoryOwner -Path $targetRoot
Assert-ManualTestDirectoryOwner -Path $homeRoot

$usesCustomHome = -not [string]::IsNullOrWhiteSpace($CodexHomePath)
$targetName = [IO.Path]::GetFileName($targetRoot)
$homeName = [IO.Path]::GetFileName($homeRoot)
$repositoryMarker = if ($usesCustomHome) {
    'MyCodexAgent isolated Hook test repository|repo=' + $targetName + '|home=' + $homeName
}
else { 'MyCodexAgent isolated Hook test repository' }
$homeMarker = if ($usesCustomHome) {
    'MyCodexAgent isolated Codex home|repo=' + $targetName + '|home=' + $homeName
}
else { 'MyCodexAgent isolated Codex home' }
if ($usesCustomBase) {
    $repositoryMarker += '|base=' + $baseToken
    $homeMarker += '|base=' + $baseToken
}
[IO.File]::WriteAllText((Join-Path $targetRoot '.mycodexagent-hook-test'), $repositoryMarker, [Text.UTF8Encoding]::new($false))
[IO.File]::WriteAllText((Join-Path $homeRoot '.mycodexagent-codex-home'), $homeMarker, [Text.UTF8Encoding]::new($false))
$null = New-Item -ItemType Directory -Path (Join-Path $targetRoot '.codex')
$null = New-Item -ItemType Directory -Path (Join-Path $targetRoot 'scripts')
Copy-Item -LiteralPath (Join-Path $sourceRoot 'hooks/hooks.json') -Destination (Join-Path $targetRoot '.codex/hooks.json')
Copy-Item -LiteralPath (Join-Path $sourceRoot 'scripts/StateHook.psm1') -Destination (Join-Path $targetRoot 'scripts/StateHook.psm1')
Copy-Item -LiteralPath (Join-Path $sourceRoot 'scripts/Invoke-StateHook.ps1') -Destination (Join-Path $targetRoot 'scripts/Invoke-StateHook.ps1')
Copy-Item -LiteralPath (Join-Path $sourceRoot 'scripts/StateStore.psm1') -Destination (Join-Path $targetRoot 'scripts/StateStore.psm1')
[IO.File]::WriteAllText((Join-Path $targetRoot '.gitignore'), ".codex/state/`r`n", [Text.UTF8Encoding]::new($false))

& git -C $targetRoot init --quiet
if ($LASTEXITCODE -ne 0) { throw 'Could not initialize the isolated Git repository.' }
& git -C $targetRoot add -- .codex/hooks.json .gitignore scripts/StateHook.psm1 scripts/Invoke-StateHook.ps1 scripts/StateStore.psm1
if ($LASTEXITCODE -ne 0) { throw 'Could not stage isolated Hook test files.' }
& git -C $targetRoot -c user.name='MyCodexAgent isolated test' -c user.email='mycodexagent-test@example.invalid' -c commit.gpgsign=false commit --quiet -m 'Prepare isolated MyCodexAgent Hook test'
if ($LASTEXITCODE -ne 0) { throw 'Could not commit isolated Hook test files.' }

$escapedHomeRoot = $homeRoot.Replace("'", "''")
$escapedTargetRoot = $targetRoot.Replace("'", "''")
$escapedScriptPath = $PSScriptRoot.Replace("'", "''")
$cleanupHomeArgument = if ($usesCustomHome) { " -CodexHomePath '$escapedHomeRoot'" } else { '' }
$escapedBasePath = $manualTestBase.Replace("'", "''")
$cleanupBaseArgument = if ($usesCustomBase) { " -TestBasePath '$escapedBasePath'" } else { '' }
[pscustomobject]@{
    repository = $targetRoot
    codexHome = $homeRoot
    commit = (& git -C $targetRoot rev-parse HEAD).Trim()
    codexCommand = "`$env:CODEX_HOME = '$escapedHomeRoot'; codex --no-daemon --cd '$escapedTargetRoot'"
    cleanupCommand = "pwsh -NoProfile -File '$escapedScriptPath/Prepare-HookManualTest.ps1' -Cleanup -TestRoot '$escapedTargetRoot'$cleanupHomeArgument$cleanupBaseArgument"
} | ConvertTo-Json -Depth 4
