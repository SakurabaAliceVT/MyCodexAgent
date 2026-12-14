[CmdletBinding()]
param(
    [Parameter()][string]$RepositoryRoot = (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)),
    [Parameter()][string]$TestRoot,
    [Parameter()][switch]$Cleanup
)

$ErrorActionPreference = 'Stop'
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
if (Test-Path -LiteralPath $targetRoot) { throw 'The requested Hook test repository already exists; choose a new temporary path.' }
$homeRoot = $targetRoot + '-CODEX_HOME'
if (Test-Path -LiteralPath $homeRoot) { throw 'The requested temporary CODEX_HOME already exists; choose another test path.' }

$null = New-Item -ItemType Directory -Path (Join-Path $targetRoot '.codex') -Force
$null = New-Item -ItemType Directory -Path (Join-Path $targetRoot 'scripts') -Force
$null = New-Item -ItemType Directory -Path $homeRoot -Force
Copy-Item -LiteralPath (Join-Path $sourceRoot 'hooks/hooks.json') -Destination (Join-Path $targetRoot '.codex/hooks.json')
Copy-Item -LiteralPath (Join-Path $sourceRoot 'scripts/Invoke-StateHook.ps1') -Destination (Join-Path $targetRoot 'scripts/Invoke-StateHook.ps1')
Copy-Item -LiteralPath (Join-Path $sourceRoot 'scripts/StateStore.psm1') -Destination (Join-Path $targetRoot 'scripts/StateStore.psm1')
[IO.File]::WriteAllText((Join-Path $targetRoot '.gitignore'), ".codex/state/`r`n", [Text.UTF8Encoding]::new($false))
[IO.File]::WriteAllText((Join-Path $targetRoot '.mycodexagent-hook-test'), 'MyCodexAgent isolated Hook test repository', [Text.UTF8Encoding]::new($false))
[IO.File]::WriteAllText((Join-Path $homeRoot '.mycodexagent-codex-home'), 'MyCodexAgent isolated Codex home', [Text.UTF8Encoding]::new($false))

& git -C $targetRoot init --quiet
if ($LASTEXITCODE -ne 0) { throw 'Could not initialize the isolated Git repository.' }
& git -C $targetRoot add -- .codex/hooks.json .gitignore scripts/Invoke-StateHook.ps1 scripts/StateStore.psm1
if ($LASTEXITCODE -ne 0) { throw 'Could not stage isolated Hook test files.' }
& git -C $targetRoot -c user.name='MyCodexAgent isolated test' -c user.email='mycodexagent-test@example.invalid' -c commit.gpgsign=false commit --quiet -m 'Prepare isolated MyCodexAgent Hook test'
if ($LASTEXITCODE -ne 0) { throw 'Could not commit isolated Hook test files.' }

[pscustomobject]@{
    repository = $targetRoot
    codexHome = $homeRoot
    commit = (& git -C $targetRoot rev-parse HEAD).Trim()
    codexCommand = "`$env:CODEX_HOME = '$homeRoot'; codex --no-daemon --cd '$targetRoot'"
    cleanupCommand = "pwsh -NoProfile -File '$($PSScriptRoot)/Prepare-HookManualTest.ps1' -Cleanup -TestRoot '$targetRoot'"
} | ConvertTo-Json -Depth 4
