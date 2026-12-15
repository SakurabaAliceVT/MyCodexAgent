Set-StrictMode -Version Latest

function Invoke-WebToolProcess {
    param([string]$Command, [string[]]$Arguments, [string]$WorkingDirectory, [hashtable]$Environment = @{})

    $start = [Diagnostics.ProcessStartInfo]::new()
    $start.FileName = $Command
    $start.WorkingDirectory = $WorkingDirectory
    $start.UseShellExecute = $false
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    foreach ($argument in $Arguments) { $null = $start.ArgumentList.Add($argument) }
    foreach ($name in $Environment.Keys) { $start.Environment[$name] = [string]$Environment[$name] }
    $process = [Diagnostics.Process]::Start($start)
    try {
        $output = $process.StandardOutput.ReadToEndAsync()
        $errorOutput = $process.StandardError.ReadToEndAsync()
        $process.WaitForExit()
        return [pscustomobject]@{ exitCode=$process.ExitCode; output=$output.GetAwaiter().GetResult(); error=$errorOutput.GetAwaiter().GetResult() }
    }
    finally { $process.Dispose() }
}

function Write-WebFixtureFile {
    param([string]$Path, [string]$Content)
    $null = New-Item -ItemType Directory -Path (Split-Path -Parent $Path) -Force
    [IO.File]::WriteAllText($Path, ($Content -replace '\r?\n', "`r`n"), [Text.UTF8Encoding]::new($false))
}

function Resolve-WebTemplateManifest {
    param([string]$Content, [hashtable]$Values)
    foreach ($match in [regex]::Matches($Content, '@([A-Za-z][A-Za-z0-9]*)@')) {
        $name = $match.Groups[1].Value
        if (-not $Values.ContainsKey($name)) { throw "Unknown web template variable: $name" }
        $Content = $Content.Replace($match.Value, [string]$Values[$name])
    }
    $null = $Content | ConvertFrom-Json -ErrorAction Stop
    return $Content
}

function Get-WebCheckFileName {
    param([string]$Check)

    switch ($Check) {
        'gitignore' { @('gitignore.fragment') }
        'lint' { @('package.json','eslint.config.mjs','.htmlvalidate.json','.stylelintrc.json','tsconfig.json') }
        'test' { @('package.json','jest.config.cjs','tsconfig.json') }
        'build' { @('package.json','tsconfig.json') }
        'format:check' { @('package.json','.prettierrc.json','eslint.config.mjs','jest.config.cjs','tsconfig.json') }
        'chromium' { @('playwright.config.ts') }
        'package-consumer' { @('package.json','package-lock.json') }
    }
}

