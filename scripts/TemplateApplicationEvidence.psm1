Set-StrictMode -Version Latest

function Invoke-ApplicationEvidenceProcess {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Command,
        [Parameter(Mandatory)][string[]]$Arguments,
        [Parameter(Mandatory)][string]$WorkingDirectory,
        [hashtable]$Environment = @{},
        [scriptblock]$ProcessInvoker
    )

    if ($ProcessInvoker) { return & $ProcessInvoker $Command $Arguments $WorkingDirectory $Environment }
    $start = [Diagnostics.ProcessStartInfo]::new()
    $start.FileName = $Command
    $start.WorkingDirectory = $WorkingDirectory
    $start.UseShellExecute = $false
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    foreach ($argument in $Arguments) { $null = $start.ArgumentList.Add($argument) }
    foreach ($name in $Environment.Keys) { $start.Environment[[string]$name] = [string]$Environment[$name] }
    $process = [Diagnostics.Process]::Start($start)
    $stdout = $process.StandardOutput.ReadToEndAsync()
    $stderr = $process.StandardError.ReadToEndAsync()
    $process.WaitForExit()
    return [pscustomobject]@{ ExitCode = $process.ExitCode; Output = $stdout.GetAwaiter().GetResult(); Error = $stderr.GetAwaiter().GetResult() }
}

function Get-ApplicationTestMetricsFromNUnit {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw 'Pester NUnit result file is missing.' }
    $xml = [xml][IO.File]::ReadAllText($Path, [Text.UTF8Encoding]::new($false, $true))
    $root = $xml.DocumentElement
    if ($root.LocalName -cne 'test-results') { throw 'Pester NUnit result has an unexpected root element.' }
    $counts = @{}
    foreach ($name in @('total','failures','errors','not-run','skipped','ignored','inconclusive')) {
        $attribute = $root.GetAttributeNode($name)
        if ($null -eq $attribute) {
            if ($name -in @('total','failures','errors','not-run')) { throw 'Pester NUnit result has missing required counters.' }
            $counts[$name] = 0
            continue
        }
        if ($attribute.Value -notmatch '^\d+$') { throw 'Pester NUnit result contains a non-integer counter.' }
        $counts[$name] = [long]$attribute.Value
    }
    $cases = @($xml.SelectNodes('//test-case'))
    $discovered = $cases.Count
    $run = @($cases | Where-Object { $_.executed -ceq 'True' }).Count
    $passed = @($cases | Where-Object { $_.executed -ceq 'True' -and $_.success -ceq 'True' -and $_.result -ceq 'Success' }).Count
    $failed = @($cases | Where-Object { $_.executed -ceq 'True' -and ($_.success -cne 'True' -or $_.result -in @('Failure', 'Error')) }).Count
    $skipped = [int]$counts['skipped'] + [int]$counts['ignored']
    $notRun = [int]$counts['not-run'] + [int]$counts['inconclusive']
    if ([int]$counts['total'] -ne $discovered -or $run -gt $discovered -or $passed + $failed -gt $run) { throw 'Pester result counters do not agree with discovered test cases.' }
    if ($skipped -gt $discovered -or $notRun -gt $discovered -or $run + $skipped + $notRun -gt $discovered) { throw 'Pester result contains inconsistent skipped or unrun counters.' }
    return [pscustomobject]@{ TestsDiscovered = $discovered; TestsRun = $run; TestsPassed = $passed; TestsFailed = $failed; TestsSkipped = $skipped; TestsNotRun = $notRun }
}

