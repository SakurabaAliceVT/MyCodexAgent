Set-StrictMode -Version Latest

Import-Module (Join-Path $PSScriptRoot 'TemplateConfigurationEvidence.psm1') -Force
$applicationEvidencePath = Join-Path $PSScriptRoot 'TemplateApplicationEvidence.psm1'
if (Test-Path -LiteralPath $applicationEvidencePath -PathType Leaf) {
    Import-Module $applicationEvidencePath -Force
}

function Invoke-TemplateConsumerProcess {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Command, [Parameter(Mandatory)][string[]]$Arguments, [hashtable]$Environment = @{})

    $start = [Diagnostics.ProcessStartInfo]::new()
    $start.FileName = $Command
    $start.UseShellExecute = $false
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    foreach ($argument in $Arguments) { $null = $start.ArgumentList.Add($argument) }
    foreach ($name in $Environment.Keys) { $start.Environment[[string]$name] = [string]$Environment[$name] }
    $process = [Diagnostics.Process]::Start($start)
    $stdoutTask = $process.StandardOutput.ReadToEndAsync()
    $stderrTask = $process.StandardError.ReadToEndAsync()
    $process.WaitForExit()
    return [pscustomobject]@{ ExitCode = $process.ExitCode; Output = $stdoutTask.GetAwaiter().GetResult(); Error = $stderrTask.GetAwaiter().GetResult() }
}

function Get-TemplateMarkdownMeasurement {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$RepositoryRoot, [Parameter(Mandatory)][string]$RelativePath, [Parameter(Mandatory)][System.Collections.Generic.HashSet[string]]$TrackedPaths)

    $source = Join-Path $RepositoryRoot $RelativePath
    if (-not (Test-Path -LiteralPath $source -PathType Leaf)) { throw "Markdown source is missing: $RelativePath" }
    $document = ConvertFrom-Markdown -Path $source
    $localChecked = 0
    $broken = [Collections.Generic.List[string]]::new()
    $headingsFound = @([Markdig.Syntax.MarkdownObjectExtensions]::Descendants($document.Tokens) | Where-Object { $_ -is [Markdig.Syntax.HeadingBlock] }).Count
    $root = [IO.Path]::GetFullPath($RepositoryRoot).TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
    $parent = Split-Path -Parent $source
    $links = @([Markdig.Syntax.MarkdownObjectExtensions]::Descendants($document.Tokens) | Where-Object { $_ -is [Markdig.Syntax.Inlines.LinkInline] })
    foreach ($link in $links) {
        $url = [string]$link.Url
        if ([string]::IsNullOrWhiteSpace($url) -or $url.StartsWith('#', [StringComparison]::Ordinal)) { continue }
        $uri = $null
        if ([Uri]::TryCreate($url, [UriKind]::Absolute, [ref]$uri) -or $url.StartsWith('//', [StringComparison]::Ordinal)) { continue }
        $targetText = ($url -split '[?#]', 2)[0]
        if ([string]::IsNullOrWhiteSpace($targetText)) { continue }
        $targetText = [Uri]::UnescapeDataString($targetText).Replace('/', [IO.Path]::DirectorySeparatorChar)
        $resolved = if ([IO.Path]::IsPathRooted($targetText)) { [IO.Path]::GetFullPath((Join-Path $RepositoryRoot $targetText.TrimStart([IO.Path]::DirectorySeparatorChar))) } else { [IO.Path]::GetFullPath((Join-Path $parent $targetText)) }
        $localChecked++
        if (-not $resolved.StartsWith($root, [StringComparison]::OrdinalIgnoreCase)) {
            $broken.Add($url)
            continue
        }
        $resolvedRelative = [IO.Path]::GetRelativePath($RepositoryRoot, $resolved).Replace('\', '/')
        if (-not (Test-Path -LiteralPath $resolved -PathType Leaf) -or -not $TrackedPaths.Contains($resolvedRelative)) { $broken.Add($url) }
    }
    return [pscustomobject]@{ MarkdownParsed = 1; MarkdownHeadingsFound = $headingsFound; LocalLinksChecked = $localChecked; LocalLinksBroken = $broken.Count; BrokenTargets = @($broken) }
}

function Get-IgnorePatternProbePath {
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Pattern)

    $normalized = $Pattern.Trim()
    if ([string]::IsNullOrWhiteSpace($normalized) -or $normalized.StartsWith('#', [StringComparison]::Ordinal) -or $normalized.StartsWith('!', [StringComparison]::Ordinal)) { return $null }
    $directoryPattern = $normalized.EndsWith('/', [StringComparison]::Ordinal)
    $normalized = $normalized.TrimStart('/').TrimEnd('/')
    $normalized = [regex]::Replace($normalized, '\[([^\]]+)\]', { param($match) $match.Groups[1].Value.Substring(0, 1) })
    $normalized = $normalized.Replace('*', 'sample').Replace('?', 'x').Replace('\', '')
    if ([string]::IsNullOrWhiteSpace($normalized)) { return $null }
    if ($directoryPattern) { return "$normalized/__consumer_probe__.tmp" }
    return $normalized
}

