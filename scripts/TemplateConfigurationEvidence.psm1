Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot 'CommonTemplateVerification.psm1') -Force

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

    if ($RelativePath.Replace([char]92,[char]47) -cin @('templates/common/.editorconfig', 'templates/common/.gitattributes')) {
        $python = if ($env:MYCODEXAGENT_PYTHON) { $env:MYCODEXAGENT_PYTHON } else { 'python' }
        return Get-CommonTemplateVerification -RepositoryRoot $RepositoryRoot -RelativePath $RelativePath -ScratchRoot $ScratchRoot -Python $python
    }
    elseif ([IO.Path]::GetFileName($RelativePath) -ceq 'CMakePresets.json') {
        throw 'CMake presets require the compiled configure, build and test artifact.'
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
        throw '.NET SDK configuration requires the compiled restore, build and test artifact.'
    }
    elseif ($RelativePath.Replace('\','/') -in @('templates/state/currentTask.json','templates/state/review.json','templates/state/validation.json')) {
        $stateTemplate = Get-Content -LiteralPath $sourcePath -Raw -Encoding utf8 | ConvertFrom-Json -AsHashtable -ErrorAction Stop
        $required = switch ([IO.Path]::GetFileName($RelativePath)) {
            'currentTask.json' { @('branch','commit','remoteCommit','policyRevision','applicablePolicies','phase','tasks','nextAction') }
            'review.json' { @('commit','model','reasoningEffort','status','findings') }
            'validation.json' { @('commit','results','coverage','unverified') }
        }
        foreach ($key in $required) {
            if (-not $stateTemplate.Contains($key)) { throw "State template is missing a required field: $key" }
            $consumerAssertions++
        }
        if ($null -ne $stateTemplate.commit) { throw 'State template must not contain a real commit.' }
        if ($RelativePath -like '*/review.json' -and $stateTemplate.status -cne 'notRun') { throw 'Review template must begin with notRun status.' }
        $roundTrip = $stateTemplate | ConvertTo-Json -Depth 20 | ConvertFrom-Json -AsHashtable -ErrorAction Stop
        if ($roundTrip.Count -ne $stateTemplate.Count) { throw 'State template failed the JSON consumer round trip.' }
        $consumerAssertions++
        $tool = 'PowerShell JSON state consumer'
        $version = $PSVersionTable.PSVersion.ToString()
    }
    elseif ($RelativePath.Replace('\','/') -ceq 'templates/variables.json') {
        $catalog = Get-Content -LiteralPath $sourcePath -Raw -Encoding utf8 | ConvertFrom-Json -AsHashtable -ErrorAction Stop
        if ($catalog.schemaVersion -ne 1 -or $catalog.variables -isnot [array] -or $catalog.variables.Count -eq 0) { throw 'Variable catalog has an invalid schema.' }
        $values = @{}
        foreach ($variable in $catalog.variables) {
            if ($variable.name -notmatch '^[A-Za-z][A-Za-z0-9]*$' -or $values.ContainsKey([string]$variable.name) -or [string]::IsNullOrWhiteSpace([string]$variable.purpose)) { throw 'Variable catalog contains an invalid or duplicate entry.' }
            $values[[string]$variable.name] = 'fixture-value'
        }
        $fixture = Get-Content -LiteralPath (Join-Path $RepositoryRoot 'templates/languages/javaScript/package.json') -Raw -Encoding utf8
        $tokens = @([regex]::Matches($fixture, '@([A-Za-z][A-Za-z0-9]*)@'))
        if ($tokens.Count -eq 0) { throw 'Variable consumer fixture has no substitutions.' }
        foreach ($token in $tokens) {
            $name = $token.Groups[1].Value
            if (-not $values.ContainsKey($name)) { throw "Variable consumer cannot resolve: $name" }
            $fixture = $fixture.Replace($token.Value, $values[$name])
            $consumerAssertions++
        }
        $null = $fixture | ConvertFrom-Json -ErrorAction Stop
        $tool = 'PowerShell JSON template substitution consumer'
        $version = $PSVersionTable.PSVersion.ToString()
    }
    elseif ([IO.Path]::GetFileName($RelativePath) -ceq 'Pester.config.psd1') {
        $pester = Get-Module Pester -ListAvailable | Where-Object Version -eq ([version]'6.3.0') | Select-Object -First 1
        if (-not $pester) { throw 'Pester 6.3.0 is unavailable.' }
        $fixture = Join-Path $RepositoryRoot 'docs/verification/samples/frameworks/pester'
        $null = New-Item -ItemType Directory -Path $ScratchRoot -Force
        $project = Join-Path $ScratchRoot ('pester-config-' + [guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $project
        try {
            Copy-Item -LiteralPath $sourcePath -Destination (Join-Path $project 'Pester.config.psd1')
            foreach ($name in @('src','tests')) {
                $folder = Join-Path $fixture $name
                if (-not (Test-Path -LiteralPath $folder -PathType Container)) { throw "Pester fixture is missing: $name" }
                Copy-Item -LiteralPath $folder -Destination $project -Recurse
            }
            $runner = @(
                '$ErrorActionPreference = "Stop"'
                'Import-Module Pester -RequiredVersion 6.3.0 -ErrorAction Stop'
                '$data = Import-PowerShellDataFile -LiteralPath (Join-Path $PWD "Pester.config.psd1")'
                '$configuration = [PesterConfiguration]$data'
                'Invoke-Pester -Configuration $configuration'
            ) -join [Environment]::NewLine
            [IO.File]::WriteAllText((Join-Path $project 'run.ps1'), $runner, [Text.UTF8Encoding]::new($false))
            $pwsh = (Get-Command pwsh -ErrorAction Stop).Source
            $run = Invoke-ConfigurationConsumerProcess -Command $pwsh -Arguments @('-NoLogo','-NoProfile','-File','run.ps1') -WorkingDirectory $project
            if ($run.ExitCode -ne 0) { throw "Pester could not consume the configuration: $($run.Error) $($run.Output)" }
            $reportPath = Join-Path $project 'TestResults/pester.xml'
            if (-not (Test-Path -LiteralPath $reportPath -PathType Leaf)) { throw 'Pester did not produce its configured result report.' }
            $report = [xml][IO.File]::ReadAllText($reportPath)
            $cases = @($report.SelectNodes('//test-case'))
            if ($cases.Count -lt 1 -or $report.SelectNodes('//test-case[@success!="True" or @executed!="True"]').Count -gt 0 -or
                [int]$report.DocumentElement.GetAttribute('failures') -ne 0 -or [int]$report.DocumentElement.GetAttribute('errors') -ne 0) {
                throw 'Pester configuration produced incomplete or failed tests.'
            }
            $consumerAssertions = $cases.Count + 1
            $tool = 'Pester configuration consumer'
            $version = $pester.Version.ToString()
            $consumerObservations = [ordered]@{ testedPath=$RelativePath; testsPassed=$cases.Count; configuredResultWritten=$true }
        }
        finally { Remove-Item -LiteralPath $project -Recurse -Force }
    }
    elseif ([IO.Path]::GetFileName($RelativePath) -ceq 'PSScriptAnalyzerSettings.psd1') {
        $null = Get-Command Invoke-ScriptAnalyzer -ErrorAction Stop
        $null = New-Item -ItemType Directory -Path $ScratchRoot -Force
        $probe = Join-Path $ScratchRoot 'AliasProbe.ps1'
        [IO.File]::WriteAllText($probe, "gci .`n", [Text.UTF8Encoding]::new($false))
        $findings = @(Invoke-ScriptAnalyzer -Path $probe -Settings $sourcePath -ErrorAction Stop)
        if (@($findings | Where-Object RuleName -eq 'PSAvoidUsingCmdletAliases').Count -eq 0) { throw 'PSScriptAnalyzer did not apply the configured alias rule.' }
        $consumerAssertions = 1
        $tool = 'PSScriptAnalyzer settings consumer'
        $version = (Get-Module PSScriptAnalyzer -ListAvailable | Sort-Object Version -Descending | Select-Object -First 1).Version.ToString()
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