function Get-ApplicationCoverageMetricsFromJaCoCo {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw 'Pester JaCoCo coverage file is missing.' }
    $xml = [xml][IO.File]::ReadAllText($Path, [Text.UTF8Encoding]::new($false, $true))
    $root = $xml.DocumentElement
    if (-not $root -or $root.LocalName -cne 'report') { throw 'Pester coverage XML has no JaCoCo report root.' }
    $counters = @{}
    foreach ($node in @($root.SelectNodes('./counter'))) {
        $type = [string]$node.type
        if ([string]::IsNullOrWhiteSpace($type) -or $counters.ContainsKey($type)) { throw 'Pester coverage XML has a missing or duplicate counter.' }
        foreach ($attribute in @('missed', 'covered')) {
            if ($null -eq $node.GetAttributeNode($attribute) -or $node.GetAttribute($attribute) -notmatch '^\d+$') { throw "Pester coverage XML has an invalid $type $attribute counter." }
        }
        $counters[$type] = [pscustomobject]@{ Missed = [long]$node.missed; Covered = [long]$node.covered }
    }
    foreach ($required in @('INSTRUCTION', 'LINE', 'METHOD')) { if (-not $counters.ContainsKey($required)) { throw "Pester coverage XML is missing $required counter." } }
    $fileCounters = @($root.SelectNodes('.//sourcefile/counter[@type="INSTRUCTION"]'))
    if ($fileCounters.Count -eq 0) { throw 'Pester coverage XML has no source-file instruction counters.' }
    $sumCovered = 0L; $sumMissed = 0L
    foreach ($counter in $fileCounters) { $sumCovered += [long]$counter.covered; $sumMissed += [long]$counter.missed }
    if ($sumCovered -ne $counters.INSTRUCTION.Covered -or $sumMissed -ne $counters.INSTRUCTION.Missed) { throw 'Pester coverage totals disagree with source-file counters.' }
    if (($counters.INSTRUCTION.Covered + $counters.INSTRUCTION.Missed) -le 0 -or ($counters.LINE.Covered + $counters.LINE.Missed) -le 0 -or ($counters.METHOD.Covered + $counters.METHOD.Missed) -le 0) { throw 'Pester coverage has an empty measurable counter.' }
    return [pscustomobject]@{
        CoverageInstructionsCovered = $counters.INSTRUCTION.Covered
        CoverageInstructionsTotal = $counters.INSTRUCTION.Covered + $counters.INSTRUCTION.Missed
        CoverageLinesCovered = $counters.LINE.Covered
        CoverageLinesTotal = $counters.LINE.Covered + $counters.LINE.Missed
        CoverageMethodsCovered = $counters.METHOD.Covered
        CoverageMethodsTotal = $counters.METHOD.Covered + $counters.METHOD.Missed
        CoverageStatementsCovered = $null
        CoverageStatementsTotal = $null
        CoverageBranchesCovered = $null
        CoverageBranchesTotal = $null
        CoverageFunctionsCovered = $null
        CoverageFunctionsTotal = $null
        MeasurableCoverageIndicators = @('instructions', 'lines', 'methods')
        UnmeasurableCoverageIndicators = @('statements', 'branches', 'functions')
    }
}

