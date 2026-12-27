Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot 'CommonTemplateVerification.psm1') -Force
Import-Module (Join-Path $PSScriptRoot 'GoLintTemplateVerification.psm1') -Force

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

    if ($RelativePath.Replace([char]92,[char]47) -cin @('templates/common/.editorconfig', 'templates/common/.gitattributes', 'templates/languages/powerShell/editorconfig.fragment', 'templates/languages/shellScript/editorconfig.fragment', 'templates/languages/cSharp/editorconfig.fragment', 'templates/languages/kotlin/editorconfig.fragment', 'docs/verification/samples/languages/cSharp/.editorconfig', 'docs/verification/samples/languages/kotlin/.editorconfig')) {
        $python = if ($env:MYCODEXAGENT_PYTHON) { $env:MYCODEXAGENT_PYTHON } else { 'python' }
        return Get-CommonTemplateVerification -RepositoryRoot $RepositoryRoot -RelativePath $RelativePath -ScratchRoot $ScratchRoot -Python $python
    }
    elseif ($RelativePath.Replace('\','/') -ceq 'templates/languages/go/.golangci.yml') {
        return Get-GoLintTemplateVerification -RepositoryRoot $RepositoryRoot -RelativePath $RelativePath -ScratchRoot $ScratchRoot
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
    elseif ($RelativePath.Replace('\','/') -cin @('templates/languages/cpp/.clang-format','templates/languages/cpp/.clang-tidy')) {
        $format = [IO.Path]::GetFileName($RelativePath) -ceq '.clang-format'
        $toolName = if ($format) { 'clang-format' } else { 'clang-tidy' }
        $command = Get-Command $toolName -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($command) { $executable = $command.Source }
        else {
            $locator = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
            $installation = (& $locator -latest -products '*' -version '[17.0,19.0)' -property installationPath).Trim()
            $executable = Join-Path $installation "VC/Tools/Llvm/x64/bin/$toolName.exe"
        }
        if (-not (Test-Path -LiteralPath $executable -PathType Leaf)) { throw "$toolName consumer is unavailable." }
        $null = New-Item -ItemType Directory -Path $ScratchRoot -Force
        $project = Join-Path $ScratchRoot ('clang-' + [guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $project
        try {
            Copy-Item -LiteralPath $sourcePath -Destination (Join-Path $project ([IO.Path]::GetFileName($RelativePath)))
            $probe = Join-Path $project 'probe.cpp'
            $utf8 = [Text.UTF8Encoding]::new($false)
            if ($format) {
                $style = Invoke-ConfigurationConsumerProcess -Command $executable -Arguments @('--style=file','--dump-config','--assume-filename=probe.cpp') -WorkingDirectory $project
                $requiredStyle = @{
                    IndentWidth='4'; TabWidth='4'; UseTab='Never'; BreakBeforeBraces='Attach'
                    ColumnLimit='120'; PointerAlignment='Left'; ReferenceAlignment='Left'
                    DerivePointerAlignment='false'; NamespaceIndentation='All'; IndentCaseLabels='true'
                    AllowShortIfStatementsOnASingleLine='Never'; AllowShortLoopsOnASingleLine='false'
                    AllowShortBlocksOnASingleLine='Never'; AllowShortFunctionsOnASingleLine='None'; LineEnding='CRLF'
                }
                if ($style.ExitCode -ne 0) { throw "clang-format did not load the supplied style: $($style.Error)" }
                foreach ($key in $requiredStyle.Keys) {
                    $pattern = '(?m)^' + [regex]::Escape($key) + ':\s*' + [regex]::Escape($requiredStyle[$key]) + '\s*\r?$'
                    if ($style.Output -notmatch $pattern) {
                        # LLVM 23 represents this option as a mapping.
                        if ($key -eq 'AllowShortFunctionsOnASingleLine' -and
                            $style.Output -match '(?m)^AllowShortFunctionsOnASingleLine:\s*\r?\n  Empty:\s*false\s*\r?\n  Inline:\s*false\s*\r?\n  Other:\s*false\s*\r?$') { continue }
                        throw "clang-format effective style differs for $key."
                    }
                }
                [IO.File]::WriteAllText($probe, "int main(){if(true)return 0;return 1;}`n", $utf8)
                $run = Invoke-ConfigurationConsumerProcess -Command $executable -Arguments @('--style=file','probe.cpp') -WorkingDirectory $project
                if ($run.ExitCode -ne 0 -or $run.Output -notmatch 'if \(true\) \{' -or $run.Output -notmatch '    if') { throw "clang-format did not apply the supplied style: $($run.Error) $($run.Output)" }
                $consumerAssertions = 2
            }
            else {
                [IO.File]::WriteAllText($probe, "class bad_name {};`n", $utf8)
                $verify = Invoke-ConfigurationConsumerProcess -Command $executable -Arguments @('--config-file=.clang-tidy','--verify-config') -WorkingDirectory $project
                $checks = Invoke-ConfigurationConsumerProcess -Command $executable -Arguments @('--config-file=.clang-tidy','--list-checks') -WorkingDirectory $project
                if ($checks.ExitCode -ne 0 -or $checks.Output -notmatch '(?m)^\s*concurrency-[a-z]') {
                    throw 'clang-tidy did not apply the concurrency checks.'
                }
                $run = Invoke-ConfigurationConsumerProcess -Command $executable -Arguments @('--config-file=.clang-tidy','probe.cpp','--','-std=c++20') -WorkingDirectory $project
                if ($verify.ExitCode -ne 0 -or $run.ExitCode -ne 0 -or ($run.Output + $run.Error) -notmatch 'readability-identifier-naming') { throw "clang-tidy did not apply the naming rule: $($verify.Error) $($run.Error) $($run.Output)" }
                $consumerAssertions = 2
            }
            $tool = "$toolName configuration consumer"
            $version = (Invoke-ConfigurationConsumerProcess -Command $executable -Arguments @('--version') -WorkingDirectory $project).Output.Trim().Replace("`r", '').Replace("`n", ' ')
            $consumerObservations = [ordered]@{ testedPath=$RelativePath; configuredProbePassed=$true }
        }
        finally { Remove-Item -LiteralPath $project -Recurse -Force }
    }
    elseif ($RelativePath.Replace('\','/') -ceq 'templates/languages/cpp/vcpkg.json') {
        $vcpkg = if ($env:VCPKG_INSTALLATION_ROOT) { Join-Path $env:VCPKG_INSTALLATION_ROOT 'vcpkg.exe' } else { (Get-Command vcpkg -CommandType Application -ErrorAction Stop).Source }
        if (-not (Test-Path -LiteralPath $vcpkg -PathType Leaf)) { throw 'vcpkg consumer is unavailable.' }
        $null = New-Item -ItemType Directory -Path $ScratchRoot -Force
        $project = Join-Path $ScratchRoot ('vcpkg-' + [guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $project
        try {
            # The baseline is the example commit in the official vcpkg manifest documentation.
            $content = [IO.File]::ReadAllText($sourcePath).Replace('@projectName@','sample').Replace('@projectVersion@','1.0.0').Replace('@vcpkgBaseline@','7476f0d4e77d3333fbb249657df8251c28c4faae')
            $manifest = $content | ConvertFrom-Json -AsHashtable -ErrorAction Stop
            if ($manifest.name -cne 'sample' -or $manifest.'builtin-baseline' -notmatch '^[0-9a-f]{40}$' -or $manifest.dependencies -isnot [array]) { throw 'Invalid resolved vcpkg manifest.' }
            $manifestPath = Join-Path $project 'vcpkg.json'
            [IO.File]::WriteAllText($manifestPath, $content, [Text.UTF8Encoding]::new($false))
            $arguments = @('install','--dry-run','--disable-metrics','--no-downloads', ('--x-install-root=' + (Join-Path $project 'installed')))
            $run = Invoke-ConfigurationConsumerProcess -Command $vcpkg -Arguments $arguments -WorkingDirectory $project
            if ($run.ExitCode -ne 0) { throw "vcpkg could not consume the manifest: $($run.Error) $($run.Output)" }
            [IO.File]::WriteAllText($manifestPath, $content.Replace('"sample"','"Invalid Name!"'), [Text.UTF8Encoding]::new($false))
            $negative = Invoke-ConfigurationConsumerProcess -Command $vcpkg -Arguments $arguments -WorkingDirectory $project
            if ($negative.ExitCode -eq 0) { throw 'vcpkg accepted an invalid manifest name.' }
            $consumerAssertions = 2
            $tool = 'vcpkg manifest consumer'
            $version = (Invoke-ConfigurationConsumerProcess -Command $vcpkg -Arguments @('version','--disable-metrics') -WorkingDirectory $project).Output.Trim().Split([char]10)[0].Trim()
            $consumerObservations = [ordered]@{ testedPath=$RelativePath; mode='install --dry-run'; invalidManifestRejected=$true; baseline=$manifest.'builtin-baseline' }
        }
        finally { Remove-Item -LiteralPath $project -Recurse -Force }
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
        $null = $stateTemplate | ConvertTo-Json -Depth 20 | ConvertFrom-Json -AsHashtable -ErrorAction Stop
        $consumerAssertions++
        $tool = 'PowerShell JSON state consumer'
        $version = $PSVersionTable.PSVersion.ToString()
    }
    elseif ($RelativePath.Replace('\','/') -ceq 'templates/variables.json') {
        $catalog = Get-Content -LiteralPath $sourcePath -Raw -Encoding utf8 | ConvertFrom-Json -AsHashtable -ErrorAction Stop
        if ((($catalog.schemaVersion -isnot [int] -and $catalog.schemaVersion -isnot [long]) -or $catalog.schemaVersion -ne 1) -or $catalog.variables -isnot [array] -or $catalog.variables.Count -eq 0) { throw 'Variable catalog has an invalid schema.' }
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
