Set-StrictMode -Version Latest

function Test-CompiledArgv {
    param($Arguments, [string]$Expected = '')
    if ($Arguments -isnot [array] -or $Arguments.Count -eq 0) { return $false }
    foreach ($argument in $Arguments) { if ($argument -isnot [string] -or $argument.Contains([char]0)) { return $false } }
    if ($Expected -ceq '') { return $true }
    return (($Arguments -join [char]0) -ceq (($Expected -split ' ') -join [char]0))
}


function Get-CompiledConsumerCoverage {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Tool, [string]$SourceFile)
    $xml = [xml](Get-Content -LiteralPath $Path -Raw -Encoding utf8)
    $root = $xml.DocumentElement
    $counts = @{}
    if ($Tool -eq 'dotnet') {
        if ($root.LocalName -ne 'coverage') { throw 'Invalid Coverlet coverage root.' }
        foreach ($pair in @(@('Lines','lines'), @('Branches','branches'))) {
            $covered = $root.GetAttribute("$($pair[1])-covered")
            $total = $root.GetAttribute("$($pair[1])-valid")
            if ($covered -notmatch '^\d+$' -or $total -notmatch '^\d+$') { throw 'Invalid Coverlet coverage counters.' }
            $counts["coverage$($pair[0])Covered"] = [long]$covered
            $counts["coverage$($pair[0])Total"] = [long]$total
        }
        $methods = @($root.SelectNodes('.//class/methods/method'))
        $coveredMethods = @($methods | Where-Object { @($_.SelectNodes('./lines/line') | Where-Object { $_.GetAttribute('hits') -match '^[1-9]\d*$' }).Count -gt 0 }).Count
        $counts.coverageMethodsCovered = $coveredMethods
        $counts.coverageMethodsTotal = $methods.Count
    }
    else {
        if ($root.LocalName -ne 'report') { throw 'Invalid JaCoCo coverage root.' }
        if ($SourceFile) {
            $sources = @($root.SelectNodes('./package[@name="org/mycodexagent/verification"]/sourcefile') |
                    Where-Object { $_.GetAttribute('name') -ceq $SourceFile })
            if ($sources.Count -ne 1) { throw 'Missing or duplicate JaCoCo source coverage.' }
            $root = $sources[0]
        }
        foreach ($kind in @('Instructions','Lines','Branches','Methods')) {
            $type = switch ($kind) { 'Instructions' { 'INSTRUCTION' } 'Lines' { 'LINE' } 'Branches' { 'BRANCH' } 'Methods' { 'METHOD' } }
            $nodes = @($root.SelectNodes("./counter[@type='$type']"))
            if ($nodes.Count -gt 1) { throw "Duplicate JaCoCo $type counter." }
            $covered = 0L; $missed = 0L
            if ($nodes.Count -eq 1) {
                if ($nodes[0].GetAttribute('covered') -notmatch '^\d+$' -or $nodes[0].GetAttribute('missed') -notmatch '^\d+$') { throw "Invalid JaCoCo $type counter." }
                $covered = [long]$nodes[0].GetAttribute('covered')
                $missed = [long]$nodes[0].GetAttribute('missed')
            }
            $counts["coverage${kind}Covered"] = $covered
            $counts["coverage${kind}Total"] = $covered + $missed
        }
    }
    foreach ($kind in @('Lines','Branches','Methods')) {
        if ($counts["coverage${kind}Covered"] -gt $counts["coverage${kind}Total"]) { throw "Invalid $kind coverage ratio." }
    }
    return $counts
}

function Get-CompiledFixtureMetric {
    param([string]$Path, [string]$Language, [array]$Commands, [array]$TestReports, [array]$RawReports, [string]$Directory)
    $root = Split-Path -Parent $PSScriptRoot
    $file = Join-Path $root $Path
    $text = Get-Content -LiteralPath $file -Raw -Encoding utf8
    if ($Language -eq 'cSharp' -and $Path -ceq 'docs/verification/samples/languages/cSharp/Program.cs') {
        $controls = @($RawReports | Where-Object path -CEQ 'csharp-fixture-control.json')
        if ($controls.Count -ne 1) { throw 'Missing .NET fixture control.' }
        $control = Get-Content -LiteralPath (Join-Path $Directory $controls[0].path) -Raw -Encoding utf8 | ConvertFrom-Json -AsHashtable
        $original = [Text.Encoding]::UTF8.GetString([IO.File]::ReadAllBytes($file)).Replace("`r`n", "`n")
        $sourceHash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($original))).ToLowerInvariant()
        $alteredHash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($original.Replace('!= 42','!= 43')))).ToLowerInvariant()
        if ($control -isnot [System.Collections.IDictionary] -or $control['path'] -isnot [string] -or $control['sha256'] -isnot [string] -or $control['alteredSha256'] -isnot [string] -or $control.path -cne $Path -or $control.sha256 -cne $sourceHash -or $control.alteredSha256 -cne $alteredHash -or
            (($control['positiveExitCode'] -isnot [int] -and $control['positiveExitCode'] -isnot [long]) -or $control['positiveExitCode'] -ne 0) -or $control['positiveOutput'] -isnot [string] -or $control.positiveOutput -cne 'CSharp consumer assertion passed.' -or
            (($control['negativeBuildExitCode'] -isnot [int] -and $control['negativeBuildExitCode'] -isnot [long]) -or $control['negativeBuildExitCode'] -ne 0) -or (($control['negativeExitCode'] -isnot [int] -and $control['negativeExitCode'] -isnot [long]) -or $control['negativeExitCode'] -ne 1) -or
            -not (Test-CompiledArgv $control.negativeArguments 'dotnet run --no-build --project SampleApp/VerificationSample.csproj')) { throw 'Invalid .NET fixture control.' }
        if (@($Commands | Where-Object { (Test-CompiledArgv $_ 'dotnet run --project SampleApp/VerificationSample.csproj') }).Count -ne 1 -or
            $text -notmatch 'if\s*\(Add\(20,\s*22\)\s*!=\s*42\)' -or $text -notmatch 'return\s+1;' -or $text -notmatch 'return\s+0;') { throw 'Missing .NET fixture execution or assertion.' }
        $assertions = 1
    }
    elseif ($Language -in @('java','kotlin') -and $Path -ceq "docs/verification/samples/languages/$Language/src/test/$Language/org/mycodexagent/verification/VerificationSampleTest.$(if ($Language -eq 'java') { 'java' } else { 'kt' })") {
        $method = if ($Language -eq 'java') { 'addsTwoIntegers' } else { 'additionAssertion' }
        if ($text -notmatch '@Test\b' -or $text -notmatch "\b$method\s*\(" -or $text -notmatch 'assertEquals\(42,\s*VerificationSample\.add\(20,\s*22\)\)' -or
            $text -notmatch 'assertEquals\(22,\s*VerificationSample\.add\(0,\s*22\)\)') { throw 'Missing JVM fixture assertions.' }
        $matchCount = 0
        foreach ($report in $TestReports) {
            $xml = [xml](Get-Content -LiteralPath (Join-Path $Directory $report.path) -Raw -Encoding utf8)
            foreach ($case in $xml.SelectNodes('//testcase')) {
                if ($case.GetAttribute('classname') -ceq 'org.mycodexagent.verification.VerificationSampleTest' -and
                    $case.GetAttribute('name') -match "^$method(?:\(\))?$" -and $case.SelectNodes('./failure|./error|./skipped').Count -eq 0) { $matchCount++ }
            }
        }
        if ($matchCount -ne 1) { throw 'Missing or duplicate executed JVM fixture test.' }
        $assertions = 2
    }
    else { throw 'Unsupported compiled fixture source.' }
    return @{ consumerLoaded=1; consumerAssertionsPassed=$assertions; consumerAssertionsFailed=0 }
}