function Get-PlaywrightTestMetricsFromJson {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Json)

    $report = $Json | ConvertFrom-Json -AsHashtable -ErrorAction Stop
    if ($null -eq $report.suites -or $null -eq $report.stats -or $null -eq $report.config.version) { throw 'Playwright JSON report is missing suites, stats, or the consumer version.' }
    $tests = [Collections.Generic.List[object]]::new()
    $visit = $null
    $visit = {
        param($suite)
        if ($suite -is [System.Collections.IDictionary]) {
            if ($suite.Contains('specs')) { foreach ($spec in @($suite.specs)) { foreach ($test in @($spec.tests)) { $tests.Add($test) } } }
            if ($suite.Contains('suites')) { foreach ($child in @($suite.suites)) { & $visit $child } }
        }
    }
    foreach ($suite in @($report.suites)) { & $visit $suite }
    $discovered = $tests.Count
    $run = 0; $passed = 0; $failed = 0; $skipped = 0; $notRun = 0
    foreach ($test in $tests) {
        $results = @($test.results)
        $status = [string]$test.status
        if ($status -ceq 'skipped') { $skipped++; continue }
        if ($results.Count -eq 0) { $notRun++; continue }
        $attempts = @($results | Where-Object { [string]$_.status -cne 'skipped' })
        $run += $attempts.Count
        if ($status -ceq 'expected' -and [string]$test.expectedStatus -ceq 'passed' -and @($attempts | Where-Object { [string]$_.status -cne 'passed' }).Count -eq 0) { $passed++ }
        else { $failed++ }
    }
    foreach ($counterName in @('expected','unexpected','skipped','flaky')) {
        if (-not $report.stats.Contains($counterName) -or [string]$report.stats[$counterName] -notmatch '^\d+$') { throw "Playwright JSON stats are missing a valid $counterName count." }
    }
    if ($discovered -eq 0 -or $notRun -lt 0 -or $passed + $failed + $skipped + $notRun -ne $discovered -or [int]$report.stats.expected -ne $passed -or ([int]$report.stats.unexpected + [int]$report.stats.flaky) -ne $failed -or [int]$report.stats.skipped -ne $skipped) { throw 'Playwright test counts are empty or inconsistent.' }
    return [pscustomobject]@{ TestsDiscovered = $discovered; TestsRun = $run; TestsPassed = $passed; TestsFailed = $failed; TestsSkipped = $skipped; TestsNotRun = $notRun; PlaywrightVersion = [string]$report.config.version }
}

function Get-TemplateEvidenceHash {
    param([Parameter(Mandatory)][string]$Path)
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Get-ApplicationEvidenceRepositoryState {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$RepositoryRoot, [Parameter(Mandatory)][string]$ExpectedCommit, [string[]]$TargetPaths = @())

    $head = Invoke-ApplicationEvidenceProcess -Command 'git' -Arguments @('-C',$RepositoryRoot,'rev-parse','HEAD') -WorkingDirectory $RepositoryRoot
    $status = Invoke-ApplicationEvidenceProcess -Command 'git' -Arguments @('-C',$RepositoryRoot,'status','--porcelain=v1','--untracked-files=all') -WorkingDirectory $RepositoryRoot
    $headText = if ($head.ExitCode -eq 0) { $head.Output.Trim() } else { '' }
    $isClean = $status.ExitCode -eq 0 -and [string]::IsNullOrWhiteSpace($status.Output)
    $pathsMatch = $true
    $pathFailures = [Collections.Generic.List[string]]::new()
    foreach ($relative in $TargetPaths) {
        $normalized = ([string]$relative).Replace('\','/')
        $tracked = Invoke-ApplicationEvidenceProcess -Command 'git' -Arguments @('-C',$RepositoryRoot,'ls-files','--error-unmatch','--',$normalized) -WorkingDirectory $RepositoryRoot
        if ($tracked.ExitCode -ne 0) { $pathsMatch = $false; $pathFailures.Add("Target is not tracked: $normalized"); continue }
        $unchanged = Invoke-ApplicationEvidenceProcess -Command 'git' -Arguments @('-C',$RepositoryRoot,'diff','--quiet',$ExpectedCommit,'--',$normalized) -WorkingDirectory $RepositoryRoot
        if ($unchanged.ExitCode -ne 0) { $pathsMatch = $false; $pathFailures.Add("Target differs from expected commit: $normalized") }
    }
    return [pscustomobject]@{ Head=$headText; IsClean=$isClean; PathsMatch=$pathsMatch; PathFailures=@($pathFailures); IsValid=($headText -ceq $ExpectedCommit -and $isClean -and $pathsMatch) }
}

function Save-ApplicationEvidenceRawReport {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$SourcePath, [Parameter(Mandatory)][string]$EvidenceDirectory, [Parameter(Mandatory)][string]$Label)

    $rawDirectory = Join-Path $EvidenceDirectory 'raw'
    $null = New-Item -ItemType Directory -Path $rawDirectory -Force
    $safeLabel = [regex]::Replace($Label, '[^A-Za-z0-9._-]', '_')
    $extension = [IO.Path]::GetExtension($SourcePath)
    $fileName = "$safeLabel-$([guid]::NewGuid().ToString('N'))$extension"
    $destination = Join-Path $rawDirectory $fileName
    Copy-Item -LiteralPath $SourcePath -Destination $destination -Force
    return [ordered]@{ path="raw/$fileName"; sha256=(Get-TemplateEvidenceHash -Path $destination) }
}

