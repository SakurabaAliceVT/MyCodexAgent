[CmdletBinding()]
param(
    [Parameter()][string]$RepositoryRoot = (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)),
    [Parameter()][string]$TestRoot,
    [Parameter()][switch]$Cleanup
)

$ErrorActionPreference = 'Stop'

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
$tempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar

if ($Cleanup) {
    if ([string]::IsNullOrWhiteSpace($TestRoot)) { throw '-TestRoot is required with -Cleanup.' }
    $targetRoot = [IO.Path]::GetFullPath($TestRoot).TrimEnd([IO.Path]::DirectorySeparatorChar)
    $markerPath = Join-Path $targetRoot '.mycodexagent-hook-test'
    $homeRoot = $targetRoot + '-CODEX_HOME'
    $homeMarkerPath = Join-Path $homeRoot '.mycodexagent-codex-home'
    if (-not $targetRoot.StartsWith($tempRoot, [StringComparison]::OrdinalIgnoreCase) -or -not (Test-Path -LiteralPath $markerPath -PathType Leaf) -or -not (Test-Path -LiteralPath $homeMarkerPath -PathType Leaf)) {
        throw 'Cleanup is restricted to a marked MyCodexAgent Hook test directory under the system temporary directory.'
    }
    if ([IO.Path]::GetDirectoryName($targetRoot).TrimEnd([IO.Path]::DirectorySeparatorChar) -ine $tempRoot.TrimEnd([IO.Path]::DirectorySeparatorChar)) {
        throw 'Cleanup is restricted to a direct child of the system temporary directory.'
    }
    Assert-ManualTestTreeHasNoReparsePoint -Path $targetRoot
    Assert-ManualTestTreeHasNoReparsePoint -Path $homeRoot
    foreach ($markerPathToCheck in @($markerPath, $homeMarkerPath)) {
        $markerItem = Get-Item -LiteralPath $markerPathToCheck -Force
        if (($markerItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw 'Cleanup refuses a marker reached through a symbolic link.' }
    }
    $marker = [IO.File]::ReadAllText($markerPath)
    if ($marker -cne 'MyCodexAgent isolated Hook test repository') { throw 'Hook test marker is invalid.' }
    $homeMarker = [IO.File]::ReadAllText($homeMarkerPath)
    if ($homeMarker -cne 'MyCodexAgent isolated Codex home') { throw 'Temporary CODEX_HOME marker is invalid.' }
    Remove-Item -LiteralPath $targetRoot -Recurse -Force
    Remove-Item -LiteralPath $homeRoot -Recurse -Force
    Write-Output 'Removed the isolated Hook test repository and temporary CODEX_HOME.'
    exit 0
}

if ([string]::IsNullOrWhiteSpace($TestRoot)) {
    $TestRoot = Join-Path $tempRoot ('MyCodexAgent-HookTest-' + [guid]::NewGuid().ToString('N'))
}
$targetRoot = [IO.Path]::GetFullPath($TestRoot).TrimEnd([IO.Path]::DirectorySeparatorChar)
if (-not $targetRoot.StartsWith($tempRoot, [StringComparison]::OrdinalIgnoreCase)) { throw 'The isolated Hook test repository must be created under the system temporary directory.' }
if ([IO.Path]::GetDirectoryName($targetRoot).TrimEnd([IO.Path]::DirectorySeparatorChar) -ine $tempRoot.TrimEnd([IO.Path]::DirectorySeparatorChar)) {
    throw 'The isolated Hook test repository must be a direct child of the system temporary directory.'
}
if (Test-Path -LiteralPath $targetRoot) { throw 'The requested Hook test repository already exists; choose a new temporary path.' }
$homeRoot = $targetRoot + '-CODEX_HOME'
if (Test-Path -LiteralPath $homeRoot) { throw 'The requested temporary CODEX_HOME already exists; choose another test path.' }

$null = New-Item -ItemType Directory -Path $targetRoot
Protect-ManualTestDirectory -Path $targetRoot
[IO.File]::WriteAllText((Join-Path $targetRoot '.mycodexagent-hook-test'), 'MyCodexAgent isolated Hook test repository', [Text.UTF8Encoding]::new($false))
$null = New-Item -ItemType Directory -Path $homeRoot
[IO.File]::WriteAllText((Join-Path $homeRoot '.mycodexagent-codex-home'), 'MyCodexAgent isolated Codex home', [Text.UTF8Encoding]::new($false))
Protect-ManualTestDirectory -Path $homeRoot
$null = New-Item -ItemType Directory -Path (Join-Path $targetRoot '.codex')
$null = New-Item -ItemType Directory -Path (Join-Path $targetRoot 'scripts')
Copy-Item -LiteralPath (Join-Path $sourceRoot 'hooks/hooks.json') -Destination (Join-Path $targetRoot '.codex/hooks.json')
Copy-Item -LiteralPath (Join-Path $sourceRoot 'scripts/Invoke-StateHook.ps1') -Destination (Join-Path $targetRoot 'scripts/Invoke-StateHook.ps1')
Copy-Item -LiteralPath (Join-Path $sourceRoot 'scripts/StateStore.psm1') -Destination (Join-Path $targetRoot 'scripts/StateStore.psm1')
[IO.File]::WriteAllText((Join-Path $targetRoot '.gitignore'), ".codex/state/`r`n", [Text.UTF8Encoding]::new($false))

& git -C $targetRoot init --quiet
if ($LASTEXITCODE -ne 0) { throw 'Could not initialize the isolated Git repository.' }
& git -C $targetRoot add -- .codex/hooks.json .gitignore scripts/Invoke-StateHook.ps1 scripts/StateStore.psm1
if ($LASTEXITCODE -ne 0) { throw 'Could not stage isolated Hook test files.' }
& git -C $targetRoot -c user.name='MyCodexAgent isolated test' -c user.email='mycodexagent-test@example.invalid' -c commit.gpgsign=false commit --quiet -m 'Prepare isolated MyCodexAgent Hook test'
if ($LASTEXITCODE -ne 0) { throw 'Could not commit isolated Hook test files.' }

$escapedHomeRoot = $homeRoot.Replace("'", "''")
$escapedTargetRoot = $targetRoot.Replace("'", "''")
$escapedScriptPath = $PSScriptRoot.Replace("'", "''")
[pscustomobject]@{
    repository = $targetRoot
    codexHome = $homeRoot
    commit = (& git -C $targetRoot rev-parse HEAD).Trim()
    codexCommand = "`$env:CODEX_HOME = '$escapedHomeRoot'; codex --no-daemon --cd '$escapedTargetRoot'"
    cleanupCommand = "pwsh -NoProfile -File '$escapedScriptPath/Prepare-HookManualTest.ps1' -Cleanup -TestRoot '$escapedTargetRoot'"
} | ConvertTo-Json -Depth 4