function Get-GitIgnoreMeasurement {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$FragmentPath, [Parameter(Mandatory)][string]$ScratchRoot)

    $null = New-Item -ItemType Directory -Path $ScratchRoot -Force
    $git = Invoke-TemplateConsumerProcess -Command 'git' -Arguments @('-C', $ScratchRoot, 'init', '--quiet')
    if ($git.ExitCode -ne 0) { throw "Git could not initialize disposable repository: $($git.Error)" }
    Copy-Item -LiteralPath $FragmentPath -Destination (Join-Path $ScratchRoot '.gitignore')
    $patterns = [IO.File]::ReadAllLines($FragmentPath, [Text.UTF8Encoding]::new($false, $true))
    $ignored = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $retained = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($pattern in $patterns) {
        $probe = Get-IgnorePatternProbePath -Pattern $pattern
        if ($null -ne $probe) { $null = $ignored.Add($probe) }
        if ($pattern.Trim().StartsWith('!', [StringComparison]::Ordinal)) {
            $retainedProbe = Get-IgnorePatternProbePath -Pattern $pattern.Trim().Substring(1)
            if ($null -ne $retainedProbe) { $null = $retained.Add($retainedProbe) }
        }
    }
    if ($ignored.Count -eq 0) { throw 'Ignore fragment has no positive pattern that can be tested.' }
    $retainedProbe = '__mycodexagent_consumer_retained__.txt'
    $null = $retained.Add($retainedProbe)
    foreach ($relative in @($ignored) + @($retained)) {
        $path = Join-Path $ScratchRoot $relative
        $null = New-Item -ItemType Directory -Path (Split-Path -Parent $path) -Force
        [IO.File]::WriteAllText($path, 'isolated consumer probe', [Text.UTF8Encoding]::new($false))
    }
    $ignoredObserved = 0
    foreach ($relative in $ignored) {
        $probe = Invoke-TemplateConsumerProcess -Command 'git' -Arguments @('-C', $ScratchRoot, 'check-ignore', '--no-index', '--quiet', '--', $relative)
        if ($probe.ExitCode -eq 0) { $ignoredObserved++ }
    }
    $null = Invoke-TemplateConsumerProcess -Command 'git' -Arguments @('-C', $ScratchRoot, 'add', '--', $retainedProbe)
    $retainedObserved = 0
    foreach ($relative in $retained) {
        $probe = Invoke-TemplateConsumerProcess -Command 'git' -Arguments @('-C', $ScratchRoot, 'check-ignore', '--no-index', '--quiet', '--', $relative)
        if ($probe.ExitCode -eq 1) { $retainedObserved++ }
    }
    $trackedIgnored = Invoke-TemplateConsumerProcess -Command 'git' -Arguments @('-C', $ScratchRoot, 'ls-files', '--cached', '--ignored', '--exclude-standard')
    if ($trackedIgnored.ExitCode -ne 0) { throw 'Git could not enumerate tracked ignored probes.' }
    return [pscustomobject]@{
        IgnoredPathsExpected = $ignored.Count
        IgnoredPathsObserved = $ignoredObserved
        RetainedPathsExpected = $retained.Count
        RetainedPathsObserved = $retainedObserved
        UnexpectedTrackedPaths = @($trackedIgnored.Output -split "`r?`n" | Where-Object { $_ }).Count
        ProbePaths = @($ignored) + @($retained)
    }
}