function Get-NativeConsumerCoverage {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$SourceFile)
    $xml = [xml](Get-Content -LiteralPath $Path -Raw -Encoding utf8)
    $classes = @($xml.SelectNodes('/coverage/packages/package/classes/class') | Where-Object {
        $_.GetAttribute('filename').Replace('\','/').EndsWith("/tests/$SourceFile", [StringComparison]::OrdinalIgnoreCase)
    })
    if ($classes.Count -ne 1) { throw 'Missing or duplicate native test source coverage.' }
    $lines = @($classes[0].SelectNodes('./lines/line'))
    $methods = @($classes[0].SelectNodes('./methods/method'))
    $coveredLines = @($lines | Where-Object { $_.GetAttribute('hits') -match '^[1-9]\d*$' }).Count
    $coveredMethods = @($methods | Where-Object {
        @($_.SelectNodes('./lines/line') | Where-Object { $_.GetAttribute('hits') -match '^[1-9]\d*$' }).Count -gt 0
    }).Count
    if ($lines.Count -lt 1 -or $coveredLines -ne $lines.Count -or $methods.Count -lt 1 -or $coveredMethods -ne $methods.Count) {
        throw 'Incomplete native test source coverage.'
    }
    return @{ coverageLinesCovered=$coveredLines; coverageLinesTotal=$lines.Count
        coverageMethodsCovered=$coveredMethods; coverageMethodsTotal=$methods.Count }
}

function Get-CMakeSourceCoverage {
    param([string]$SourcePath, [string]$TracePath, $Report)
    $file = [IO.Path]::GetFullPath($SourcePath, (Split-Path -Parent $PSScriptRoot))
    $bytes = [IO.File]::ReadAllBytes($file)
    $text = [Text.Encoding]::UTF8.GetString($bytes).Replace("`r`n", "`n")
    $hash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($text))).ToLowerInvariant()
    $inventory = @{}
    $lines = $text -split "`n"
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        if ([string]::IsNullOrWhiteSpace($line) -or $line.TrimStart().StartsWith('#')) { continue }
        if ($line -notmatch '^\s*(cmake_minimum_required|project|set|add_library|target_compile_options)\([^()]*\)\s*$') { throw 'Unsupported CMake source command inventory.' }
        $inventory[[string]($i + 1)] = $Matches[1].ToLowerInvariant()
    }
    if ($Report -isnot [System.Collections.IDictionary] -or $Report['stagedSource'] -isnot [string] -or
        $Report.stagedSource -notmatch '^(?:[A-Za-z]:/|/)(?!.*(?:^|/)\.\.?/).+/CMakeLists\.txt$') { throw 'Invalid CMake staged source identity.' }
    $stagedSource = $Report.stagedSource.Replace('\','/')
    $trace = @(Get-Content -LiteralPath $TracePath -Encoding utf8 | ForEach-Object { $_ | ConvertFrom-Json -AsHashtable })
    $executed = @{}
    foreach ($entry in $trace) {
        if (-not $entry.Contains('cmd')) { continue }
        if ($entry.file -isnot [string]) { throw 'Unexpected CMake trace source.' }
        $comparison = if ($stagedSource -match '^[A-Za-z]:/') { [StringComparison]::OrdinalIgnoreCase } else { [StringComparison]::Ordinal }
        if (-not $entry.file.Replace('\','/').Equals($stagedSource, $comparison)) { throw 'Unexpected CMake trace source.' }
        $key = [string]$entry.line
        if ($inventory.ContainsKey($key) -and $inventory[$key] -ceq ([string]$entry.cmd).ToLowerInvariant()) { $executed[$key] = $true }
    }
    foreach ($field in @('statementsCovered','statementsTotal')) { if ($Report[$field] -isnot [int] -and $Report[$field] -isnot [long]) { throw 'Invalid CMake source coverage counter.' } }
    if ($Report -isnot [System.Collections.IDictionary] -or $Report['path'] -isnot [string] -or $Report['sha256'] -isnot [string]) { throw 'Invalid CMake source identity.' }
    if ($Report.path -cne $SourcePath -or $Report.sha256 -cne $hash -or $inventory.Count -eq 0 -or
        $executed.Count -ne $inventory.Count -or $Report.statementsCovered -ne $executed.Count -or
        $Report.statementsTotal -ne $inventory.Count) { throw 'Incomplete CMake source command coverage.' }
    return @{ coverageStatementsCovered=$executed.Count; coverageStatementsTotal=$inventory.Count }
}

function Get-CompiledConfigurationMetric {
    param([string]$Path, [string]$Language, [string]$Tool, [array]$Probes, [bool]$MavenMirror = $false, [bool]$GradleMirror = $false)
    $name = [IO.Path]::GetFileName($Path)
    $command = $null
    $staged = $name
    if ($Language -in @('c','cpp') -and $Tool -eq 'cmake' -and $name -eq 'CMakeLists.txt') {
        $command = 'cmake --preset windows-msvc-x64 -DCMAKE_EXE_LINKER_FLAGS=/PROFILE'
    }
    elseif ($Language -eq 'cSharp' -and $Tool -eq 'dotnet') {
        $command = switch ($name) {
            'Directory.Build.props' { 'dotnet msbuild Tests/Sample.Tests.csproj -getProperty:Nullable,ImplicitUsings,Deterministic,EnableNETAnalyzers,AnalysisLevel,AllowUnsafeBlocks,TreatWarningsAsErrors' }
            'Directory.Build.targets' { 'dotnet msbuild Tests/Sample.Tests.csproj -getProperty:CollectCoverage,CoverletOutputFormat,Threshold,ThresholdType,ThresholdStat' }
            'global.json' { 'dotnet --version' }
            'VerificationSample.csproj' { 'dotnet msbuild SampleApp/VerificationSample.csproj -getProperty:TargetFramework' }
        }
        if ($name -eq 'VerificationSample.csproj') { $staged = 'SampleApp/VerificationSample.csproj' }
    }
    elseif ($Language -in @('java','kotlin')) {
        if ($Tool -eq 'gradle') {
            $command = switch ($name) {
                'build.gradle.kts' { 'gradle --no-daemon help' }
                'gradle.properties' { 'gradle --no-daemon help' }
                'checkstyle.xml' { 'gradle --no-daemon checkstyleMain' }
                'detekt.yml' { 'gradle --no-daemon detekt' }
            }
        }
        elseif ($Tool -eq 'maven') {
            $command = switch ($name) {
                'pom.xml' { 'mvn -B validate' }
                'checkstyle.xml' { 'mvn -B checkstyle:check' }
            }
        }
        if ($name -eq 'checkstyle.xml') { $staged = 'config/checkstyle/checkstyle.xml' }
    }
    if (-not $command) { return $null }
    if ($Tool -eq 'maven' -and $MavenMirror) { $command = $command.Replace('mvn -B ', 'mvn -B -s isolated-maven-settings.xml ') }
    if ($Tool -eq 'gradle' -and $GradleMirror) { $command = $command.Replace('gradle --no-daemon ', 'gradle --no-daemon --init-script isolated-gradle-mirror.init.gradle ') }
    $probeMatches = @($Probes | Where-Object { $_.path -ceq $Path })
    if ($probeMatches.Count -ne 1) { throw "Missing or duplicate compiled configuration probe: $Path" }
    $probe = $probeMatches[0]
    $bytes = [IO.File]::ReadAllBytes((Join-Path (Split-Path -Parent $PSScriptRoot) $Path))
    $normalized = [Text.Encoding]::UTF8.GetBytes([Text.Encoding]::UTF8.GetString($bytes).Replace("`r`n", "`n"))
    $hash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($normalized)).ToLowerInvariant()
    if ($probe -isnot [System.Collections.IDictionary] -or $probe['path'] -isnot [string] -or $probe['sha256'] -isnot [string] -or $probe['stagedPath'] -isnot [string] -or $probe.sha256 -cne $hash -or $probe.stagedPath -cne $staged -or -not (Test-CompiledArgv $probe.arguments $command) -or
        $null -eq $probe['positiveExitCode'] -or (($probe['positiveExitCode'] -isnot [int] -and $probe['positiveExitCode'] -isnot [long]) -or $probe['positiveExitCode'] -ne 0) -or
        $null -eq $probe['negativeExitCode'] -or (($probe['negativeExitCode'] -isnot [int] -and $probe['negativeExitCode'] -isnot [long]) -or $probe['negativeExitCode'] -eq 0) -or
        [string]::IsNullOrWhiteSpace([string]$probe.diagnostic) -or
        ([string]$probe.diagnostic -notlike "*$name*" -and [string]$probe.diagnostic -notlike '*MYCODEX_CONFIG_PROBE*')) {
        throw "Invalid compiled configuration probe: $Path"
    }
    return [ordered]@{ syntaxParsePassed=1; consumerLoadPassed=1; consumerAssertionsPassed=1; consumerAssertionsFailed=0 }
}

function Assert-CompiledJvmNegativeControl {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Tool, [string]$Language, [bool]$Mirror)
    $controls = @(Get-Content -LiteralPath $Path -Raw -Encoding utf8 | ConvertFrom-Json -AsHashtable)
    $base = if ($Tool -eq 'maven') { 'mvn -B' } else { 'gradle --no-daemon' }
    if ($Mirror) {
        $base += if ($Tool -eq 'maven') { ' -s isolated-maven-settings.xml' } else { ' --init-script isolated-gradle-mirror.init.gradle' }
    }
    $expected = if ($Tool -eq 'maven') {
        @{
            'skipped-tests-with-stale-data' = "$base -DskipTests verify"
            'agent-disabled' = "$base -Djacoco.skip=true verify"
            'detekt-violation' = "$base verify"
            'ktlint-violation' = "$base generate-sources generate-test-sources com.github.gantsign.maven:ktlint-maven-plugin:check"
        }
    } else {
        @{
            'skipped-tests-with-stale-data' = "$base -x test jacocoTestCoverageVerification"
            'agent-disabled' = "$base jacocoTestCoverageVerification"
            'detekt-violation' = "$base detekt"
            'ktlint-violation' = "$base ktlintMainSourceSetCheck"
        }
    }
    if ($Language -ne 'kotlin') {
        $expected.Remove('detekt-violation')
        $expected.Remove('ktlint-violation')
    }
    $diagnostics = @{
        'skipped-tests-with-stale-data' = 'JaCoCo execution data is missing or empty.'
        'agent-disabled' = 'JaCoCo execution data is missing or empty.'
        'detekt-violation' = 'FunctionNaming'
        'ktlint-violation' = 'Missing spacing around'
    }
    if ($controls.Count -ne $expected.Count) { throw 'Missing JVM negative controls.' }
    $seen = @{}
    foreach ($control in $controls) {
        $name = [string]$control.name
        if (-not $expected.ContainsKey($name) -or $seen.ContainsKey($name) -or
            (($control['exitCode'] -isnot [int] -and $control['exitCode'] -isnot [long]) -or $control['exitCode'] -ne 1) -or $control.staleDataSeeded -isnot [bool] -or
            $control.staleDataSeeded -ne ($name -eq 'skipped-tests-with-stale-data') -or
            -not (Test-CompiledArgv $control.arguments $expected[$name]) -or
            -not ([string]$control.diagnostic).Contains($diagnostics[$name])) {
            throw 'Invalid JVM negative control evidence.'
        }
        $seen[$name] = $true
    }
}

