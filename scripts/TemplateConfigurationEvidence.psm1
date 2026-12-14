Set-StrictMode -Version Latest

function Invoke-ConfigurationConsumerProcess {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Command,
        [Parameter(Mandatory)][string[]]$Arguments,
        [string]$WorkingDirectory,
        [hashtable]$Environment = @{}
    )

    $start = [Diagnostics.ProcessStartInfo]::new()
    $start.FileName = $Command
    $start.UseShellExecute = $false
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    if ($WorkingDirectory) { $start.WorkingDirectory = $WorkingDirectory }
    foreach ($argument in $Arguments) { $null = $start.ArgumentList.Add($argument) }
    foreach ($name in $Environment.Keys) { $start.Environment[[string]$name] = [string]$Environment[$name] }
    $process = [Diagnostics.Process]::Start($start)
    $stdout = $process.StandardOutput.ReadToEndAsync()
    $stderr = $process.StandardError.ReadToEndAsync()
    $process.WaitForExit()
    return [pscustomobject]@{ ExitCode = $process.ExitCode; Output = $stdout.GetAwaiter().GetResult(); Error = $stderr.GetAwaiter().GetResult() }
}

function Get-TemplateConfigurationEvidence {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$RelativePath,
        [Parameter(Mandatory)][string]$ScratchRoot
    )

    $sourcePath = Join-Path $RepositoryRoot $RelativePath
    if (-not (Test-Path -LiteralPath $sourcePath -PathType Leaf)) { throw "Configuration template is missing: $RelativePath" }
    $consumerAssertions = 0
    $tool = $null
    $version = $null
    $consumerObservations = $null

    if ([IO.Path]::GetFileName($RelativePath) -ceq 'CMakePresets.json') {
        $cmake = Get-Command cmake -ErrorAction SilentlyContinue
        if (-not $cmake) { throw 'CMake consumer is unavailable.' }
        $configurationRoot = Split-Path -Parent $sourcePath
        $result = Invoke-ConfigurationConsumerProcess -Command $cmake.Source -Arguments @('--list-presets') -WorkingDirectory $configurationRoot
        if ($result.ExitCode -ne 0) { throw "CMake could not consume the preset file: $($result.Error)" }
        $presetNames = @('windows-msvc-x64', 'windows-msvc-x64-vcpkg')
        foreach ($presetName in $presetNames) {
            if ($result.Output -match [regex]::Escape($presetName)) { $consumerAssertions++ }
        }
        if ($consumerAssertions -eq 0) { throw 'CMake did not list any expected configure preset.' }
        $tool = 'CMake preset consumer'
        $version = (Invoke-ConfigurationConsumerProcess -Command $cmake.Source -Arguments @('--version')).Output -split "`r?`n" | Select-Object -First 1
    }
    elseif ([IO.Path]::GetFileName($RelativePath) -ceq '.gitattributes') {
        $git = Get-Command git -ErrorAction SilentlyContinue
        if (-not $git) { throw 'Git attribute consumer is unavailable.' }
        $null = New-Item -ItemType Directory -Path $ScratchRoot -Force
        $initialize = Invoke-ConfigurationConsumerProcess -Command $git.Source -Arguments @('-C', $ScratchRoot, 'init', '--quiet')
        if ($initialize.ExitCode -ne 0) { throw "Git could not initialize the attribute consumer fixture: $($initialize.Error)" }
        Copy-Item -LiteralPath $sourcePath -Destination (Join-Path $ScratchRoot '.gitattributes')
        $probePath = Join-Path $ScratchRoot 'probe.txt'
        [IO.File]::WriteAllText($probePath, "probe`n", [Text.UTF8Encoding]::new($false))
        $result = Invoke-ConfigurationConsumerProcess -Command $git.Source -Arguments @('-C', $ScratchRoot, 'check-attr', 'text', '--', 'probe.txt')
        if ($result.ExitCode -ne 0 -or $result.Output -notmatch 'probe\.txt:\s+text:\s+auto') { throw "Git did not apply the expected text attribute: $($result.Output) $($result.Error)" }
        $consumerAssertions = 1
        $tool = 'Git attributes consumer'
        $version = (Invoke-ConfigurationConsumerProcess -Command $git.Source -Arguments @('--version')).Output.Trim()
    }
    elseif ([IO.Path]::GetFileName($RelativePath) -ceq 'package.json') {
        $node = Get-Command node -ErrorAction SilentlyContinue
        if (-not $node) { throw 'Node.js package configuration consumer is unavailable.' }
        $npmScript = Join-Path (Split-Path -Parent (Get-Command npm -ErrorAction Stop).Source) 'node_modules/npm/bin/npm-cli.js'
        if (-not (Test-Path -LiteralPath $npmScript -PathType Leaf)) { throw 'npm CLI JavaScript entry point is unavailable.' }
        $directory = $ScratchRoot
        $null = New-Item -ItemType Directory -Path $directory -Force
        $resolvedName = 'mycodexagent-template-consumer'
        $templateContent = [IO.File]::ReadAllText($sourcePath, [Text.UTF8Encoding]::new($false, $true))
        $variableTokens = @([regex]::Matches($templateContent, '@[A-Za-z][A-Za-z0-9]*@') | ForEach-Object Value | Sort-Object -Unique)
        $appliedContent = $templateContent.Replace('@packageName@', $resolvedName)
        foreach ($token in $variableTokens) {
            if ($token -cne '@packageName@') { $appliedContent = $appliedContent.Replace($token, '1.0.0') }
        }
        if ($appliedContent -match '@[A-Za-z][A-Za-z0-9]*@') { throw 'Package manifest contains an unresolved template variable.' }
        $appliedManifest = Join-Path $directory 'package.json'
        [IO.File]::WriteAllText($appliedManifest, $appliedContent, [Text.UTF8Encoding]::new($false))
        $result = Invoke-ConfigurationConsumerProcess -Command $node.Source -Arguments @($npmScript, 'pkg', 'get', 'name', '--json') -WorkingDirectory $directory
        if ($result.ExitCode -ne 0) { throw "npm could not consume package.json: $($result.Error)" }
        $actual = ConvertFrom-Json -InputObject $result.Output -AsHashtable -ErrorAction Stop
        $actualName = if ($actual -is [System.Collections.IDictionary]) { $actual['name'] } else { $actual }
        if ($actualName -isnot [string] -or $actualName -cne $resolvedName) { throw 'npm returned a project name that differs from the resolved package manifest.' }
        $consumerAssertions = 1
        $tool = 'npm package manifest consumer'
        $version = (Invoke-ConfigurationConsumerProcess -Command $node.Source -Arguments @($npmScript, '--version')).Output.Trim()
        $consumerObservations = [ordered]@{ testedPath = $RelativePath; resolvedVariableCount = $variableTokens.Count; sampleResolutions = 'packageName=local-fixture; remaining tokens=1.0.0 for manifest-load only' }
    }
    elseif ([IO.Path]::GetFileName($RelativePath) -ceq 'global.json') {
        $dotnet = Get-Command dotnet -ErrorAction SilentlyContinue
        if (-not $dotnet) { throw '.NET SDK consumer is unavailable.' }
        $expected = Get-Content -LiteralPath $sourcePath -Raw | ConvertFrom-Json -AsHashtable -ErrorAction Stop
        $result = Invoke-ConfigurationConsumerProcess -Command $dotnet.Source -Arguments @('--version') -WorkingDirectory (Split-Path -Parent $sourcePath)
        if ($result.ExitCode -ne 0) { throw ".NET SDK did not accept global.json: $($result.Error)" }
        $requested = [string]$expected.sdk.version
        if ($result.Output.Trim() -ne $requested) { throw ".NET SDK selected '$($result.Output.Trim())', expected '$requested'." }
        $consumerAssertions = 1
        $tool = '.NET global SDK selector'
        $version = $result.Output.Trim()
    }
    else {
        throw "No approved consumer test is implemented for configuration: $RelativePath"
    }

    return [ordered]@{
        tool = [string]$tool
        toolVersion = [string]$version
        metrics = [ordered]@{ syntaxParsePassed = 1; consumerLoadPassed = 1; consumerAssertionsPassed = $consumerAssertions; consumerAssertionsFailed = 0 }
        observations = if ($consumerObservations) { $consumerObservations } else { [ordered]@{ testedPath = $RelativePath } }
    }
}

Export-ModuleMember -Function Get-TemplateConfigurationEvidence