function Get-DockerIgnoreMeasurement {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$RepositoryRoot, [Parameter(Mandatory)][string]$RelativePath, [Parameter(Mandatory)][string]$ScratchRoot)

    $sampleRoot = Join-Path $RepositoryRoot 'docs/verification/samples/frameworks/docker'
    $context = Join-Path $ScratchRoot 'context'
    $null = New-Item -ItemType Directory -Path $context -Force
    Copy-Item -LiteralPath (Join-Path $RepositoryRoot $RelativePath) -Destination (Join-Path $context '.dockerignore')
    Copy-Item -LiteralPath (Join-Path $sampleRoot 'Dockerfile') -Destination (Join-Path $context 'Dockerfile')
    Copy-Item -LiteralPath (Join-Path $sampleRoot '.env') -Destination (Join-Path $context '.env')
    Copy-Item -LiteralPath (Join-Path $sampleRoot 'visible.txt') -Destination (Join-Path $context 'visible.txt')
    $version = Invoke-TemplateConsumerProcess -Command 'docker' -Arguments @('version', '--format', '{{.Client.Version}}')
    if ($version.ExitCode -ne 0 -or [string]::IsNullOrWhiteSpace($version.Output)) { throw 'Docker client version is unavailable.' }
    $image = 'mycodexagent-template-' + [guid]::NewGuid().ToString('N')
    $container = $null
    try {
        $build = Invoke-TemplateConsumerProcess -Command 'docker' -Arguments @('build', '--tag', $image, $context)
        if ($build.ExitCode -ne 0) { throw "Docker could not consume the isolated ignore fixture: $($build.Error)" }
        $created = Invoke-TemplateConsumerProcess -Command 'docker' -Arguments @('create', $image)
        if ($created.ExitCode -ne 0) { throw "Docker could not create the isolated fixture container: $($created.Error)" }
        $container = $created.Output.Trim()
        $visiblePath = Join-Path $ScratchRoot 'visible-output.txt'
        $visibleCopy = Invoke-TemplateConsumerProcess -Command 'docker' -Arguments @('cp', "$container`:/context/visible.txt", $visiblePath)
        if ($visibleCopy.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $visiblePath -PathType Leaf) -or (Get-Content -LiteralPath $visiblePath -Raw) -notmatch 'public fixture') { throw 'Docker did not retain the visible fixture.' }
        $envPath = Join-Path $ScratchRoot 'unexpected-env-output.txt'
        $envCopy = Invoke-TemplateConsumerProcess -Command 'docker' -Arguments @('cp', "$container`:/context/.env", $envPath)
        if ($envCopy.ExitCode -eq 0 -or (Test-Path -LiteralPath $envPath -PathType Leaf)) { throw 'Docker unexpectedly retained the excluded .env fixture.' }
        return [pscustomobject]@{ IgnoredPathsExpected = 1; IgnoredPathsObserved = 1; RetainedPathsExpected = 1; RetainedPathsObserved = 1; UnexpectedTrackedPaths = 0; ClientVersion = $version.Output.Trim() }
    }
    finally {
        if ($container) { $null = Invoke-TemplateConsumerProcess -Command 'docker' -Arguments @('rm', '--force', $container) }
        $null = Invoke-TemplateConsumerProcess -Command 'docker' -Arguments @('image', 'rm', '--force', $image)
    }
}

function Get-ComposeDotEnvMeasurement {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$RepositoryRoot, [Parameter(Mandatory)][string]$RelativePath, [Parameter(Mandatory)][string]$ScratchRoot)

    $docker = Get-Command docker -ErrorAction SilentlyContinue
    if (-not $docker) { throw 'Docker Compose consumer is unavailable.' }
    $project = Join-Path $ScratchRoot 'compose-project'
    $null = New-Item -ItemType Directory -Path $project -Force
    Copy-Item -LiteralPath (Join-Path $RepositoryRoot $RelativePath) -Destination (Join-Path $project '.env')
    $composePath = Join-Path $project 'compose.yaml'
    [IO.File]::WriteAllText($composePath, "services:`n  probe:`n    image: scratch`n    env_file:`n      - .env`n", [Text.UTF8Encoding]::new($false))
    $version = Invoke-TemplateConsumerProcess -Command 'docker' -Arguments @('compose', 'version', '--short')
    if ($version.ExitCode -ne 0 -or [string]::IsNullOrWhiteSpace($version.Output)) { throw 'Docker Compose version is unavailable.' }
    $config = Invoke-TemplateConsumerProcess -Command 'docker' -Arguments @('compose', '-f', $composePath, 'config', '--format', 'json')
    if ($config.ExitCode -ne 0) { throw "Docker Compose could not consume the dotenv fixture: $($config.Error)" }
    $parsed = $config.Output | ConvertFrom-Json -AsHashtable -ErrorAction Stop
    $value = [string]$parsed.services.probe.environment.SAMPLE_SECRET
    $sampleValue = (Get-Content -LiteralPath (Join-Path $RepositoryRoot $RelativePath) -Raw).Trim().Substring('SAMPLE_SECRET='.Length)
    if ($value -cne $sampleValue) { throw 'Docker Compose did not load the expected fixture variable.' }
    return [pscustomobject]@{ ToolVersion = $version.Output.Trim(); ObservedVariableNames = @('SAMPLE_SECRET'); AssertionPassed = 1 }
}

function Get-TextFixtureMeasurement {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)

    $content = Get-Content -LiteralPath $Path -Raw -Encoding utf8
    if ($content -notmatch 'public fixture') { throw 'Text fixture content does not satisfy its consumer assertion.' }
    return [pscustomobject]@{ ConsumerLoaded = 1; ConsumerAssertionsPassed = 1; ConsumerAssertionsFailed = 0 }
}