function Invoke-TemplateApplicationEvidence {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateSet('Pester', 'Playwright')][string]$Kind,
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$ConfigurationPath,
        [Parameter(Mandatory)][string]$FixturePath,
        [Parameter(Mandatory)][string]$ExpectedCommit,
        [Parameter(Mandatory)][string]$ExpectedRunId,
        [Parameter(Mandatory)][string]$EvidenceDirectory,
        [scriptblock]$ProcessInvoker
    )

    $started = [DateTime]::UtcNow.ToString('O')
    $result = [ordered]@{
        schemaVersion = 1; kind = $Kind; status = 'failed'; generatedAtUtc = $started; commit = $ExpectedCommit; runId = $ExpectedRunId
        targetFiles = @(); testsDiscovered = 0; testsRun = 0; testsPassed = 0; testsFailed = 0; testsSkipped = 0; testsNotRun = 0
        coverageStatementsCovered = $null; coverageStatementsTotal = $null; coverageBranchesCovered = $null; coverageBranchesTotal = $null; coverageFunctionsCovered = $null; coverageFunctionsTotal = $null
        otherMeasuredCoverage = @{}; unmeasurableCoverage = @(); rawReports = @{}; reasons = @(); results = @(); failures = @()
    }
    $temporaryRoot = Join-Path ([IO.Path]::GetTempPath()) ('mycodex-template-application-' + [guid]::NewGuid().ToString('N'))
    $evidenceRoot = $null
    try {
        $repo = [IO.Path]::GetFullPath($RepositoryRoot)
        if ($ExpectedCommit -notmatch '^[0-9a-f]{40}$' -or $ExpectedRunId -notmatch '^[A-Za-z0-9._-]{1,120}$') { throw 'A full lowercase commit SHA and path-safe run identifier are required.' }
        $evidenceRoot = [IO.Path]::GetFullPath($EvidenceDirectory)
        $repoPrefixForEvidence = $repo.TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
        if ($evidenceRoot.TrimEnd([IO.Path]::DirectorySeparatorChar).Equals($repo.TrimEnd([IO.Path]::DirectorySeparatorChar), [StringComparison]::OrdinalIgnoreCase) -or $evidenceRoot.StartsWith($repoPrefixForEvidence, [StringComparison]::OrdinalIgnoreCase)) { $evidenceRoot = $null; throw 'EvidenceDirectory must be outside the repository.' }
        $initialState = Get-ApplicationEvidenceRepositoryState -RepositoryRoot $repo -ExpectedCommit $ExpectedCommit
        $result.worktreeHead = $initialState.Head
        $result.worktreeCleanAtStart = $initialState.IsClean
        if ($initialState.Head -cne $ExpectedCommit) { $result.reasons += 'Repository HEAD does not match ExpectedCommit.' }
        if (-not $initialState.IsClean) { $result.reasons += 'Repository worktree is dirty; consumer results cannot be accepted as commit evidence.' }
        $null = New-Item -ItemType Directory -Path $evidenceRoot -Force
        $configSource = [IO.Path]::GetFullPath((Join-Path $repo $ConfigurationPath))
        $fixtureSource = [IO.Path]::GetFullPath((Join-Path $repo $FixturePath))
        $repoPrefix = $repo.TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
        if (-not $configSource.StartsWith($repoPrefix, [StringComparison]::OrdinalIgnoreCase) -or -not $fixtureSource.StartsWith($repoPrefix, [StringComparison]::OrdinalIgnoreCase)) { throw 'Configuration and fixture paths must remain inside the repository.' }
        if (-not (Test-Path -LiteralPath $configSource -PathType Leaf) -or -not (Test-Path -LiteralPath $fixtureSource -PathType Container)) { throw 'A required configuration file or fixture directory is missing.' }
        $result.targetFiles = @($ConfigurationPath.Replace('\','/'))
        $null = New-Item -ItemType Directory -Path $temporaryRoot -Force
        if ($Kind -ceq 'Pester') {
            foreach ($directory in @('src','tests')) {
                $source = Join-Path $fixtureSource $directory
                if (Test-Path -LiteralPath $source -PathType Container) { $result.targetFiles += @((Get-ChildItem -LiteralPath $source -File -Recurse | ForEach-Object { [IO.Path]::GetRelativePath($repo, $_.FullName).Replace('\','/') })) }
            }
            $pester = Get-Module Pester -ListAvailable | Where-Object { $_.Version -ge [version]'6.3.0' } | Sort-Object Version -Descending | Select-Object -First 1
            if (-not $pester) { throw 'Pester 6.3.0 or newer is unavailable in the current PowerShell environment.' }
            Copy-Item -LiteralPath $configSource -Destination (Join-Path $temporaryRoot 'Pester.config.psd1')
            foreach ($directory in @('src','tests')) { $source = Join-Path $fixtureSource $directory; if (Test-Path -LiteralPath $source -PathType Container) { Copy-Item -LiteralPath $source -Destination $temporaryRoot -Recurse -Force } }
            $runner = Join-Path $temporaryRoot 'invoke-pester.ps1'
            $runnerText = @'
$ErrorActionPreference = 'Stop'
Import-Module Pester -MinimumVersion 6.3.0 -ErrorAction Stop
$configurationData = Import-PowerShellDataFile -LiteralPath (Join-Path $PSScriptRoot 'Pester.config.psd1')
$configuration = [PesterConfiguration]$configurationData
Invoke-Pester -Configuration $configuration
'@
            [IO.File]::WriteAllText($runner, $runnerText, [Text.UTF8Encoding]::new($false))
            $pwsh = (Get-Command pwsh -ErrorAction Stop).Source
            $process = Invoke-ApplicationEvidenceProcess -Command $pwsh -Arguments @('-NoProfile','-File',$runner) -WorkingDirectory $temporaryRoot -ProcessInvoker $ProcessInvoker
            $testResultPath = Join-Path $temporaryRoot 'TestResults/pester.xml'
            $coveragePath = Join-Path $temporaryRoot 'coverage.xml'
            if (Test-Path -LiteralPath $testResultPath) {
                $tests = Get-ApplicationTestMetricsFromNUnit -Path $testResultPath
                foreach ($name in @('TestsDiscovered','TestsRun','TestsPassed','TestsFailed','TestsSkipped','TestsNotRun')) { $result[$name.Substring(0,1).ToLowerInvariant() + $name.Substring(1)] = [int]$tests.$name }
                $result.rawReports['pesterNUnit'] = Save-ApplicationEvidenceRawReport -SourcePath $testResultPath -EvidenceDirectory $evidenceRoot -Label 'pester-nunit'
            }
            else { throw 'Pester did not emit the configured NUnit result file.' }
            if (Test-Path -LiteralPath $coveragePath) {
                $coverage = Get-ApplicationCoverageMetricsFromJaCoCo -Path $coveragePath
                $result.otherMeasuredCoverage = @{ instructionsCovered=$coverage.CoverageInstructionsCovered; instructionsTotal=$coverage.CoverageInstructionsTotal; linesCovered=$coverage.CoverageLinesCovered; linesTotal=$coverage.CoverageLinesTotal; methodsCovered=$coverage.CoverageMethodsCovered; methodsTotal=$coverage.CoverageMethodsTotal }
                $result.unmeasurableCoverage = @($coverage.UnmeasurableCoverageIndicators)
                $result.rawReports['pesterCoverage'] = Save-ApplicationEvidenceRawReport -SourcePath $coveragePath -EvidenceDirectory $evidenceRoot -Label 'pester-coverage'
            }
            else { throw 'Pester did not emit its coverage XML.' }
            if ($process.ExitCode -ne 0 -or $result.testsFailed -gt 0 -or $result.testsSkipped -gt 0 -or $result.testsNotRun -gt 0 -or $result.testsDiscovered -eq 0 -or $result.testsRun -ne $result.testsDiscovered) { $result.reasons += 'Pester reported a failed, skipped, unrun, or undiscovered required test.'; $result.status = 'failed' }
            elseif ($coverage.CoverageInstructionsCovered -ne $coverage.CoverageInstructionsTotal -or $coverage.CoverageLinesCovered -ne $coverage.CoverageLinesTotal -or $coverage.CoverageMethodsCovered -ne $coverage.CoverageMethodsTotal) { $result.reasons += 'Pester measured instruction, line, or method coverage is incomplete.'; $result.status = 'blocked' }
            else { $result.status = 'pass' }
            $result.tool = 'Pester'; $result.toolVersion = $pester.Version.ToString()
        }
        else {
            $projectRoot = $fixtureSource
            $package = Join-Path $projectRoot 'package.json'; $lock = Join-Path $projectRoot 'package-lock.json'
            if (-not (Test-Path $package -PathType Leaf) -or -not (Test-Path $lock -PathType Leaf)) { throw 'Playwright fixture must contain its package lock and package manifest.' }
            $result.targetFiles += @((Get-ChildItem -LiteralPath $projectRoot -File -Recurse | ForEach-Object { [IO.Path]::GetRelativePath($repo, $_.FullName).Replace('\','/') }))
            $result.targetFiles = @($result.targetFiles | Sort-Object -Unique)
            $copyRoot = Join-Path $temporaryRoot 'project'
            Copy-Item -LiteralPath $projectRoot -Destination $copyRoot -Recurse -Force
            $configName = [IO.Path]::GetFileName($configSource)
            Copy-Item -LiteralPath $configSource -Destination (Join-Path $copyRoot $configName) -Force
            $node = (Get-Command node -ErrorAction Stop).Source
            $npmPath = (Get-Command npm.cmd -ErrorAction Stop).Source
            $npmCli = Join-Path (Split-Path $npmPath -Parent) 'node_modules/npm/bin/npm-cli.js'
            if (-not (Test-Path -LiteralPath $npmCli -PathType Leaf)) { throw 'npm CLI JavaScript entry point is unavailable.' }
            $consumerEnvironment = @{ npm_config_cache=(Join-Path $temporaryRoot 'npm-cache'); PLAYWRIGHT_BROWSERS_PATH=(Join-Path $temporaryRoot 'playwright-browsers') }
            $install = Invoke-ApplicationEvidenceProcess -Command $node -Arguments @($npmCli,'ci') -WorkingDirectory $copyRoot -Environment $consumerEnvironment -ProcessInvoker $ProcessInvoker
            if ($install.ExitCode -ne 0) { throw "npm ci failed in the isolated sample: $($install.Error)" }
            $playwrightCli = Join-Path $copyRoot 'node_modules/@playwright/test/cli.js'
            $setup = Invoke-ApplicationEvidenceProcess -Command $node -Arguments @($playwrightCli,'install','chromium') -WorkingDirectory $copyRoot -Environment $consumerEnvironment -ProcessInvoker $ProcessInvoker
            if ($setup.ExitCode -ne 0) { throw "Playwright Chromium installation/check failed: $($setup.Error)" }
            $jsonPath = Join-Path $copyRoot 'application-test-results.json'
            $runEnvironment = @{} + $consumerEnvironment
            $runEnvironment.PLAYWRIGHT_JSON_OUTPUT_FILE = $jsonPath
            $run = Invoke-ApplicationEvidenceProcess -Command $node -Arguments @($playwrightCli,'test','--reporter=json',"--config=$configName") -WorkingDirectory $copyRoot -Environment $runEnvironment -ProcessInvoker $ProcessInvoker
            if (-not (Test-Path -LiteralPath $jsonPath -PathType Leaf)) { throw 'Playwright did not emit its JSON reporter output.' }
            $json = [IO.File]::ReadAllText($jsonPath, [Text.UTF8Encoding]::new($false, $true))
            $tests = Get-PlaywrightTestMetricsFromJson -Json $json
            foreach ($name in @('TestsDiscovered','TestsRun','TestsPassed','TestsFailed','TestsSkipped','TestsNotRun')) { $result[$name.Substring(0,1).ToLowerInvariant() + $name.Substring(1)] = [int]$tests.$name }
            $result.rawReports['playwrightJson'] = Save-ApplicationEvidenceRawReport -SourcePath $jsonPath -EvidenceDirectory $evidenceRoot -Label 'playwright-json'
            $result.toolVersion = $tests.PlaywrightVersion
            $result.unmeasurableCoverage = @('statements','branches','functions')
            if ($run.ExitCode -ne 0 -or $result.testsFailed -gt 0 -or $result.testsSkipped -gt 0 -or $result.testsNotRun -gt 0 -or $result.testsDiscovered -eq 0 -or $result.testsRun -eq 0) { $result.reasons += 'Playwright reported a failed, skipped, unrun, or undiscovered required test.'; $result.status = 'failed' }
            else { $result.reasons += 'Playwright test results do not measure statement, branch, or function coverage; no coverage collector is configured in the locked sample.'; $result.status = 'blocked' }
            $result.tool = 'Playwright Test'
        }
    }
    catch {
        $result.status = 'failed'
        $result.reasons += $_.Exception.Message
    }
    finally {
        $result.completedAtUtc = [DateTime]::UtcNow.ToString('O')
        if (Test-Path -LiteralPath $temporaryRoot) { Remove-Item -LiteralPath $temporaryRoot -Recurse -Force -ErrorAction SilentlyContinue }
    }
    if ($result.targetFiles.Count -gt 0 -and (Test-Path -LiteralPath $repo -PathType Container)) {
        try {
            $finalState = Get-ApplicationEvidenceRepositoryState -RepositoryRoot $repo -ExpectedCommit $ExpectedCommit -TargetPaths $result.targetFiles
            $result.worktreeHead = $finalState.Head
            $result.worktreeCleanAtEnd = $finalState.IsClean
            $result.targetFilesMatchCommit = $finalState.PathsMatch
            foreach ($pathFailure in $finalState.PathFailures) { $result.reasons += $pathFailure }
            if ($finalState.Head -cne $ExpectedCommit) { $result.reasons += 'Repository HEAD changed during the consumer run.' }
            if (-not $finalState.IsClean) { $result.reasons += 'Repository worktree was not clean at completion.' }
            if (-not $finalState.PathsMatch) { $result.reasons += 'One or more tested files were not identical to the expected commit.' }
            if (-not $finalState.IsValid -and $result.status -ne 'failed') { $result.status = 'blocked' }
        }
        catch { $result.status = 'blocked'; $result.reasons += "Unable to validate repository evidence state: $($_.Exception.Message)" }
    }
    $requiredCoverageMeasured = $null -ne $result.coverageStatementsCovered -and $null -ne $result.coverageStatementsTotal -and $null -ne $result.coverageBranchesCovered -and $null -ne $result.coverageBranchesTotal -and $null -ne $result.coverageFunctionsCovered -and $null -ne $result.coverageFunctionsTotal
    $requiredCoverageComplete = $requiredCoverageMeasured -and $result.coverageStatementsTotal -gt 0 -and $result.coverageBranchesTotal -gt 0 -and $result.coverageFunctionsTotal -gt 0 -and $result.coverageStatementsCovered -eq $result.coverageStatementsTotal -and $result.coverageBranchesCovered -eq $result.coverageBranchesTotal -and $result.coverageFunctionsCovered -eq $result.coverageFunctionsTotal
    if ($result.status -eq 'pass' -and -not $requiredCoverageComplete) { $result.status = 'blocked'; $result.reasons += 'Required statement, branch, and function coverage is incomplete or unmeasured.' }
    $metrics = [ordered]@{
        testsDiscovered=$result.testsDiscovered; testsRun=$result.testsRun; testsPassed=$result.testsPassed; testsFailed=$result.testsFailed
        testsSkipped=$result.testsSkipped; testsNotRun=$result.testsNotRun
        coverageStatementsCovered=$result.coverageStatementsCovered; coverageStatementsTotal=$result.coverageStatementsTotal
        coverageBranchesCovered=$result.coverageBranchesCovered; coverageBranchesTotal=$result.coverageBranchesTotal
        coverageFunctionsCovered=$result.coverageFunctionsCovered; coverageFunctionsTotal=$result.coverageFunctionsTotal
    }
    if ($Kind -eq 'Pester' -and $result.otherMeasuredCoverage.Count -gt 0) {
        $metrics = [ordered]@{ testsDiscovered=$result.testsDiscovered; testsRun=$result.testsRun; testsPassed=$result.testsPassed; testsFailed=$result.testsFailed }
        foreach ($key in $result.otherMeasuredCoverage.Keys) { $metrics[$key] = $result.otherMeasuredCoverage[$key] }
    }
    if ($result.status -eq 'pass') {
        foreach ($path in $result.targetFiles) { $result.results += [ordered]@{ path=$path; commit=$ExpectedCommit; runId=$ExpectedRunId; generatedAtUtc=$result.completedAtUtc; methodId='application-quality'; tool=$result.tool; toolVersion=$result.toolVersion; result='pass'; metrics=$metrics; rawReports=$result.rawReports } }
    }
    else {
        $result.failures += [ordered]@{ methodId='application-quality'; kind=$Kind; commit=$ExpectedCommit; runId=$ExpectedRunId; targetFiles=$result.targetFiles; result=$result.status; reasons=@($result.reasons); metrics=$metrics; rawReports=$result.rawReports }
    }
    if ($evidenceRoot -and (Test-Path -LiteralPath $evidenceRoot -PathType Container)) {
        $safeRunId = [regex]::Replace($ExpectedRunId, '[^A-Za-z0-9._-]', '_')
        if ([string]::IsNullOrWhiteSpace($safeRunId)) { $safeRunId = [guid]::NewGuid().ToString('N') }
        $safeKind = $Kind.ToLowerInvariant()
        $reportPath = Join-Path $evidenceRoot ("application-quality-$safeRunId-$safeKind-$([guid]::NewGuid().ToString('N')).json")
        [IO.File]::WriteAllText($reportPath, (ConvertTo-Json -InputObject ([ordered]@{ schemaVersion=1; status=$(if($result.status -eq 'pass'){'complete'}else{'partial'}); commit=$ExpectedCommit; runId=$ExpectedRunId; startedAtUtc=$started; completedAtUtc=$result.completedAtUtc; results=@($result.results); failures=@($result.failures) }) -Depth 14), [Text.UTF8Encoding]::new($false))
        $result.reportPath = $reportPath
    }
    return [pscustomobject]$result
}

Export-ModuleMember -Function Invoke-TemplateApplicationEvidence