function Merge-CompiledTemplateEvidence {
    <#
    .SYNOPSIS
    Validate compiled template artifacts and merge measured evidence into the report.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)]$Report,
        [Parameter(Mandatory)][string]$ArtifactRoot,
        [Parameter(Mandatory)][string]$EvidenceDirectory,
        [Parameter(Mandatory)][string]$ExpectedCommit,
        [Parameter(Mandatory)][string]$RunId,
        [Parameter(Mandatory)][int]$RunAttempt,
        [Parameter(Mandatory)][string]$ContractPath
    )

    $runKey = "$RunId-$RunAttempt"
    if ($ExpectedCommit -cnotmatch '^[0-9a-f]{40}$' -or $RunId -cnotmatch '^\d+$' -or $RunAttempt -lt 1 -or $Report.commit -cne $ExpectedCommit -or $Report.runId -cne $runKey) { throw 'Compiled evidence identity mismatch.' }
    $matrix = @('c-cmake-template','cpp-cmake-template','cSharp-dotnet-template','java-gradle-template','java-maven-template','kotlin-gradle-template','kotlin-maven-template',
        'cSharp-dotnet-sample','c-cmake-sample','cpp-cmake-sample','java-gradle-sample','java-maven-sample','kotlin-gradle-sample','kotlin-maven-sample')
    $rootItem = Get-Item -LiteralPath $ArtifactRoot -Force -ErrorAction Stop
    if (-not $rootItem.PSIsContainer -or ($rootItem.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Compiled artifact root must be a plain directory.' }
    $contracts = @(Import-Csv -LiteralPath $ContractPath)
    $contractMap = @{}
    foreach ($contract in $contracts) {
        if ($contractMap.ContainsKey($contract.path)) { throw 'Duplicate template contract.' }
        $contractMap[$contract.path] = $contract
    }
    $newRows = @()
    $unverified = @()
    foreach ($key in $matrix) {
        $parts = $key.Split('-')
        $language = $parts[0]; $tool = $parts[1]; $source = $parts[2]
        $artifactName = "compiled-template-$RunId-$RunAttempt-$key"
        $directory = Join-Path $rootItem.FullName $artifactName
        $dirItem = Get-Item -LiteralPath $directory -Force -ErrorAction Stop
        if (-not $dirItem.PSIsContainer -or ($dirItem.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Compiled artifact directory must be plain.' }
        $reportFile = Join-Path $directory 'report.json'
        $fileItem = Get-Item -LiteralPath $reportFile -Force -ErrorAction Stop
        if ($fileItem.PSIsContainer -or ($fileItem.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Compiled report must be a plain file.' }
        $consumer = Get-Content -LiteralPath $reportFile -Raw -Encoding utf8 | ConvertFrom-Json -AsHashtable -ErrorAction Stop
        foreach ($field in @('commit','runId','runAttempt','language','tool','status','toolVersion','source')) { if ($consumer[$field] -isnot [string]) { throw "Invalid consumer identity type: $field" } }
        if ($consumer.commit -cne $ExpectedCommit -or $consumer.runId -cne $RunId -or [string]$consumer.runAttempt -cne [string]$RunAttempt -or $consumer.language -cne $language -or $consumer.tool -cne $tool -or $consumer.source -cne $source -or $consumer.status -cne 'passed' -or [string]::IsNullOrWhiteSpace([string]$consumer.toolVersion) -or @($consumer.commands).Count -lt 1) { throw "Compiled report identity or execution failed: $key" }
        $executions = @($consumer.commands)
        if (@($executions | Where-Object { $_['exitCode'] -isnot [int] -and $_['exitCode'] -isnot [long] }).Count -gt 0) { throw "Compiled report identity or execution failed: $key" }
        foreach ($item in $executions) { if (-not (Test-CompiledArgv $item.arguments)) { throw "Invalid compiled command arguments: $key" } }
        for ($index = 0; $index -lt $executions.Count; $index++) {
            $execution = $executions[$index]
            if ($execution.exitCode -eq 0) { continue }
            $diagnostic = [string]$execution.failureDiagnostic
            if ($tool -ceq 'gradle' -and (Test-CompiledArgv $execution.arguments 'gradle --no-daemon check') -and
                $execution.failureReason -ceq 'gradle-central-http-429' -and
                $diagnostic -match '\bstatus(?: code)?\s*:?\s*429\b|\bHTTP(?:/\d(?:\.\d)?)?\s+429\b|\b429\s+Too Many Requests\b' -and
                $diagnostic -match 'https://repo\.maven\.apache\.org/maven2/' -and $index + 1 -lt $executions.Count -and
                (Test-CompiledArgv $executions[$index + 1].arguments 'gradle --no-daemon --init-script isolated-gradle-mirror.init.gradle check') -and
                $executions[$index + 1].exitCode -eq 0) { continue }
            $isThrottled = $diagnostic -match '(\bstatus(?: code)?\s*:?\s*429\b|\bHTTP(?:/\d(?:\.\d)?)?\s+429\b|\b429\s+Too Many Requests\b)' -and $diagnostic -match 'repo\.maven\.apache\.org|central|https://repo1\.maven\.org/maven2/'
            if ($tool -ceq 'maven' -and $index -gt 0 -and (Test-CompiledArgv $execution.arguments 'mvn -B -s isolated-maven-settings.xml verify') -and
                $execution.failureReason -ceq 'maven-alternate-http-429' -and $isThrottled -and $diagnostic -match 'central-alternate|https://repo1\.maven\.org/maven2/' -and
                (Test-CompiledArgv $executions[$index - 1].arguments 'mvn -B verify') -and $executions[$index - 1].exitCode -ne 0 -and
                $index + 1 -lt $executions.Count -and (Test-CompiledArgv $executions[$index + 1].arguments 'mvn -B -s isolated-maven-settings.xml verify') -and
                $executions[$index + 1].exitCode -eq 0) { continue }
            if ($tool -cne 'maven' -or (-not (Test-CompiledArgv $execution.arguments 'mvn -B verify')) -or
                $execution.failureReason -cne 'maven-central-http-429' -or -not $isThrottled -or
                $index + 1 -ge $executions.Count -or
                (-not (Test-CompiledArgv $executions[$index + 1].arguments 'mvn -B -s isolated-maven-settings.xml verify')) -or
                ($executions[$index + 1].exitCode -ne 0 -and ($index + 2 -ge $executions.Count -or
                    $executions[$index + 1].failureReason -cne 'maven-alternate-http-429' -or
                    (-not (Test-CompiledArgv $executions[$index + 2].arguments 'mvn -B -s isolated-maven-settings.xml verify')) -or $executions[$index + 2].exitCode -ne 0))) { throw "Compiled report identity or execution failed: $key" }
        }
        $applied = @($consumer.appliedTemplates)
        if (@($applied | Where-Object { $_ -isnot [string] }).Count -gt 0) { throw 'Invalid applied template path type.' }
        if ($applied.Count -eq 0 -or @($applied | Sort-Object -Unique).Count -ne $applied.Count) { throw "Invalid applied template list: $key" }
        $expectedNames = switch ($language) {
            { $_ -in @('c','cpp') } { @('CMakeLists.txt','CMakePresets.json') }
            'cSharp' { @('Directory.Build.props','Directory.Build.targets','global.json','editorconfig.fragment') }
            { $_ -in @('java','kotlin') } {
                if ($tool -eq 'gradle') { @('build.gradle.kts','gradle.properties') }
                else { @('pom.xml') }
                if ($language -eq 'kotlin') { 'detekt.yml' }
                else { 'config/checkstyle/checkstyle.xml' }
            }
        }
        if ($language -eq 'kotlin') { $expectedNames += 'editorconfig.fragment' }
        if ($source -eq 'sample' -and $language -eq 'cSharp') { $expectedNames += 'VerificationSample.csproj' }
        $expectedApplied = @($expectedNames | ForEach-Object {
                $sampleName = if ($_ -eq 'editorconfig.fragment') { '.editorconfig' } else { $_ }
                $samplePath = "docs/verification/samples/languages/$language/$sampleName"
                if ($source -eq 'sample' -and (Test-Path -LiteralPath (Join-Path (Split-Path -Parent $PSScriptRoot) $samplePath) -PathType Leaf)) { $samplePath }
                else { "templates/languages/$language/$_" }
            })
        if ($applied.Count -ne $expectedApplied.Count -or @(Compare-Object $expectedApplied $applied -CaseSensitive).Count -ne 0) { throw "Applied templates differ from expected set: $key" }
        if ($consumer.metrics -isnot [System.Collections.IDictionary] -or ($consumer.metrics['testsExecuted'] -isnot [int] -and $consumer.metrics['testsExecuted'] -isnot [long])) { throw "Invalid compiled test count: $key" }
        $coveredSourcePaths = @()
        if ($language -in @('java','kotlin')) {
            $extension = if ($language -eq 'java') { 'java' } else { 'kt' }
            $expectedSource = "docs/verification/samples/languages/$language/src/main/$language/org/mycodexagent/verification/VerificationSample.$extension"
            $sources = @($consumer.coveredSources)
            # Source identity normalizes CRLF to LF in UTF-8, matching the Linux producer.
            $sourceBytes = [IO.File]::ReadAllBytes((Join-Path (Split-Path -Parent $PSScriptRoot) $expectedSource))
            $normalizedBytes = [Text.Encoding]::UTF8.GetBytes([Text.Encoding]::UTF8.GetString($sourceBytes).Replace("`r`n", "`n"))
            $sourceHash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($normalizedBytes)).ToLowerInvariant()
            if ($sources.Count -ne 1 -or $sources[0] -isnot [System.Collections.IDictionary] -or $sources[0]['path'] -isnot [string] -or $sources[0]['sha256'] -isnot [string] -or $sources[0].path -cne $expectedSource -or
                $sources[0].sha256 -cnotin @($sourceHash, (Get-FileHash -LiteralPath (Join-Path (Split-Path -Parent $PSScriptRoot) $expectedSource) -Algorithm SHA256).Hash.ToLowerInvariant())) {
                throw "Compiled source identity mismatch: $key"
            }
            if ($tool -eq 'gradle' -and $source -eq 'template') { $coveredSourcePaths = @($expectedSource) }
        }
        elseif ($tool -eq 'cmake') {
            $expectedSource = "docs/verification/samples/languages/$language/tests/test.$language"
            $sources = @($consumer.coveredSources)
            $sourceBytes = [IO.File]::ReadAllBytes((Join-Path (Split-Path -Parent $PSScriptRoot) $expectedSource))
            $normalizedBytes = [Text.Encoding]::UTF8.GetBytes([Text.Encoding]::UTF8.GetString($sourceBytes).Replace("`r`n", "`n"))
            $sourceHash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($normalizedBytes)).ToLowerInvariant()
            if ($sources.Count -ne 1 -or $sources[0] -isnot [System.Collections.IDictionary] -or $sources[0]['path'] -isnot [string] -or $sources[0]['sha256'] -isnot [string] -or $sources[0].path -cne $expectedSource -or
                $sources[0].sha256 -cnotin @($sourceHash, (Get-FileHash -LiteralPath (Join-Path (Split-Path -Parent $PSScriptRoot) $expectedSource) -Algorithm SHA256).Hash.ToLowerInvariant())) {
                throw "Compiled source identity mismatch: $key"
            }
            if ($source -eq 'sample') { $coveredSourcePaths = @($expectedSource) }
        }
        $rawReports = @($consumer.rawReports)
        if ($rawReports.Count -eq 0 -or @($rawReports | ForEach-Object path | Sort-Object -Unique).Count -ne $rawReports.Count) { throw "Missing or duplicate raw compiled reports: $key" }
        foreach ($raw in $rawReports) {
            if ($raw -isnot [System.Collections.IDictionary] -or $raw['path'] -isnot [string] -or $raw['sha256'] -isnot [string]) { throw "Invalid raw compiled report reference: $key" }
            if (([string]$raw.path -notmatch '^[A-Za-z0-9._/-]+\.(xml|trx|dump|dumpstream)$' -and $raw.path -cnotin @('cmake-cache-selection.json','cmake-warning-options.json','compiled-configuration-probes.json','compiled-jvm-negative-controls.json','compiled-jvm-mixed-sources.json','maven-plugin-security.json','cmake-config-trace.jsonl','csharp-fixture-control.json','isolated-gradle-mirror.init.gradle')) -or [string]$raw.path -match '(^/|(^|/)\.\.?(/|$))' -or [string]$raw.sha256 -notmatch '^[0-9a-f]{64}$') { throw "Invalid raw compiled report reference: $key" }
            $rawPath = [IO.Path]::GetFullPath((Join-Path $directory $raw.path))
            # The validated relative path excludes rooted paths and dot segments.
            $prefix = [IO.Path]::GetFullPath($directory).TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
            $ancestor = $rawPath
            while ($ancestor.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
                $item = Get-Item -LiteralPath $ancestor -Force -ErrorAction Stop
                if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Raw compiled report contains a reparse point.' }
                $ancestor = [IO.Path]::GetDirectoryName($ancestor)
            }
            if ((Get-FileHash -LiteralPath $rawPath -Algorithm SHA256).Hash.ToLowerInvariant() -cne $raw.sha256) { throw "Raw compiled report hash mismatch: $key" }
        }
        $gradleMirror = @($executions | Where-Object { (Test-CompiledArgv $_.arguments 'gradle --no-daemon --init-script isolated-gradle-mirror.init.gradle check') -and $_.exitCode -eq 0 }).Count -gt 0
        if ($gradleMirror) {
            $init = @($rawReports | Where-Object path -CEQ 'isolated-gradle-mirror.init.gradle')
            if ($init.Count -ne 1) { throw 'Missing Gradle mirror initialization evidence.' }
            $initText = (Get-Content -LiteralPath (Join-Path $directory $init[0].path) -Raw -Encoding utf8).Replace("`r`n", "`n")
            $initHash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($initText))).ToLowerInvariant()
            if ($initHash -cne '45c2903f91515c13341cc9c86a682d1390f31fe26a6a4f1608cfa2de47f23fee') { throw 'Invalid Gradle mirror initialization evidence.' }
        }

        $testPaths = @()
        if ($tool -eq 'dotnet') {
            $trx = @($rawReports | Where-Object { $_.path -match '\.trx$' })
            $coverage = @($rawReports | Where-Object { $_.path -match '(^|/)coverage\.cobertura\.xml$' })
            if ($trx.Count -ne 1 -or $coverage.Count -ne 1) { throw 'Missing .NET test or coverage report.' }
            $xml = [xml](Get-Content -LiteralPath (Join-Path $directory $trx[0].path) -Raw -Encoding utf8)
            $counters = $xml.SelectSingleNode('//*[local-name()="Counters"]')
            if (-not $counters -or [int]$counters.GetAttribute('passed') -lt 1 -or [int]$counters.GetAttribute('failed') -ne 0 -or [int]$counters.GetAttribute('total') -ne [int]$counters.GetAttribute('passed')) { throw 'Failed or empty .NET test results.' }
            $testCount = [int]$counters.GetAttribute('passed')
            if ($consumer.metrics.testsExecuted -ne $testCount) { throw 'Reported .NET test count differs from TRX.' }
            $coverageXml = [xml](Get-Content -LiteralPath (Join-Path $directory $coverage[0].path) -Raw -Encoding utf8)
            $coverageRoot = $coverageXml.DocumentElement
            if ([int]$coverageRoot.GetAttribute('lines-valid') -lt 1 -or [int]$coverageRoot.GetAttribute('lines-covered') -ne [int]$coverageRoot.GetAttribute('lines-valid')) { throw 'Incomplete .NET coverage report.' }
            $commands = @($consumer.commands | ForEach-Object { ,@($_.arguments) })
            if (@($commands | Where-Object { (Test-CompiledArgv $_ 'dotnet test Tests/Sample.Tests.csproj --configuration Debug --logger trx;LogFileName=results.trx') }).Count -ne 1) { throw 'Required .NET test/build command missing.' }
            $formatProject = if ($source -eq 'sample') { 'SampleApp/VerificationSample.csproj' } else { 'Library/Library.csproj' }
            if (@($commands | Where-Object { (Test-CompiledArgv $_ "dotnet format whitespace $formatProject --verify-no-changes") }).Count -ne 1) { throw 'Required .NET formatting verification missing.' }
        }
        else {
            $testPaths = @($rawReports | Where-Object { $_.path -match '(^|/)(Test|TEST-[^/]+)\.xml$' })
            if ($testPaths.Count -eq 0) { throw "No executable test XML for $key" }
            $testCount = 0
            foreach ($raw in $testPaths) {
                $xml = [xml](Get-Content -LiteralPath (Join-Path $directory $raw.path) -Raw -Encoding utf8)
                $cases = @($xml.SelectNodes('//testcase'))
                if ($cases.Count -eq 0) { throw "Empty test report: $key" }
                foreach ($case in $cases) {
                    if ($case.SelectNodes('./failure|./error|./skipped').Count -gt 0 -or ($case.HasAttribute('status') -and $case.GetAttribute('status') -cnotin @('run','passed'))) { throw "Failed or skipped compiled test: $key" }
                    $testCount++
                }
            }
            if ($null -eq $consumer.metrics.testsExecuted -or $consumer.metrics.testsExecuted -ne $testCount -or $testCount -lt 1) { throw "Compiled test count does not match XML: $key" }
            $commands = @($consumer.commands | ForEach-Object { ,@($_.arguments) })
            if ($tool -eq 'cmake') {
                $configure = @($commands | Where-Object { (Test-CompiledArgv $_ 'cmake --preset windows-msvc-x64 -DCMAKE_EXE_LINKER_FLAGS=/PROFILE') }).Count
                $build = @($commands | Where-Object { (Test-CompiledArgv $_ 'cmake --build --preset windows-msvc-x64-debug') }).Count
                $test = @($commands | Where-Object { $_.Count -eq 6 -and $_[0] -ceq 'ctest' -and $_[1] -ceq '--preset' -and $_[2] -ceq 'windows-msvc-x64-debug' -and $_[3] -ceq '--output-junit' -and [IO.Path]::GetFileName($_[4]) -ceq 'Test.xml' -and $_[5] -ceq '--no-tests=error' }).Count
                if ($configure -ne 1 -or $build -ne 1 -or $test -ne 1) { throw "Required MSVC configure/build/test commands missing: $key" }
                $instrument = @($commands | Where-Object { $_.Count -eq 3 -and [IO.Path]::GetFileName($_[0]) -ceq 'Microsoft.CodeCoverage.Console.exe' -and $_[1] -ceq 'instrument' })
                $collect = @($commands | Where-Object { $_.Count -eq 7 -and [IO.Path]::GetFileName($_[0]) -ceq 'Microsoft.CodeCoverage.Console.exe' -and $_[1] -ceq 'collect' })
                $target = if ($source -eq 'template') { 'sample_test.exe' } else { "${language}_template_test.exe" }
                if ($instrument.Count -ne 1 -or $collect.Count -ne 1 -or $instrument[0][0] -cne $collect[0][0] -or
                    $instrument[0][2] -cne $collect[0][6] -or
                    -not $instrument[0][2].Replace('\','/').EndsWith("/Debug/$target", [StringComparison]::OrdinalIgnoreCase) -or
                    $collect[0][2] -cne '--output' -or [IO.Path]::GetFileName($collect[0][3]) -cne 'native-coverage.cobertura.xml' -or
                    $collect[0][4] -cne '--output-format' -or $collect[0][5] -cne 'cobertura') { throw "Required native coverage commands missing: $key" }
            }
            elseif ($tool -eq 'maven') {
                $check = @($commands | Where-Object { (Test-CompiledArgv $_ 'mvn -B verify') }).Count
                if ($check -ne 1) { throw "Required Maven verify command missing: $key" }
            }
            else {
                $check = @($commands | Where-Object { (Test-CompiledArgv $_ 'gradle --no-daemon check') }).Count
                if ($check -ne 1) { throw "Required Gradle check command missing: $key" }
            }
        }
        $negativeReports = @($rawReports | Where-Object path -CEQ 'compiled-jvm-negative-controls.json')
        if ($language -in @('java','kotlin') -and $source -eq 'template') {
            if ($negativeReports.Count -ne 1) { throw "Missing JVM negative controls: $key" }
            $mavenMirror = @($executions | Where-Object { (Test-CompiledArgv $_.arguments 'mvn -B -s isolated-maven-settings.xml verify') -and $_.exitCode -eq 0 }).Count -gt 0
            $mirror = if ($tool -eq 'maven') { $mavenMirror } else { $gradleMirror }
            Assert-CompiledJvmNegativeControl -Path (Join-Path $directory $negativeReports[0].path) -Tool $tool -Language $language -Mirror $mirror
        } elseif ($negativeReports.Count -ne 0) { throw "Unexpected JVM negative controls: $key" }

        $securityReports = @($rawReports | Where-Object path -CEQ 'maven-plugin-security.json')
        if ($language -in @('java','kotlin') -and $tool -eq 'maven' -and $source -eq 'template') {
            if ($securityReports.Count -ne 1) { throw "Missing Maven plugin security evidence: $key" }
            $security = Get-Content -LiteralPath (Join-Path $directory $securityReports[0].path) -Raw -Encoding utf8 | ConvertFrom-Json -AsHashtable
            $securityCommand = if ($mavenMirror) { 'mvn -X -B -s isolated-maven-settings.xml clean verify' } else { 'mvn -X -B clean verify' }
            $expectedRealms = @{ 'org.apache.maven.plugins:maven-antrun-plugin' = @{ 'org.codehaus.plexus:plexus-utils'='3.6.1' } }
            $expectedRealms['org.apache.maven.plugins:maven-clean-plugin'] = @{ 'org.codehaus.plexus:plexus-utils'='4.0.3' }
            $expectedRealms['org.jacoco:jacoco-maven-plugin'] = @{ 'org.codehaus.plexus:plexus-utils'='3.6.1'; 'commons-io:commons-io'='2.14.0' }
            $compilerPlexus = if ($language -eq 'java') { '4.0.3' } else { '3.6.1' }
            $expectedRealms['org.apache.maven.plugins:maven-compiler-plugin'] = @{ 'org.codehaus.plexus:plexus-utils'=$compilerPlexus; 'commons-io:commons-io'='2.14.0' }
            $expectedRealms['org.apache.maven.plugins:maven-resources-plugin'] = @{ 'org.codehaus.plexus:plexus-utils'='3.6.1' }
            if ($language -eq 'java') {
                $expectedRealms['org.apache.maven.plugins:maven-checkstyle-plugin'] = @{ 'org.codehaus.plexus:plexus-utils'='4.0.3'; 'org.apache.commons:commons-lang3'='3.18.0' }
            }
            if ($language -eq 'kotlin') {
                $expectedRealms['org.apache.maven.plugins:maven-jar-plugin'] = @{ 'org.codehaus.plexus:plexus-utils'='3.6.1'; 'commons-io:commons-io'='2.14.0' }
                $expectedRealms['org.jetbrains.kotlin:kotlin-maven-plugin'] = @{ 'org.codehaus.plexus:plexus-utils'='3.6.1'; 'commons-io:commons-io'='2.14.0' }
                $expectedRealms['org.apache.maven.plugins:maven-resources-plugin']['commons-io:commons-io'] = '2.14.0'
                $expectedRealms['org.apache.maven.plugins:maven-resources-plugin']['org.apache.commons:commons-lang3'] = '3.18.0'
                $expectedRealms['org.codehaus.mojo:build-helper-maven-plugin'] = @{ 'org.codehaus.plexus:plexus-utils'='4.0.3' }
                $expectedRealms['com.github.ozsie:detekt-maven-plugin'] = @{ 'org.codehaus.plexus:plexus-utils'='3.6.1' }
                $expectedRealms['com.github.gantsign.maven:ktlint-maven-plugin'] = @{
                    'org.codehaus.plexus:plexus-utils'='3.6.1'; 'commons-io:commons-io'='2.14.0';
                    'org.apache.commons:commons-lang3'='3.18.0' }
            }
            if ((($security['exitCode'] -isnot [int] -and $security['exitCode'] -isnot [long]) -or $security['exitCode'] -ne 0) -or -not (Test-CompiledArgv $security.arguments $securityCommand) -or
                $security.realms -isnot [System.Collections.IDictionary] -or $security.realms.Count -ne $expectedRealms.Count) {
                throw "Invalid Maven plugin security evidence: $key"
            }
            foreach ($realm in $expectedRealms.Keys) {
                $actual = $security.realms[$realm]
                if ($actual -isnot [System.Collections.IDictionary] -or $actual.Count -ne $expectedRealms[$realm].Count) {
                    throw "Invalid Maven plugin security realm: $key"
                }
                foreach ($dependency in $expectedRealms[$realm].Keys) {
                    if ($actual[$dependency] -isnot [string] -or $actual[$dependency] -cne $expectedRealms[$realm][$dependency]) { throw "Invalid Maven plugin security version: $key" }
                }
            }
        } elseif ($securityReports.Count -ne 0) { throw "Unexpected Maven plugin security evidence: $key" }

        $mixedReports = @($rawReports | Where-Object path -CEQ 'compiled-jvm-mixed-sources.json')
        if ($language -eq 'kotlin' -and $tool -eq 'maven' -and $source -eq 'template') {
            if ($mixedReports.Count -ne 1) { throw "Missing mixed JVM source control: $key" }
            $mixed = Get-Content -LiteralPath (Join-Path $directory $mixedReports[0].path) -Raw -Encoding utf8 | ConvertFrom-Json -AsHashtable
            $base = if ($mavenMirror) { 'mvn -B -s isolated-maven-settings.xml test-compile' } else { 'mvn -B test-compile' }
            $classes = @('target/classes/org/mycodexagent/verification/MixedKotlin.class',
                'target/classes/org/mycodexagent/verification/MixedJava.class',
                'target/test-classes/org/mycodexagent/verification/MixedKotlinTest.class',
                'target/test-classes/org/mycodexagent/verification/MixedJavaTest.class')
            if ((($mixed['exitCode'] -isnot [int] -and $mixed['exitCode'] -isnot [long]) -or $mixed['exitCode'] -ne 0) -or -not (Test-CompiledArgv $mixed.arguments $base) -or
                (Compare-Object -ReferenceObject $classes -DifferenceObject @($mixed.classes) -CaseSensitive)) {
                throw "Invalid mixed JVM source control: $key"
            }
        } elseif ($mixedReports.Count -ne 0) { throw "Unexpected mixed JVM source control: $key" }

        $probeReports = @($rawReports | Where-Object path -CEQ 'compiled-configuration-probes.json')
        if ($probeReports.Count -ne 1) { throw "Missing compiled configuration probes: $key" }
        $configProbes = @(Get-Content -LiteralPath (Join-Path $directory $probeReports[0].path) -Raw -Encoding utf8 | ConvertFrom-Json -AsHashtable)
        $coverageMetrics = $null
        $cmakeSourceMetrics = $null
        if ($tool -eq 'cmake') {
            $coveragePaths = @($rawReports | Where-Object { $_.path -ceq 'native-coverage.cobertura.xml' })
            if ($coveragePaths.Count -ne 1) { throw "Missing native coverage report: $key" }
            $coverageMetrics = Get-NativeConsumerCoverage -Path (Join-Path $directory $coveragePaths[0].path) -SourceFile "test.$language"
            $warningReports = @($rawReports | Where-Object path -CEQ 'cmake-warning-options.json')
            if ($warningReports.Count -ne 1) { throw "Missing CMake warning options: $key" }
            $warnings = Get-Content -LiteralPath (Join-Path $directory $warningReports[0].path) -Raw | ConvertFrom-Json -AsHashtable
            if ($warnings -isnot [System.Collections.IDictionary] -or $warnings['target'] -isnot [string] -or $warnings['language'] -isnot [string] -or $warnings['compilerId'] -isnot [string] -or $warnings['compilerPath'] -isnot [string] -or $warnings['fragments'] -isnot [array] -or @($warnings.fragments | Where-Object { $_ -isnot [string] }).Count -gt 0) { throw "Incomplete CMake warning options: $key" }
            $expectedTarget = if ($source -eq 'template') { 'sample_test' } else { "$($language)_template_test" }
            $expectedLanguage = if ($language -eq 'c') { 'C' } else { 'CXX' }
            $msvc = $warnings.compilerId -ceq 'MSVC' -or [IO.Path]::GetFileNameWithoutExtension([string]$warnings.compilerPath) -ieq 'clang-cl'
            $requiredFlags = if ($msvc) { @('/W4') } else { @('-Wall','-Wextra','-Wpedantic') }
            $flags = @(([string]($warnings.fragments -join ' ')) -split '\s+')
            if ($warnings -isnot [System.Collections.IDictionary] -or $warnings['target'] -isnot [string] -or $warnings['language'] -isnot [string] -or $warnings.target -cne $expectedTarget -or $warnings.language -cne $expectedLanguage -or
                $warnings.compilerId -cnotin @('MSVC','GNU','Clang','AppleClang') -or
                @($requiredFlags | Where-Object { $_ -cnotin $flags }).Count -ne 0) { throw "Incomplete CMake warning options: $key" }
            if ($source -eq 'template') {
                $traceReports = @($rawReports | Where-Object path -CEQ 'cmake-config-trace.jsonl')
                if ($traceReports.Count -ne 1) { throw "Missing CMake source trace: $key" }
                $cmakePath = "templates/languages/$language/CMakeLists.txt"
                $cmakeSourceMetrics = Get-CMakeSourceCoverage -SourcePath $cmakePath -TracePath (Join-Path $directory $traceReports[0].path) -Report $consumer.cmakeSourceCoverage
                $coveredSourcePaths += $cmakePath
            }
        }
        elseif ($tool -in @('dotnet','gradle','maven')) {
            $coveragePaths = @(if ($tool -eq 'dotnet') {
                    @($rawReports | Where-Object { $_.path -match '(^|/)coverage\.cobertura\.xml$' })
                } else {
                    @($rawReports | Where-Object { $_.path -match '(^|/)(jacoco|jacocoTestReport)\.xml$' })
                })
            if ($coveragePaths.Count -ne 1) { throw "Missing or duplicate compiled coverage report: $key" }
            $coverageMetrics = Get-CompiledConsumerCoverage -Path (Join-Path $directory $coveragePaths[0].path) -Tool $tool
            $reportedNames = if ($tool -eq 'dotnet') {
                @{ coveredLines='coverageLinesCovered'; totalLines='coverageLinesTotal'; coveredBranches='coverageBranchesCovered';
                    totalBranches='coverageBranchesTotal'; coveredMethods='coverageMethodsCovered'; totalMethods='coverageMethodsTotal' }
            } else {
                @{ instructionCovered='coverageInstructionsCovered'; instructionTotal='coverageInstructionsTotal';
                    lineCovered='coverageLinesCovered'; lineTotal='coverageLinesTotal'; branchCovered='coverageBranchesCovered';
                    branchTotal='coverageBranchesTotal'; methodCovered='coverageMethodsCovered'; methodTotal='coverageMethodsTotal' }
            }
            foreach ($name in $reportedNames.Keys) {
                $metricName = $reportedNames[$name]
                if ($consumer.metrics.Contains($name) -and (($consumer.metrics[$name] -isnot [int] -and $consumer.metrics[$name] -isnot [long]) -or $consumer.metrics[$name] -ne $coverageMetrics[$metricName])) {
                    throw "Reported compiled coverage differs from raw XML: $key $name"
                }
            }
        }
        $verifiedPreset = $null
        if ($tool -eq 'cmake') {
            $presetReports = @($rawReports | Where-Object path -CEQ 'cmake-cache-selection.json')
            if ($presetReports.Count -eq 1) {
                $presetReport = Get-Content -LiteralPath (Join-Path $directory $presetReports[0].path) -Raw | ConvertFrom-Json -AsHashtable
                $presetPath = @($applied | Where-Object { $_.EndsWith('/CMakePresets.json', [StringComparison]::Ordinal) })
                if ($presetPath.Count -ne 1 -or $presetReport -isnot [System.Collections.IDictionary] -or $presetReport['path'] -isnot [string] -or $presetReport['sha256'] -isnot [string] -or $presetReport['preset'] -isnot [string] -or $presetReport.path -cne $presetPath[0] -or $presetReport.preset -cne 'windows-msvc-x64') { throw 'CMake preset identity mismatch.' }
                $sourceFile = Join-Path (Split-Path -Parent $PSScriptRoot) $presetPath[0]
                if ($presetReport.sha256 -cne (Get-FileHash -LiteralPath $sourceFile -Algorithm SHA256).Hash.ToLowerInvariant()) { throw 'CMake preset source hash mismatch.' }
                $preset = Get-Content -LiteralPath $sourceFile -Raw | ConvertFrom-Json -AsHashtable
                $selected = @($preset.configurePresets | Where-Object name -CEQ 'windows-msvc-x64')
                $standard = if ($language -eq 'c') { 'CMAKE_C_STANDARD' } else { 'CMAKE_CXX_STANDARD' }
                $expectedStandard = if ($language -eq 'c') { '17' } else { '23' }
                if ($presetReport['cache'] -isnot [System.Collections.IDictionary]) { throw 'CMake cache does not match the selected preset.' }
                foreach ($cacheKey in @('CMAKE_GENERATOR','CMAKE_GENERATOR_PLATFORM','BUILD_TESTING',$standard)) { if ($presetReport.cache[$cacheKey] -isnot [string]) { throw 'CMake cache does not match the selected preset.' } }
                if ($selected.Count -ne 1 -or $presetReport.cache.CMAKE_GENERATOR -cne $selected[0].generator -or
                    $presetReport.cache.CMAKE_GENERATOR_PLATFORM -cne $selected[0].architecture -or
                    $presetReport.cache.BUILD_TESTING -cne 'ON' -or $presetReport.cache[$standard] -cne $expectedStandard) { throw 'CMake cache does not match the selected preset.' }
                $verifiedPreset = $presetPath[0]
            }
        }
        $fixturePaths = @()
        if ($tool -eq 'dotnet' -and $source -eq 'sample') { $fixturePaths += 'docs/verification/samples/languages/cSharp/Program.cs' }
        if ($language -in @('java','kotlin') -and $tool -eq 'gradle' -and $source -eq 'template') {
            $extension = if ($language -eq 'java') { 'java' } else { 'kt' }
            $fixturePaths += "docs/verification/samples/languages/$language/src/test/$language/org/mycodexagent/verification/VerificationSampleTest.$extension"
        }
        foreach ($path in @((@($applied) + $coveredSourcePaths + $fixturePaths) | Select-Object -Unique)) {
            if (-not $contractMap.ContainsKey($path)) { continue }
            # EditorConfig is verified separately by the EditorConfig consumer.
            if ($path -in @('templates/languages/cSharp/editorconfig.fragment','templates/languages/kotlin/editorconfig.fragment','docs/verification/samples/languages/cSharp/.editorconfig','docs/verification/samples/languages/kotlin/.editorconfig') -and
                @($Report.results | Where-Object path -CEQ $path).Count -eq 1) { continue }
            $contract = $contractMap[$path]
            $required = @($contract.required_metrics -split ';')
            $qualityMetrics = @('testsDiscovered','testsRun','testsPassed','testsFailed','coverageInstructionsCovered','coverageInstructionsTotal','coverageLinesCovered','coverageLinesTotal',
                'coverageBranchesCovered','coverageBranchesTotal','coverageMethodsCovered','coverageMethodsTotal')
            if ($tool -eq 'cmake') {
                $qualityMetrics = @('testsDiscovered','testsRun','testsPassed','testsFailed','coverageLinesCovered','coverageLinesTotal','coverageMethodsCovered','coverageMethodsTotal')
                if ($path -ceq "templates/languages/$language/CMakeLists.txt") {
                    $qualityMetrics = @('testsDiscovered','testsRun','testsPassed','testsFailed','coverageStatementsCovered','coverageStatementsTotal')
                }
            }
            if ($contract.method_id -ceq 'fixture-consumer') {
                $fixtureMetrics = @('consumerLoaded','consumerAssertionsPassed','consumerAssertionsFailed')
                if ($path -cnotin $fixturePaths -or $required.Count -ne $fixtureMetrics.Count -or
                    @(Compare-Object ($required | Sort-Object) ($fixtureMetrics | Sort-Object)).Count -ne 0) { $unverified += $path; continue }
                $metrics = Get-CompiledFixtureMetric -Path $path -Language $language -Commands $commands -TestReports $testPaths -RawReports $rawReports -Directory $directory
                $methodId = 'fixture-consumer'
            }
            elseif ($contract.method_id -ceq 'consumer-configuration') {
                $configMetrics = @('syntaxParsePassed','consumerLoadPassed','consumerAssertionsPassed','consumerAssertionsFailed')
                if ($required.Count -ne $configMetrics.Count -or
                    @(Compare-Object ($required | Sort-Object) ($configMetrics | Sort-Object)).Count -ne 0) { $unverified += $path; continue }
                $metrics = if ($path -ceq $verifiedPreset) {
                    [ordered]@{ syntaxParsePassed=1; consumerLoadPassed=1; consumerAssertionsPassed=4; consumerAssertionsFailed=0 }
                } else {
                    $mavenMirror = @($executions | Where-Object { (Test-CompiledArgv $_.arguments 'mvn -B -s isolated-maven-settings.xml verify') -and $_.exitCode -eq 0 }).Count -gt 0
                    Get-CompiledConfigurationMetric -Path $path -Language $language -Tool $tool -Probes $configProbes -MavenMirror $mavenMirror -GradleMirror $gradleMirror
                }
                if (-not $metrics) { $unverified += $path; continue }
                # The shared Checkstyle file is applied by multiple projects. Use the Gradle template run as its canonical evidence.
                if ($path -ceq 'templates/languages/java/config/checkstyle/checkstyle.xml' -and ($tool -ne 'gradle' -or $source -ne 'template')) { continue }
                $methodId = 'consumer-configuration'
            }
            elseif ($contract.method_id -ceq 'application-quality' -and $path -cin $fixturePaths -and $language -in @('java','kotlin')) {
                $fixtureQuality = @('testsDiscovered','testsRun','testsPassed','testsFailed')
                if ($required.Count -ne $fixtureQuality.Count -or @(Compare-Object ($required | Sort-Object) ($fixtureQuality | Sort-Object)).Count -ne 0) { $unverified += $path; continue }
                $fixtureSources = @($consumer.fixtureSources)
                $fixtureText = [Text.Encoding]::UTF8.GetString([IO.File]::ReadAllBytes((Join-Path (Split-Path -Parent $PSScriptRoot) $path))).Replace("`r`n", "`n")
                $fixtureHash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($fixtureText))).ToLowerInvariant()
                if ($fixtureSources.Count -ne 1 -or $fixtureSources[0] -isnot [System.Collections.IDictionary] -or $fixtureSources[0]['path'] -isnot [string] -or $fixtureSources[0]['sha256'] -isnot [string] -or $fixtureSources[0].path -cne $path -or $fixtureSources[0].sha256 -cne $fixtureHash) { throw 'JVM fixture source identity mismatch.' }
                $null = Get-CompiledFixtureMetric -Path $path -Language $language -Commands $commands -TestReports $testPaths -Directory $directory
                $methodId = 'application-quality'
                # The fixture validator requires exactly one matching JUnit case.
                $metrics = [ordered]@{ testsDiscovered=1; testsRun=1; testsPassed=1; testsFailed=0 }
            }
            elseif ($contract.method_id -ceq 'application-quality') {
                if ($path -cnotin $coveredSourcePaths -or -not $coverageMetrics -or $required.Count -ne $qualityMetrics.Count -or
                    @(Compare-Object ($required | Sort-Object) ($qualityMetrics | Sort-Object)).Count -ne 0) { $unverified += $path; continue }
                $targetCoverage = if ($path -ceq "templates/languages/$language/CMakeLists.txt") { $cmakeSourceMetrics } else { $coverageMetrics }
                if ($path -cin $coveredSourcePaths -and $tool -ne 'cmake') {
                    $targetCoverage = Get-CompiledConsumerCoverage -Path (Join-Path $directory $coveragePaths[0].path) -Tool $tool -SourceFile ([IO.Path]::GetFileName($path))
                }
                $kinds = if ($path -ceq "templates/languages/$language/CMakeLists.txt") { @('Statements') }
                         elseif ($tool -eq 'cmake') { @('Lines','Methods') } else { @('Instructions','Lines','Branches','Methods') }
                foreach ($kind in $kinds) {
                    if ($targetCoverage["coverage${kind}Total"] -lt 1 -or $targetCoverage["coverage${kind}Covered"] -ne $targetCoverage["coverage${kind}Total"]) {
                        throw "Incomplete compiled $kind coverage: $key"
                    }
                }
                $methodId = 'application-quality'
                $metrics = [ordered]@{ testsDiscovered=$testCount; testsRun=$testCount; testsPassed=$testCount; testsFailed=0 }
                foreach ($metric in $targetCoverage.Keys) { $metrics[$metric] = $targetCoverage[$metric] }
            }
            else { continue }
            $digest = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($path))).ToLowerInvariant()
            $relative = "raw/compiled-$digest.json"
            $rawRoot = Join-Path $EvidenceDirectory 'raw'
            $null = New-Item -ItemType Directory -Path $rawRoot -Force
            $rawPath = Join-Path $EvidenceDirectory $relative
            $rawRecord = [ordered]@{ path=$path; commit=$ExpectedCommit; runId=$runKey; methodId=$methodId; tool=$tool; toolVersion=$consumer.toolVersion; result='pass'; metrics=$metrics; sourceReportSha256=(Get-FileHash -LiteralPath $reportFile -Algorithm SHA256).Hash.ToLowerInvariant(); sourceRawReports=$rawReports }
            [IO.File]::WriteAllText($rawPath, ($rawRecord | ConvertTo-Json -Depth 15), [Text.UTF8Encoding]::new($false))
            $newRows += [pscustomobject]@{ path=$path; commit=$ExpectedCommit; runId=$runKey; methodId=$methodId; tool=$tool; toolVersion=$consumer.toolVersion; result='pass'; metrics=$metrics; rawReport=@{ path=$relative; sha256=(Get-FileHash -LiteralPath $rawPath -Algorithm SHA256).Hash.ToLowerInvariant() } }
        }
    }
    $verifiedPaths = @($newRows | ForEach-Object path)
    if (@($verifiedPaths | Sort-Object -Unique).Count -ne $verifiedPaths.Count) { throw 'Duplicate compiled evidence targets.' }
    $merged = [ordered]@{}
    if ($Report -is [System.Collections.IDictionary]) { foreach ($key in $Report.Keys) { $merged[$key] = $Report[$key] } }
    else { foreach ($property in $Report.PSObject.Properties) { $merged[$property.Name] = $property.Value } }
    # A shared configuration can be verified by one tool and unverified by another.
    $unverified = @($unverified | Where-Object { $_ -cnotin $verifiedPaths } | Sort-Object -Unique)
    $replacedPaths = @($verifiedPaths) + @($unverified)
    $merged.results = @($Report.results | Where-Object { $_.path -cnotin $replacedPaths }) + $newRows
    $merged.failures = @($Report.failures | Where-Object { $_.Path -cnotin $replacedPaths })
    foreach ($path in $unverified) {
        $merged.failures += [pscustomobject]@{ Path=$path; Reason='Compiled consumer did not measure every required coverage indicator.' }
    }
    if ($unverified.Count -gt 0) { $merged.status = 'partial' }
    $expectedPaths = @($contracts | ForEach-Object path | Sort-Object -Unique)
    $actualPaths = @($merged.results | ForEach-Object path)
    if ($expectedPaths.Count -gt 0 -and $expectedPaths.Count -eq $contracts.Count -and $actualPaths.Count -eq $expectedPaths.Count -and @($actualPaths | Sort-Object -Unique).Count -eq $expectedPaths.Count -and @(Compare-Object $expectedPaths @($actualPaths | Sort-Object -Unique) -CaseSensitive).Count -eq 0 -and $merged.failures.Count -eq 0) {
        $merged.status = 'complete'
    }
    else { $merged.status = 'partial' }
    return $merged
}

Export-ModuleMember -Function Merge-CompiledTemplateEvidence