function Get-GoEnvironmentFixtureMeasurement {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)

    $go = Get-Command go -ErrorAction SilentlyContinue
    if (-not $go) { throw 'Go consumer is unavailable; no fixture pass result can be emitted.' }
    $values = ConvertFrom-StringData -StringData ([IO.File]::ReadAllText($Path, [Text.UTF8Encoding]::new($false, $true))) -ErrorAction Stop
    if (-not $values.ContainsKey('GOTOOLCHAIN')) { throw 'Go environment fixture has no GOTOOLCHAIN setting.' }
    $consumed = Invoke-TemplateConsumerProcess -Command $go.Source -Arguments @('env','GOTOOLCHAIN') -Environment @{ GOTOOLCHAIN=[string]$values.GOTOOLCHAIN }
    if ($consumed.ExitCode -ne 0 -or $consumed.Output.Trim() -cne [string]$values.GOTOOLCHAIN) { throw "Go rejected the environment fixture: $($consumed.Error)" }
    $version = Invoke-TemplateConsumerProcess -Command $go.Source -Arguments @('version')
    if ($version.ExitCode -ne 0) { throw 'Go version could not be determined after consuming the fixture.' }
    return [pscustomobject]@{ ToolVersion = ($version.Output -split '\s+')[2]; ConsumerLoaded = 1; ConsumerAssertionsPassed = 1; ConsumerAssertionsFailed = 0; VariableNames = @('GOTOOLCHAIN') }
}