function Invoke-WebTemplateCheck {
    param([string]$RepositoryRoot, [string]$ScratchRoot)

    $node = (Get-Command node -ErrorAction Stop).Source
    $npm = (Get-Command npm.cmd -ErrorAction Stop).Source
    $npmCli = Join-Path (Split-Path -Parent $npm) 'node_modules/npm/bin/npm-cli.js'
    if (-not (Test-Path -LiteralPath $npmCli -PathType Leaf)) { throw 'npm CLI is unavailable.' }
    $nodeVersion = Invoke-WebToolProcess -Command $node -Arguments @('--version') -WorkingDirectory $RepositoryRoot
    $npmVersion = Invoke-WebToolProcess -Command $node -Arguments @($npmCli,'--version') -WorkingDirectory $RepositoryRoot
    if ($nodeVersion.exitCode -ne 0 -or $npmVersion.exitCode -ne 0) { throw 'Node or npm version could not be determined.' }
    $toolVersion = "Node $($nodeVersion.output.Trim()); npm $($npmVersion.output.Trim())"
    $versions = @{
        packageName='mycodexagent-web-fixture'; eslintJsVersion='9.39.1'; eslintVersion='9.39.1'
        jestVersion='29.7.0'; prettierVersion='3.6.2'; typesJestVersion='29.5.14'
        tsJestVersion='29.4.5'; typescriptVersion='5.9.3'; typescriptEslintVersion='8.46.4'
        htmlValidateVersion='10.4.0'; stylelintVersion='16.25.0'; stylelintConfigStandardVersion='39.0.1'
    }
    $dependencies = [ordered]@{
        '@eslint/js'=$versions.eslintJsVersion; eslint=$versions.eslintVersion; jest=$versions.jestVersion
        prettier=$versions.prettierVersion; '@types/jest'=$versions.typesJestVersion; 'ts-jest'=$versions.tsJestVersion
        typescript=$versions.typescriptVersion; 'typescript-eslint'=$versions.typescriptEslintVersion
        'html-validate'=$versions.htmlValidateVersion; stylelint=$versions.stylelintVersion
        'stylelint-config-standard'=$versions.stylelintConfigStandardVersion
    }
    $checks = [Collections.Generic.List[object]]::new()
    $environment = @{ npm_config_cache=(Join-Path $ScratchRoot 'npm-cache'); PLAYWRIGHT_BROWSERS_PATH=(Join-Path $ScratchRoot 'browsers') }
    $shared = Join-Path $ScratchRoot 'shared'
    Write-WebFixtureFile -Path (Join-Path $shared 'package.json') -Content (ConvertTo-Json -InputObject @{ name='web-tools'; private=$true; devDependencies=$dependencies } -Depth 8)
    $lock = Invoke-WebToolProcess -Command $node -Arguments @($npmCli,'install','--package-lock-only','--ignore-scripts','--no-audit','--no-fund') -WorkingDirectory $shared -Environment $environment
    if ($lock.exitCode -ne 0) { throw "Web dependency lock failed: $($lock.error)" }
    $install = Invoke-WebToolProcess -Command $node -Arguments @($npmCli,'ci','--ignore-scripts','--no-audit','--no-fund') -WorkingDirectory $shared -Environment $environment
    if ($install.exitCode -ne 0) { throw "Web dependency installation failed: $($install.error)" }

    foreach ($language in @('javaScript','typeScript','html','css')) {
        $source = Join-Path $RepositoryRoot "templates/languages/$language"
        $project = Join-Path $shared $language
        $null = New-Item -ItemType Directory -Path $project -Force
        $files = @(Get-ChildItem -LiteralPath $source -Force -File)
        $templateFiles = @($files | ForEach-Object {
            [ordered]@{ path="templates/languages/$language/$($_.Name)"; sha256=(Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant() }
        })
        foreach ($file in $files) {
            $destination = Join-Path $project $file.Name
            if ($file.Name -eq 'package.json') {
                $content = Resolve-WebTemplateManifest -Content ([IO.File]::ReadAllText($file.FullName)) -Values $versions
                Write-WebFixtureFile -Path $destination -Content $content
            }
            elseif ($file.Name -eq 'gitignore.fragment') { Copy-Item -LiteralPath $file.FullName -Destination (Join-Path $project '.gitignore') }
            else { Copy-Item -LiteralPath $file.FullName -Destination $destination }
        }
        if ($language -eq 'javaScript') {
            Write-WebFixtureFile -Path (Join-Path $project 'src/add.js') -Content '/* global exports */ exports.add = (left, right) => left + right;'
            Write-WebFixtureFile -Path (Join-Path $project 'tests/add.test.js') -Content '/* global require, test, expect */ const { add } = require("../src/add"); test("adds values", () => { expect(add(2, 3)).toBe(5); });'
        }
        elseif ($language -eq 'typeScript') {
            Write-WebFixtureFile -Path (Join-Path $project 'src/add.ts') -Content 'export const add = (left: number, right: number): number => left + right;'
            Write-WebFixtureFile -Path (Join-Path $project 'tests/add.test.ts') -Content 'import { test, expect } from "@jest/globals"; import { add } from "../src/add"; test("adds values", () => { expect(add(2, 3)).toBe(5); });'
        }
        elseif ($language -eq 'html') {
            Write-WebFixtureFile -Path (Join-Path $project 'index.html') -Content "<!DOCTYPE html>`n<html lang=`"en`">`n<head><title>Fixture</title></head>`n<body><main><h1>Fixture</h1></main></body>`n</html>`n"
        }
        else {
            Write-WebFixtureFile -Path (Join-Path $project 'index.css') -Content ".sample { `n    color: red;`n}`n"
        }
        $fixtureFiles = switch ($language) {
            'javaScript' { @('src/add.js','tests/add.test.js') }
            'typeScript' { @('src/add.ts','tests/add.test.ts') }
            'html' { @('index.html') }
            'css' { @('index.css') }
        }
        $prettier = Join-Path $shared 'node_modules/prettier/bin/prettier.cjs'
        $formatArguments = @($prettier,'--write','--tab-width','4','--end-of-line','crlf') + $fixtureFiles
        $formatFixture = Invoke-WebToolProcess -Command $node -Arguments $formatArguments -WorkingDirectory $project -Environment $environment
        if ($formatFixture.exitCode -ne 0) { throw "Unable to format $language fixture: $($formatFixture.error)" }
        $commands = if ($language -in @('javaScript','typeScript')) { @('format:check','lint','test') } else { @('format:check','lint') }
        if ($language -eq 'typeScript') { $commands += 'build' }
        if ($language -in @('javaScript','typeScript')) {
            $git = (Get-Command git -ErrorAction Stop).Source
            $init = Invoke-WebToolProcess -Command $git -Arguments @('init','--quiet') -WorkingDirectory $project
            if ($init.exitCode -ne 0) { throw "Git fixture initialization failed: $($init.error)" }
            $ignored = Invoke-WebToolProcess -Command $git -Arguments @('check-ignore','--no-index','--quiet','--','coverage/probe.json') -WorkingDirectory $project
            $retained = Invoke-WebToolProcess -Command $git -Arguments @('check-ignore','--no-index','--quiet','--','src/add.js') -WorkingDirectory $project
            if ($ignored.exitCode -ne 0 -or $retained.exitCode -ne 1) { throw "$language Git ignore rules failed." }
            $ignoreFile = @($templateFiles | Where-Object { $_.path.EndsWith('/gitignore.fragment') })
            $checks.Add([ordered]@{ target=$language; check='gitignore'; exitCode=0; passed=$true; templateFiles=$ignoreFile; toolVersion=$toolVersion; ignoredExitCode=$ignored.exitCode; retainedExitCode=$retained.exitCode })
        }
        foreach ($command in $commands) {
            $names = @(Get-WebCheckFileName -Check $command)
            $checkFiles = @($templateFiles | Where-Object { [IO.Path]::GetFileName($_.path) -in $names })
            $result = Invoke-WebToolProcess -Command $node -Arguments @($npmCli,'run',$command) -WorkingDirectory $project -Environment $environment
            $checks.Add([ordered]@{ target=$language; check=$command; exitCode=$result.exitCode; passed=($result.exitCode -eq 0); templateFiles=$checkFiles; toolVersion=$toolVersion; output=$result.output; error=$result.error })
            if ($result.exitCode -ne 0) { throw "$language $command failed: $($result.output) $($result.error)" }
        }
    }

    $playwright = Join-Path $ScratchRoot 'playwright'
    $sample = Join-Path $RepositoryRoot 'docs/verification/samples/frameworks/playwright'
    Copy-Item -LiteralPath $sample -Destination $playwright -Recurse
    Copy-Item -LiteralPath (Join-Path $RepositoryRoot 'templates/frameworks/playwright/playwright.config.ts') -Destination (Join-Path $playwright 'playwright.config.ts') -Force
    $install = Invoke-WebToolProcess -Command $node -Arguments @($npmCli,'ci','--ignore-scripts','--no-audit','--no-fund') -WorkingDirectory $playwright -Environment $environment
    if ($install.exitCode -ne 0) { throw "Playwright dependency installation failed: $($install.error)" }
    $cli = Join-Path $playwright 'node_modules/@playwright/test/cli.js'
    $browser = Invoke-WebToolProcess -Command $node -Arguments @($cli,'install','chromium') -WorkingDirectory $playwright -Environment $environment
    if ($browser.exitCode -ne 0) { throw "Playwright Chromium installation failed: $($browser.error)" }
    $reportPath = Join-Path $playwright 'report.json'
    $runEnvironment = @{} + $environment
    $runEnvironment.PLAYWRIGHT_JSON_OUTPUT_FILE = $reportPath
    $run = Invoke-WebToolProcess -Command $node -Arguments @($cli,'test','--reporter=json') -WorkingDirectory $playwright -Environment $runEnvironment
    if ($run.exitCode -ne 0 -or -not (Test-Path -LiteralPath $reportPath)) { throw "Playwright browser test failed: $($run.error) $($run.output)" }
    $report = Get-Content -LiteralPath $reportPath -Raw | ConvertFrom-Json -AsHashtable -ErrorAction Stop
    if ($report.stats.expected -le 0 -or $report.stats.unexpected -ne 0 -or $report.stats.flaky -ne 0 -or $report.stats.skipped -ne 0) { throw 'Playwright report contains no passing tests or contains unsuccessful tests.' }
    $manifest = Get-Content -LiteralPath (Join-Path $sample 'package.json') -Raw | ConvertFrom-Json -AsHashtable -ErrorAction Stop
    $lockfile = Get-Content -LiteralPath (Join-Path $sample 'package-lock.json') -Raw | ConvertFrom-Json -AsHashtable -ErrorAction Stop
    if ($manifest.devDependencies['@playwright/test'] -cne $report.config.version -or
        $lockfile.packages['node_modules/@playwright/test'].version -cne $report.config.version) {
        throw 'Playwright package and lock do not match the executed consumer version.'
    }
    $packageFiles = @('package.json','package-lock.json') | ForEach-Object {
        $file = Join-Path $sample $_
        [ordered]@{ path="docs/verification/samples/frameworks/playwright/$_"; sha256=(Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant() }
    }
    $checks.Add([ordered]@{
        target='playwright'; check='package-consumer'; exitCode=$install.exitCode; passed=$true
        templateFiles=@($packageFiles); toolVersion=$toolVersion; version=$report.config.version
        output=$install.output; error=$install.error; report=$report; testsPassed=$report.stats.expected
    })
    $playwrightConfig = Join-Path $RepositoryRoot 'templates/frameworks/playwright/playwright.config.ts'
    $checks.Add([ordered]@{
        target='playwright'; check='chromium'; exitCode=$run.exitCode; passed=$true
        testsPassed=$report.stats.expected; version=$report.config.version
        templateFiles=@(@{ path='templates/frameworks/playwright/playwright.config.ts'; sha256=(Get-FileHash -LiteralPath $playwrightConfig -Algorithm SHA256).Hash.ToLowerInvariant() })
        report=$report; output=$run.output; error=$run.error
    })
    return @($checks)
}

function Invoke-WebTemplateVerification {
    <#
    .SYNOPSIS
    Runs isolated web template consumers and writes a commit-bound report.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$EvidenceDirectory,
        [Parameter(Mandatory)][string]$ExpectedCommit,
        [Parameter(Mandatory)][string]$ExpectedRunId
    )

    $root = [IO.Path]::GetFullPath($RepositoryRoot)
    $destination = [IO.Path]::GetFullPath($EvidenceDirectory)
    $prefix = $root.TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
    if ($destination.Equals($root, [StringComparison]::OrdinalIgnoreCase) -or $destination.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) { throw 'Evidence must be outside the repository.' }
    if ($ExpectedCommit -notmatch '^[0-9a-f]{40}$' -or $ExpectedRunId -notmatch '^[A-Za-z0-9._-]{1,120}$') { throw 'A full commit and safe run identifier are required.' }
    $head = (& git -C $root rev-parse HEAD 2>$null | Out-String).Trim()
    if ($LASTEXITCODE -ne 0 -or $head -cne $ExpectedCommit) { throw 'Repository HEAD does not match the expected commit.' }
    $status = (& git -C $root status --porcelain=v1 --untracked-files=all 2>$null | Out-String).Trim()
    if ($LASTEXITCODE -ne 0 -or $status) { throw 'Web verification requires a clean worktree.' }
    $scratch = Join-Path ([IO.Path]::GetTempPath()) ('web-template-' + [guid]::NewGuid().ToString('N'))
    $report = [ordered]@{ schemaVersion=1; status='fail'; commit=$ExpectedCommit; runId=$ExpectedRunId; checks=@(); error=$null }
    try {
        $report.checks = @(Invoke-WebTemplateCheck -RepositoryRoot $root -ScratchRoot $scratch)
        $after = (& git -C $root rev-parse HEAD 2>$null | Out-String).Trim()
        if ($LASTEXITCODE -ne 0 -or $after -cne $ExpectedCommit) { throw 'Repository HEAD changed during verification.' }
        $afterStatus = (& git -C $root status --porcelain=v1 --untracked-files=all 2>$null | Out-String).Trim()
        if ($LASTEXITCODE -ne 0 -or $afterStatus) { throw 'Repository worktree changed during verification.' }
        $report.status = 'pass'
    }
    catch { $report.error = $_.Exception.Message }
    finally {
        if (Test-Path -LiteralPath $scratch) { Remove-Item -LiteralPath $scratch -Recurse -Force -ErrorAction SilentlyContinue }
    }
    $null = New-Item -ItemType Directory -Path $destination -Force
    $path = Join-Path $destination 'web-template-verification.json'
    [IO.File]::WriteAllText($path, (ConvertTo-Json -InputObject $report -Depth 50), [Text.UTF8Encoding]::new($false))
    return [pscustomobject]@{ reportPath=$path; status=$report.status; checks=$report.checks; error=$report.error }
}

function Test-WebTemplateVerificationReport {
    <#
    .SYNOPSIS
    Validates web consumer checks, template hashes, and execution identity.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ReportPath,
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$ExpectedCommit,
        [Parameter(Mandatory)][string]$ExpectedRunId
    )

    $errors = [Collections.Generic.List[string]]::new()
    try {
        if ($ExpectedCommit -notmatch '^[0-9a-f]{40}$' -or $ExpectedRunId -notmatch '^[A-Za-z0-9._-]{1,120}$') {
            throw 'Expected commit or run identifier is invalid.'
        }
        $report = Get-Content -LiteralPath $ReportPath -Raw -Encoding utf8 -ErrorAction Stop | ConvertFrom-Json -AsHashtable -ErrorAction Stop
        if ($report.schemaVersion -ne 1 -or $report.status -cne 'pass' -or
            $report.commit -cne $ExpectedCommit -or $report.runId -cne $ExpectedRunId -or $null -ne $report.error) {
            throw 'Web verification report identity or status is invalid.'
        }
        $required = @(
            'javaScript/gitignore','javaScript/format:check','javaScript/lint','javaScript/test',
            'typeScript/gitignore','typeScript/format:check','typeScript/lint','typeScript/test','typeScript/build',
            'html/format:check','html/lint','css/format:check','css/lint','playwright/chromium','playwright/package-consumer'
        )
        $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        $coveredFiles = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        foreach ($check in @($report.checks)) {
            $key = "$($check.target)/$($check.check)"
            if ($key -cnotin $required -or -not $seen.Add($key)) { throw "Unknown or duplicate web check: $key" }
            if ($check.passed -isnot [bool] -or -not $check.passed -or $check.exitCode -ne 0) {
                throw "Web check did not pass: $key"
            }
            if (@($check.templateFiles).Count -eq 0) { throw "Web check has no template files: $key" }
            $fileNames = @(Get-WebCheckFileName -Check $check.check)
            foreach ($file in $check.templateFiles) {
                if ([IO.Path]::GetFileName([string]$file.path) -cnotin $fileNames) { throw "Template does not belong to web check: $key" }
                $allowedPrefix = if ($key -ceq 'playwright/package-consumer') { 'docs/verification/samples/frameworks/playwright/' }
                    elseif ($check.target -ceq 'playwright') { 'templates/frameworks/playwright/' }
                    else { "templates/languages/$($check.target)/" }
                if (-not ([string]$file.path).StartsWith($allowedPrefix, [StringComparison]::Ordinal) -or
                    ([string]$file.path).Contains([char]92) -or @(([string]$file.path).Split('/') | Where-Object { $_ -in @('.','..','') }).Count -gt 0 -or [string]$file.sha256 -notmatch '^[0-9a-f]{64}$') {
                    throw "Unsafe template reference: $key"
                }
                $source = Join-Path $RepositoryRoot ([string]$file.path)
                if (-not (Test-Path -LiteralPath $source -PathType Leaf) -or
                    (Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash.ToLowerInvariant() -cne $file.sha256) {
                    throw "Template hash does not match: $($file.path)"
                }
                $null = $coveredFiles.Add([string]$file.path)
            }
            if ($key -in @('playwright/chromium','playwright/package-consumer')) {
                if ($check.version -cne '1.66.0' -or $check.report.config.version -cne $check.version -or $check.testsPassed -le 0 -or
                    $check.report.stats.expected -ne $check.testsPassed -or $check.report.stats.unexpected -ne 0 -or
                    $check.report.stats.flaky -ne 0 -or $check.report.stats.skipped -ne 0) {
                    throw 'Playwright report does not contain successful browser tests.'
                }
            }
            elseif ($key -notlike '*/gitignore' -and $null -eq $check.output) {
                throw "Web check output is missing: $key"
            }
        }
        if ($seen.Count -ne $required.Count) { throw 'Web verification is missing required checks.' }
        foreach ($language in @('javaScript','typeScript','html','css')) {
            $directory = Join-Path $RepositoryRoot "templates/languages/$language"
            foreach ($file in @(Get-ChildItem -LiteralPath $directory -Force -File -ErrorAction Stop)) {
                $relative = "templates/languages/$language/$($file.Name)"
                if (-not $coveredFiles.Contains($relative)) { throw "Web template has no check: $relative" }
            }
        }
        foreach ($path in @('docs/verification/samples/frameworks/playwright/package.json','docs/verification/samples/frameworks/playwright/package-lock.json')) {
            if (-not $coveredFiles.Contains($path)) { throw "Playwright package has no consumer check: $path" }
        }
        if (-not $coveredFiles.Contains('templates/frameworks/playwright/playwright.config.ts')) {
            throw 'Playwright configuration has no browser check.'
        }
    }
    catch { $errors.Add($_.Exception.Message) }
    return [pscustomobject]@{ IsValid=($errors.Count -eq 0); Errors=@($errors) }
}

function Merge-WebTemplateEvidence {
    <#
    .SYNOPSIS
    Promotes validated web configuration checks into template evidence.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Report,
        [Parameter(Mandatory)][string]$ReportPath,
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$EvidenceDirectory,
        [Parameter(Mandatory)][string]$ExpectedCommit,
        [Parameter(Mandatory)][string]$ExpectedRunId,
        [string]$ArtifactRunId
    )

    if ([string]::IsNullOrWhiteSpace($ArtifactRunId)) { $ArtifactRunId = $ExpectedRunId }
    $validation = Test-WebTemplateVerificationReport -ReportPath $ReportPath -RepositoryRoot $RepositoryRoot -ExpectedCommit $ExpectedCommit -ExpectedRunId $ArtifactRunId
    if (-not $validation.IsValid) { throw "Invalid web verification artifact: $($validation.Errors -join '; ')" }
    $web = Get-Content -LiteralPath $ReportPath -Raw -Encoding utf8 | ConvertFrom-Json -AsHashtable -ErrorAction Stop
    $contracts = @(Import-Csv -LiteralPath (Join-Path $RepositoryRoot 'docs/verification/templateVerificationContracts.csv'))
    $eligible = @($contracts | Where-Object {
        $_.method_id -ceq 'consumer-configuration' -and (
            $_.path -match '^templates/languages/(javaScript|typeScript|html|css)/' -or
            $_.path -in @('docs/verification/samples/frameworks/playwright/package.json','docs/verification/samples/frameworks/playwright/package-lock.json')
        )
    })
    $promoted = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $rows = [Collections.Generic.List[object]]::new()
    $rawDirectory = Join-Path $EvidenceDirectory 'raw'
    $null = New-Item -ItemType Directory -Path $rawDirectory -Force
    foreach ($contract in $eligible) {
        $path = [string]$contract.path
        $matching = @($web.checks | Where-Object {
            $_.check -in @('lint','format:check','build','test','package-consumer') -and $path -cin @($_.templateFiles | ForEach-Object { $_.path })
        })
        if ($matching.Count -eq 0) { throw "No consumer check for web template: $path" }
        $check = $matching[0]
        if ([string]::IsNullOrWhiteSpace([string]$check.toolVersion)) { throw "Web tool version is missing: $path" }
        $time = [DateTime]::UtcNow.ToString('O')
        $metrics = [ordered]@{ syntaxParsePassed=1; consumerLoadPassed=1; consumerAssertionsPassed=$matching.Count; consumerAssertionsFailed=0 }
        $raw = [ordered]@{
            path=$path; commit=$ExpectedCommit; runId=$ExpectedRunId; generatedAtUtc=$time
            methodId='consumer-configuration'; tool='Web template consumer'; toolVersion=$check.toolVersion
            result='pass'; metrics=$metrics; checks=$matching
        }
        $stream = [IO.MemoryStream]::new([Text.Encoding]::UTF8.GetBytes($path))
        try { $digest = (Get-FileHash -InputStream $stream -Algorithm SHA256).Hash.ToLowerInvariant() }
        finally { $stream.Dispose() }
        $rawName = "raw/web-$digest.json"
        $rawPath = Join-Path $EvidenceDirectory $rawName
        [IO.File]::WriteAllText($rawPath, (ConvertTo-Json -InputObject $raw -Depth 30), [Text.UTF8Encoding]::new($false))
        $rows.Add([ordered]@{
            path=$path; commit=$ExpectedCommit; runId=$ExpectedRunId; generatedAtUtc=$time
            methodId='consumer-configuration'; tool='Web template consumer'; toolVersion=$check.toolVersion
            result='pass'; metrics=$metrics
            rawReport=@{ path=$rawName; sha256=(Get-FileHash -LiteralPath $rawPath -Algorithm SHA256).Hash.ToLowerInvariant() }
        })
        $null = $promoted.Add($path)
    }
    $Report['results'] = @(@($Report.results | Where-Object { -not $promoted.Contains([string]$_.path) }) + @($rows))
    $Report['failures'] = @($Report.failures | Where-Object { -not $promoted.Contains([string]$_.Path) })
    $expected = @($contracts | ForEach-Object { [string]$_.path })
    $actual = @($Report.results | ForEach-Object { [string]$_.path })
    $Report['status'] = if ($Report.failures.Count -eq 0 -and
        @(Compare-Object @($expected | Sort-Object -Unique) @($actual | Sort-Object -Unique)).Count -eq 0) { 'complete' } else { 'partial' }
    return $Report
}

Export-ModuleMember -Function Invoke-WebTemplateVerification, Test-WebTemplateVerificationReport, Merge-WebTemplateEvidence
