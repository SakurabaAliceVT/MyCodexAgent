[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$repositoryRoot = (Resolve-Path (Join-Path $PSScriptRoot '../../../..')).Path
$temporaryRoot = Join-Path ([IO.Path]::GetTempPath()) ('MyCodexAgent-IgnoreSample-' + [guid]::NewGuid().ToString('N'))

function Assert-GitIgnoreState {
    param([string]$Repository, [string]$RelativePath, [bool]$ExpectedIgnored)

    & git -C $Repository check-ignore --no-index --quiet -- $RelativePath
    if ($LASTEXITCODE -notin @(0, 1)) { throw "Git check-ignore failed with exit code $LASTEXITCODE." }
    $wasIgnored = $LASTEXITCODE -eq 0
    if ($wasIgnored -ne $ExpectedIgnored) {
        throw "Ignore behavior mismatch for '$RelativePath'; expected ignored=$ExpectedIgnored, actual=$wasIgnored."
    }
}

function New-FixtureRepository {
    [CmdletBinding(SupportsShouldProcess)]
    param([string]$Name, [string]$FragmentPath, [string[]]$IgnoredPaths, [string[]]$TrackedPaths)

    $destination = Join-Path $temporaryRoot $Name
    if (-not $PSCmdlet.ShouldProcess($destination, 'Create isolated validation fixture repository')) { return }
    $null = New-Item -Path $destination -ItemType Directory -Force
    Copy-Item -LiteralPath $FragmentPath -Destination (Join-Path $destination '.gitignore')
    & git -C $destination init --quiet
    if ($LASTEXITCODE -ne 0) { throw "Unable to initialize isolated fixture repository '$Name'." }
    foreach ($relative in @($IgnoredPaths) + @($TrackedPaths)) {
        $file = Join-Path $destination $relative
        $null = New-Item -Path (Split-Path -Parent $file) -ItemType Directory -Force
        [IO.File]::WriteAllText($file, 'verification fixture', [Text.UTF8Encoding]::new($false))
    }
    foreach ($relative in $IgnoredPaths) { Assert-GitIgnoreState -Repository $destination -RelativePath $relative -ExpectedIgnored $true }
    foreach ($relative in $TrackedPaths) { Assert-GitIgnoreState -Repository $destination -RelativePath $relative -ExpectedIgnored $false }
    return $destination
}

try {
    $null = New-Item -Path $temporaryRoot -ItemType Directory -Force
    $null = New-FixtureRepository -Name 'unity' -FragmentPath (Join-Path $repositoryRoot 'templates/frameworks/unity/gitignore.fragment') -IgnoredPaths @('Library/Editor.log', 'Temp/UnityLockfile', 'Obj/Assembly-CSharp.dll', 'Builds/sample.exe', 'Logs/editor.log', 'UserSettings/EditorUserSettings.asset', 'Assembly-CSharp.csproj', 'Assembly-CSharp-Editor.csproj') -TrackedPaths @('Assets/Sample.cs.meta', 'Packages/manifest.json', 'ProjectSettings/ProjectSettings.asset', 'Example.csproj', 'Example.sln', 'Tools/Assembly-CSharp.csproj', 'Tools/Custom.sln')
    $null = New-FixtureRepository -Name 'minecraft' -FragmentPath (Join-Path $repositoryRoot 'templates/frameworks/minecraftMod/gitignore.fragment') -IgnoredPaths @('.gradle/caches/sample.bin', 'build/libs/sample.jar', 'run/config/sample.json', 'runs/client/options.txt') -TrackedPaths @('gradlew', 'gradle/wrapper/gradle-wrapper.jar', 'gradle/wrapper/gradle-wrapper.properties', 'src/main/java/example/Mod.java')
    Write-Output 'Unity and Minecraft MOD ignore fragments passed positive and preservation checks.'
}
finally {
    if (Test-Path -LiteralPath $temporaryRoot) { Remove-Item -LiteralPath $temporaryRoot -Recurse -Force }
}