function Invoke-TemplateConsumerEvidence {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$EvidenceDirectory,
        [Parameter(Mandatory)][string]$ExpectedCommit,
        [Parameter(Mandatory)][string]$ExpectedRunId,
        [string[]]$ExpectedPaths = @(),
        [scriptblock]$RepositoryStateProvider
    )

    if ($ExpectedCommit -notmatch '^[0-9a-f]{40}$' -or [string]::IsNullOrWhiteSpace($ExpectedRunId)) { throw 'A full lowercase commit and nonempty run identifier are required.' }
    $head = (& git -C $RepositoryRoot rev-parse HEAD 2>$null | Out-String).Trim()
    if ($LASTEXITCODE -ne 0 -or $head -cne $ExpectedCommit) { throw 'Repository HEAD does not match the requested template evidence commit.' }
    $worktree = if ($RepositoryStateProvider) { & $RepositoryStateProvider $RepositoryRoot } else {
        $status = Invoke-TemplateConsumerProcess -Command 'git' -Arguments @('-C', $RepositoryRoot, 'status', '--porcelain=v1', '--untracked-files=all')
        [pscustomobject]@{ IsClean=($status.ExitCode -eq 0 -and [string]::IsNullOrWhiteSpace($status.Output)); Commit=$head; ChangedPaths=@($status.Output -split "`r?`n" | Where-Object { $_ }) }
    }
    if (-not $worktree.IsClean -or $worktree.Commit -cne $ExpectedCommit) { throw 'A clean worktree at the expected commit is required for template evidence.' }
    $startedAtUtc = [DateTime]::UtcNow.ToString('O')
    $null = New-Item -ItemType Directory -Path $EvidenceDirectory -Force
    $rawRoot = Join-Path $EvidenceDirectory 'raw'
    $null = New-Item -ItemType Directory -Path $rawRoot -Force
    $contractPath = Join-Path $RepositoryRoot 'docs/verification/templateVerificationContracts.csv'
    $contracts = @(Import-Csv -LiteralPath $contractPath -ErrorAction Stop | Where-Object method_id -in @('markdown-reference','ignore-semantics','fixture-consumer','consumer-configuration','application-quality'))
    if ($ExpectedPaths.Count -gt 0) { $contracts = @($contracts | Where-Object path -in $ExpectedPaths) }
    $trackedSet = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $trackedResult = Invoke-TemplateConsumerProcess -Command 'git' -Arguments @('-C', $RepositoryRoot, 'ls-files')
    if ($trackedResult.ExitCode -ne 0) { throw 'Git could not enumerate paths for template consumer validation.' }
    foreach ($path in ($trackedResult.Output -split "`r?`n" | Where-Object { $_ })) { $null = $trackedSet.Add($path.Replace('\', '/')) }
    $results = [Collections.Generic.List[object]]::new()
    $failures = [Collections.Generic.List[object]]::new()
    $applicationEvidenceCache = @{}
    foreach ($contract in $contracts) {
        $relative = ([string]$contract.path).Replace('\', '/')
        if (-not $trackedSet.Contains($relative)) { $failures.Add([pscustomobject]@{ Path=$relative; Reason='Target is not in the Git index.' }); continue }
        $scratchRoot = Join-Path ([IO.Path]::GetTempPath()) ('MyCodexAgent-template-consumer-' + [guid]::NewGuid().ToString('N'))
        try {
            $metrics = $null
            $tool = $null
            $version = $null
            $used = $null
            $observations = @{}
            switch ([string]$contract.method_id) {
                'consumer-configuration' {
                    if ($relative -in @('docs/verification/samples/frameworks/playwright/playwright.config.ts', 'templates/frameworks/playwright/playwright.config.ts')) {
                        $fixturePath = 'docs/verification/samples/frameworks/playwright'
                        $cacheKey = "Playwright|$relative|$fixturePath"
                        if ($applicationEvidenceCache.ContainsKey($cacheKey)) { $used = $applicationEvidenceCache[$cacheKey] }
                        else {
                            $used = Invoke-TemplateApplicationEvidence -Kind Playwright -RepositoryRoot $RepositoryRoot -ConfigurationPath $relative -FixturePath $fixturePath -ExpectedCommit $ExpectedCommit -ExpectedRunId $ExpectedRunId -EvidenceDirectory $EvidenceDirectory
                            $applicationEvidenceCache[$cacheKey] = $used
                        }
                        $probe = $used.configurationProbe
                        if ($used.status -cne 'pass' -or $used.testsDiscovered -le 0 -or $used.testsRun -ne $used.testsDiscovered -or
                            $used.testsPassed -ne $used.testsRun -or $used.testsFailed -ne 0 -or -not $used.rawReports.playwrightJson -or
                            $null -eq $probe -or $probe.name -cne 'playwright.config.ts' -or (($probe['positiveExitCode'] -isnot [int] -and $probe['positiveExitCode'] -isnot [long]) -or $probe['positiveExitCode'] -ne 0) -or
                            $null -eq $probe['negativeExitCode'] -or (($probe['negativeExitCode'] -isnot [int] -and $probe['negativeExitCode'] -isnot [long]) -or $probe['negativeExitCode'] -eq 0) -or
                            [string]$probe.diagnostic -notmatch 'SyntaxError|Unexpected end|Unexpected token|Transform failed') {
                            throw 'Playwright configuration did not pass positive and negative consumer checks.'
                        }
                        $tool = $used.tool
                        $version = $used.toolVersion
                        $metrics = @{ syntaxParsePassed=1; consumerLoadPassed=1; consumerAssertionsPassed=2; consumerAssertionsFailed=0 }
                        $observations = @{ configurationProbe=$probe; rawReports=$used.rawReports; targetFiles=@($used.targetFiles) }
                    }
                    else {
                        $used = Get-TemplateConfigurationEvidence -RepositoryRoot $RepositoryRoot -RelativePath $relative -ScratchRoot $scratchRoot
                        $tool = $used.tool
                        $version = $used.toolVersion
                        $metrics = $used.metrics
                        $observations = $used.observations
                    }
                    if ($metrics.syntaxParsePassed -ne 1 -or $metrics.consumerLoadPassed -ne 1 -or $metrics.consumerAssertionsPassed -le 0 -or $metrics.consumerAssertionsFailed -ne 0) { throw 'Configuration did not pass its consumer assertions.' }
                }
                'application-quality' {
                    if (-not (Get-Command Invoke-TemplateApplicationEvidence -ErrorAction SilentlyContinue)) { throw 'Application-quality consumer is not implemented.' }
                    $kind = $null
                    $configurationPath = $null
                    $fixturePath = $null
                    if ($relative.StartsWith('docs/verification/samples/frameworks/pester/', [StringComparison]::OrdinalIgnoreCase)) {
                        $kind = 'Pester'; $configurationPath = 'docs/verification/samples/frameworks/pester/Pester.config.psd1'; $fixturePath = 'docs/verification/samples/frameworks/pester'
                    }
                    elseif ($relative.StartsWith('templates/frameworks/pester/', [StringComparison]::OrdinalIgnoreCase)) {
                        $kind = 'Pester'; $configurationPath = 'templates/frameworks/pester/Pester.config.psd1'; $fixturePath = 'docs/verification/samples/frameworks/pester'
                    }
                    elseif ($relative.StartsWith('docs/verification/samples/languages/powerShell/', [StringComparison]::OrdinalIgnoreCase) -or $relative.StartsWith('templates/languages/powerShell/', [StringComparison]::OrdinalIgnoreCase)) {
                        $kind = 'Pester'; $configurationPath = 'templates/frameworks/pester/Pester.config.psd1'; $fixturePath = 'docs/verification/samples/languages/powerShell'
                    }
                    elseif ($relative.StartsWith('docs/verification/samples/frameworks/playwright/', [StringComparison]::OrdinalIgnoreCase)) {
                        $kind = 'Playwright'; $configurationPath = 'docs/verification/samples/frameworks/playwright/playwright.config.ts'; $fixturePath = 'docs/verification/samples/frameworks/playwright'
                    }
                    elseif ($relative.StartsWith('templates/frameworks/playwright/', [StringComparison]::OrdinalIgnoreCase)) {
                        $kind = 'Playwright'; $configurationPath = 'templates/frameworks/playwright/playwright.config.ts'; $fixturePath = 'docs/verification/samples/frameworks/playwright'
                    }
                    else { throw "No application-quality consumer mapping exists for: $relative" }
                    $cacheKey = "$kind|$configurationPath|$fixturePath"
                    if ($applicationEvidenceCache.ContainsKey($cacheKey)) { $used = $applicationEvidenceCache[$cacheKey] }
                    else {
                        $used = Invoke-TemplateApplicationEvidence -Kind $kind -RepositoryRoot $RepositoryRoot -ConfigurationPath $configurationPath -FixturePath $fixturePath -ExpectedCommit $ExpectedCommit -ExpectedRunId $ExpectedRunId -EvidenceDirectory $EvidenceDirectory
                        $applicationEvidenceCache[$cacheKey] = $used
                    }
                    $tool = [string]$used.tool
                    $version = [string]$used.toolVersion
                    $observations = @{ applicationStatus=$used.status; targetFiles=@($used.targetFiles); reasons=@($used.reasons); rawReports=$used.rawReports }
                    $metrics = @{
                        testsDiscovered=$used.testsDiscovered; testsRun=$used.testsRun; testsPassed=$used.testsPassed; testsFailed=$used.testsFailed
                        coverageStatementsCovered=$used.coverageStatementsCovered; coverageStatementsTotal=$used.coverageStatementsTotal
                        coverageBranchesCovered=$used.coverageBranchesCovered; coverageBranchesTotal=$used.coverageBranchesTotal
                        coverageFunctionsCovered=$used.coverageFunctionsCovered; coverageFunctionsTotal=$used.coverageFunctionsTotal
                    }
                    if ($kind -eq 'Playwright' -and $relative -ceq 'docs/verification/samples/frameworks/playwright/tests/e2e/template.spec.ts') {
                        if ($used.status -cne 'pass' -or $used.testsDiscovered -le 0 -or $used.testsRun -ne $used.testsDiscovered -or
                            $used.testsPassed -ne $used.testsRun -or $used.testsFailed -ne 0 -or -not $used.rawReports.playwrightJson -or
                            $relative -cnotin $used.targetFiles) { throw 'Playwright test execution did not match the fixture.' }
                        $metrics = @{ testsDiscovered=$used.testsDiscovered; testsRun=$used.testsRun; testsPassed=$used.testsPassed; testsFailed=$used.testsFailed }
                    }
                    elseif ($kind -eq 'Pester' -and $used.otherMeasuredCoverage.Count -gt 0) {
                        $metrics = @{ testsDiscovered=$used.testsDiscovered; testsRun=$used.testsRun; testsPassed=$used.testsPassed; testsFailed=$used.testsFailed }
                        foreach ($key in $used.otherMeasuredCoverage.Keys) { $metrics[$key] = $used.otherMeasuredCoverage[$key] }
                        if ($used.status -cne 'pass' -or $metrics.testsDiscovered -le 0 -or $metrics.testsRun -ne $metrics.testsDiscovered -or $metrics.testsPassed -ne $metrics.testsRun -or $metrics.testsFailed -ne 0) { throw "Pester consumer failed: $($used.reasons -join '; ')" }
                        foreach ($metric in @('instructions','lines','methods')) {
                            if ($metrics["${metric}Total"] -le 0 -or $metrics["${metric}Covered"] -ne $metrics["${metric}Total"]) { throw "Pester coverage is incomplete: $metric" }
                        }
                    }
                    elseif ($used.status -cne 'pass' -or $metrics.testsDiscovered -le 0 -or $metrics.testsRun -le 0 -or $metrics.testsPassed -ne $metrics.testsRun -or $metrics.testsFailed -ne 0 -or $metrics.coverageStatementsTotal -le 0 -or $metrics.coverageStatementsCovered -ne $metrics.coverageStatementsTotal -or $metrics.coverageBranchesTotal -le 0 -or $metrics.coverageBranchesCovered -ne $metrics.coverageBranchesTotal -or $metrics.coverageFunctionsTotal -le 0 -or $metrics.coverageFunctionsCovered -ne $metrics.coverageFunctionsTotal) { throw "Application-quality consumer did not pass required tests and measured coverage: $($used.status); $(@($used.reasons) -join '; ')" }
                }
                'markdown-reference' {
                    $metrics = Get-TemplateMarkdownMeasurement -RepositoryRoot $RepositoryRoot -RelativePath $relative -TrackedPaths $trackedSet
                    $tool = 'PowerShell ConvertFrom-Markdown / Markdig'
                    $version = "$($PSVersionTable.PSVersion);$([Markdig.Markdown].Assembly.GetName().Version)"
                    $observations = @{ brokenTargets = @($metrics.BrokenTargets) }
                    $metrics = @{ markdownParsed=$metrics.MarkdownParsed; markdownHeadingsFound=$metrics.MarkdownHeadingsFound; localLinksChecked=$metrics.LocalLinksChecked; localLinksBroken=$metrics.LocalLinksBroken }
                    if ($metrics.markdownHeadingsFound -le 0 -or $metrics.localLinksBroken -ne 0) { throw 'Markdown did not pass parser, structure, and local-reference measurements.' }
                }
                'ignore-semantics' {
                    if ([IO.Path]::GetFileName($relative) -ceq '.dockerignore') {
                        $metrics = Get-DockerIgnoreMeasurement -RepositoryRoot $RepositoryRoot -RelativePath $relative -ScratchRoot $scratchRoot
                        $tool = 'Docker Engine build-context consumer'
                        $version = $metrics.ClientVersion
                        $observations = @{ visibleFileRetained=$true; dotenvFileExcluded=$true }
                        $metrics = @{ ignoredPathsExpected=$metrics.IgnoredPathsExpected; ignoredPathsObserved=$metrics.IgnoredPathsObserved; retainedPathsExpected=$metrics.RetainedPathsExpected; retainedPathsObserved=$metrics.RetainedPathsObserved; unexpectedTrackedPaths=$metrics.UnexpectedTrackedPaths }
                    }
                    else {
                        $metrics = Get-GitIgnoreMeasurement -FragmentPath (Join-Path $RepositoryRoot $relative) -ScratchRoot $scratchRoot
                        $tool = 'Git check-ignore / ls-files'
                        $gitVersion = Invoke-TemplateConsumerProcess -Command 'git' -Arguments @('--version')
                        $version = $gitVersion.Output.Trim()
                        $observations = @{ probePaths = @($metrics.ProbePaths) }
                        $metrics = @{ ignoredPathsExpected=$metrics.IgnoredPathsExpected; ignoredPathsObserved=$metrics.IgnoredPathsObserved; retainedPathsExpected=$metrics.RetainedPathsExpected; retainedPathsObserved=$metrics.RetainedPathsObserved; unexpectedTrackedPaths=$metrics.UnexpectedTrackedPaths }
                    }
                    if ($metrics.ignoredPathsExpected -le 0 -or $metrics.ignoredPathsObserved -ne $metrics.ignoredPathsExpected -or $metrics.retainedPathsExpected -le 0 -or $metrics.retainedPathsObserved -ne $metrics.retainedPathsExpected -or $metrics.unexpectedTrackedPaths -ne 0) { throw 'Ignore fragment did not pass its consumer probe set.' }
                }
                'fixture-consumer' {
                    if ($relative -ceq 'docs/verification/samples/frameworks/docker/.env') {
                        $used = Get-ComposeDotEnvMeasurement -RepositoryRoot $RepositoryRoot -RelativePath $relative -ScratchRoot $scratchRoot
                        $tool = 'Docker Compose dotenv consumer'
                        $version = $used.ToolVersion
                        $observations = @{ loadedVariableNames = @($used.ObservedVariableNames) }
                        $metrics = @{ consumerLoaded=1; consumerAssertionsPassed=$used.AssertionPassed; consumerAssertionsFailed=0 }
                    }
                    elseif ([IO.Path]::GetFileName($relative) -ceq 'go.env.example') {
                        $used = Get-GoEnvironmentFixtureMeasurement -Path (Join-Path $RepositoryRoot $relative)
                        $tool = 'Go environment consumer'
                        $version = $used.ToolVersion
                        $observations = @{ variableNames = @($used.VariableNames) }
                        $metrics = @{ consumerLoaded=$used.ConsumerLoaded; consumerAssertionsPassed=$used.ConsumerAssertionsPassed; consumerAssertionsFailed=$used.ConsumerAssertionsFailed }
                    }
                    else {
                        $used = Get-TextFixtureMeasurement -Path (Join-Path $RepositoryRoot $relative)
                        $tool = 'PowerShell Get-Content fixture consumer'
                        $version = $PSVersionTable.PSVersion.ToString()
                        $observations = @{ contentAssertionPassed=$true }
                        $metrics = @{ consumerLoaded=$used.ConsumerLoaded; consumerAssertionsPassed=$used.ConsumerAssertionsPassed; consumerAssertionsFailed=$used.ConsumerAssertionsFailed }
                    }
                    if ($metrics.consumerLoaded -ne 1 -or $metrics.consumerAssertionsPassed -le 0 -or $metrics.consumerAssertionsFailed -ne 0) { throw 'Fixture was not consumed successfully.' }
                }
            }
            if ($contract.method_id -ceq 'application-quality' -and $relative -match '\.Tests\.ps1$' -and $kind -eq 'Pester') {
                $metrics = @{ testsDiscovered=$used.testsDiscovered; testsRun=$used.testsRun; testsPassed=$used.testsPassed; testsFailed=$used.testsFailed }
            }
            $pathStream = [IO.MemoryStream]::new([Text.Encoding]::UTF8.GetBytes($relative))
            try { $pathDigest = (Get-FileHash -InputStream $pathStream -Algorithm SHA256).Hash.ToLowerInvariant() }
            finally { $pathStream.Dispose() }
            $rawName = 'raw/template-' + $pathDigest + '.json'
            $generatedAtUtc = [DateTime]::UtcNow.ToString('O')
            $raw = [ordered]@{ path=$relative; commit=$ExpectedCommit; runId=$ExpectedRunId; generatedAtUtc=$generatedAtUtc; methodId=$contract.method_id; tool=$tool; toolVersion=$version; result='pass'; metrics=$metrics; observations=$observations }
            $rawPath = Join-Path $EvidenceDirectory $rawName
            [IO.File]::WriteAllText($rawPath, (ConvertTo-Json -InputObject $raw -Depth 12), [Text.UTF8Encoding]::new($false))
            $row = [ordered]@{ path=$relative; commit=$ExpectedCommit; runId=$ExpectedRunId; generatedAtUtc=$generatedAtUtc; methodId=$contract.method_id; tool=$tool; toolVersion=$version; result='pass'; metrics=$metrics; rawReport=@{ path=$rawName.Replace('\','/'); sha256=(Get-FileHash -LiteralPath $rawPath -Algorithm SHA256).Hash.ToLowerInvariant() } }
            $results.Add($row)
        }
        catch {
            $failure = [ordered]@{ Path=$relative; Reason=$_.Exception.Message }
            if ($null -ne $used -and $null -ne $used.PSObject.Properties['status']) {
                $failure.applicationStatus = $used.status
                $failure.applicationReport = $used.reportPath
                $failure.rawReports = $used.rawReports
                $failure.metrics = @{
                    testsDiscovered=$used.testsDiscovered; testsRun=$used.testsRun; testsPassed=$used.testsPassed; testsFailed=$used.testsFailed
                    coverageStatementsCovered=$used.coverageStatementsCovered; coverageStatementsTotal=$used.coverageStatementsTotal
                    coverageBranchesCovered=$used.coverageBranchesCovered; coverageBranchesTotal=$used.coverageBranchesTotal
                    coverageFunctionsCovered=$used.coverageFunctionsCovered; coverageFunctionsTotal=$used.coverageFunctionsTotal
                }
            }
            $failures.Add([pscustomobject]$failure)
        }
        finally { if (Test-Path -LiteralPath $scratchRoot) { Remove-Item -LiteralPath $scratchRoot -Recurse -Force -ErrorAction SilentlyContinue } }
    }
    $normalizedExpectedPaths = @($ExpectedPaths | ForEach-Object { ([string]$_).Replace('\', '/') })
    $uniqueExpectedPaths = @($normalizedExpectedPaths | Sort-Object -Unique)
    $contractPaths = @($contracts | ForEach-Object { ([string]$_.path).Replace('\', '/') })
    $selectionIsExact = $normalizedExpectedPaths.Count -gt 0 -and
        $normalizedExpectedPaths.Count -eq $uniqueExpectedPaths.Count -and
        $contractPaths.Count -eq $uniqueExpectedPaths.Count -and
        @(Compare-Object $uniqueExpectedPaths @($contractPaths | Sort-Object -Unique)).Count -eq 0
    $selectionCompleted = $selectionIsExact -and $failures.Count -eq 0 -and $results.Count -eq $contracts.Count
    $reportStatus = if ($selectionCompleted) { 'complete' } else { 'partial' }
    $report = [ordered]@{ schemaVersion=1; status=$reportStatus; commit=$ExpectedCommit; runId=$ExpectedRunId; worktreeHead=$head; worktreeClean=$true; startedAtUtc=$startedAtUtc; completedAtUtc=[DateTime]::UtcNow.ToString('O'); results=@($results); failures=@($failures) }
    $reportPath = Join-Path $EvidenceDirectory 'template-consumer-evidence.json'
    [IO.File]::WriteAllText($reportPath, (ConvertTo-Json -InputObject $report -Depth 14), [Text.UTF8Encoding]::new($false))
    return [pscustomobject]@{ ReportPath=$reportPath; Report=$report; Results=@($results); Failures=@($failures); ExpectedCount=$contracts.Count; VerifiedCount=$results.Count }
}

Export-ModuleMember -Function Invoke-TemplateConsumerEvidence
