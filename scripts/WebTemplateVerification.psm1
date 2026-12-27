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
        'jest-config-coverage' { @('jest.config.cjs') }
    }
}

function Invoke-WebJestConfigurationCoverage {
    param([string]$Node, [string]$Project, [hashtable]$Environment)

    # Jest loads its configuration before its own coverage collector starts.
    # Instrument a copy of that configuration and let the real Jest process load it.
    $instrumenter = Join-Path $Project 'instrument-jest-config.cjs'
    $hook = Join-Path $Project 'record-jest-config.cjs'
    $source = Join-Path $Project 'jest.config.cjs'
    $instrumented = Join-Path $Project 'jest.instrumented.cjs'
    $coveragePath = Join-Path $Project 'jest-config-coverage.json'
    $testPath = Join-Path $Project 'jest-config-tests.json'
    Write-WebFixtureFile -Path $instrumenter -Content @'
const fs = require("node:fs");
const { createInstrumenter } = require("istanbul-lib-instrument");
const [source, destination] = process.argv.slice(2);
const instrumenter = createInstrumenter();
fs.writeFileSync(destination, instrumenter.instrumentSync(fs.readFileSync(source, "utf8"), source));
'@
    Write-WebFixtureFile -Path $hook -Content @'
const fs = require("node:fs");
process.on("exit", () => {
    const coverage = globalThis.__coverage__?.[process.env.WEB_CONFIG_SOURCE];
    if (coverage) fs.writeFileSync(process.env.WEB_CONFIG_COVERAGE_PATH, JSON.stringify(coverage));
});
'@
    $instrument = Invoke-WebToolProcess -Command $Node -Arguments @($instrumenter,$source,$instrumented) -WorkingDirectory $Project -Environment $Environment
    if ($instrument.exitCode -ne 0) { throw "Jest configuration instrumentation failed: $($instrument.error)" }
    $runEnvironment = @{} + $Environment
    $runEnvironment.WEB_CONFIG_SOURCE = $source
    $runEnvironment.WEB_CONFIG_COVERAGE_PATH = $coveragePath
    $jest = Join-Path (Split-Path -Parent $Project) 'node_modules/jest/bin/jest.js'
    $run = Invoke-WebToolProcess -Command $Node -Arguments @('--experimental-vm-modules','--require',$hook,$jest,'--config',$instrumented,'--runInBand','--json','--outputFile',$testPath) -WorkingDirectory $Project -Environment $runEnvironment
    if ($run.exitCode -ne 0 -or -not (Test-Path -LiteralPath $coveragePath) -or -not (Test-Path -LiteralPath $testPath)) {
        throw "Instrumented Jest configuration consumer failed: $($run.error) $($run.output)"
    }
    $coverage = Get-Content -LiteralPath $coveragePath -Raw | ConvertFrom-Json -AsHashtable -ErrorAction Stop
    $tests = Get-Content -LiteralPath $testPath -Raw | ConvertFrom-Json -AsHashtable -ErrorAction Stop
    if ($tests.numTotalTests -lt 1 -or $tests.numPassedTests -ne $tests.numTotalTests -or $tests.numFailedTests -ne 0 -or -not $tests.success) {
        throw 'Instrumented Jest configuration did not pass its tests.'
    }
    $counts = @($coverage.s.Values)
    if ($counts.Count -lt 1 -or @($counts | Where-Object { $_ -le 0 }).Count -ne 0 -or
        @($coverage.f.Keys).Count -ne 0 -or @($coverage.b.Keys).Count -ne 0) {
        throw 'Jest configuration statement coverage is incomplete or its measured dimensions changed.'
    }
    return [ordered]@{
        testsDiscovered=$tests.numTotalTests; testsRun=$tests.numTotalTests; testsPassed=$tests.numPassedTests; testsFailed=$tests.numFailedTests
        coverageStatementsCovered=@($counts | Where-Object { $_ -gt 0 }).Count; coverageStatementsTotal=$counts.Count
        coverage=$coverage; testSuccess=$tests.success
        unmeasurableDimensions=@('branches','functions')
    }
}

function Invoke-WebTypeScriptFormatProbe {
    param([string]$Node, [string]$NpmCli, [string]$Project, [hashtable]$Environment)

    $directory = Join-Path $Project 'format-probe'
    $null = New-Item -ItemType Directory -Path $directory
    $source = Join-Path $directory 'probe.ts'
    $package = Join-Path $directory 'package.json'
    try {
        Copy-Item (Join-Path $Project 'package.json') $package
        $sample = 'call("123456789012345678901234567890", "123456789012345678901234567890", "12345678901234567890");'
        [IO.File]::WriteAllText($source, $sample, [Text.UTF8Encoding]::new($false))
        $positive = Invoke-WebToolProcess -Command $Node -Arguments @($NpmCli,'run','format') -WorkingDirectory $directory -Environment $Environment
        $formatted = [IO.File]::ReadAllText($source).Trim()
        if ($positive.exitCode -ne 0 -or $formatted.Contains('"') -or $formatted.Contains("`n") -or $formatted.Length -le 80) {
            throw 'TypeScript format did not apply single quotes and width 120.'
        }
        [IO.File]::WriteAllText($source, $sample, [Text.UTF8Encoding]::new($false))
        $negative = Invoke-WebToolProcess -Command $Node -Arguments @($NpmCli,'run','format','--','--no-single-quote','--print-width','80') -WorkingDirectory $directory -Environment $Environment
        $changed = [IO.File]::ReadAllText($source).Trim()
        if ($negative.exitCode -ne 0 -or -not $changed.Contains('"') -or -not $changed.Contains("`n")) {
            throw 'TypeScript format did not apply the changed quote and width settings.'
        }
        return @{ singleQuoteApplied=$true; widthApplied=$true; changedSettingsApplied=$true }
    }
    finally {
        foreach ($file in @(Get-ChildItem -LiteralPath $directory -File)) { [IO.File]::Delete($file.FullName) }
        [IO.Directory]::Delete($directory, $true)
    }
}

function Invoke-WebPrettierQuoteProbe {
    param([string]$Node, [string]$Project, [string]$Prettier, [hashtable]$Environment)

    $configPath = Join-Path $Project '.prettierrc.json'
    $probePath = Join-Path $Project 'src/prettier-quote-probe.js'
    $original = [IO.File]::ReadAllBytes($configPath)
    $utf8 = [Text.UTF8Encoding]::new($false)
    try {
        [IO.File]::WriteAllText($probePath, 'const value = "hello";', $utf8)
        $positive = Invoke-WebToolProcess -Command $Node -Arguments @($Prettier,'--write',$probePath) -WorkingDirectory $Project -Environment $Environment
        if ($positive.exitCode -ne 0 -or [IO.File]::ReadAllText($probePath).Trim() -cne "const value = 'hello';") {
            throw 'Prettier did not apply single quotes.'
        }
        $config = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json -AsHashtable -ErrorAction Stop
        $config.singleQuote = $false
        [IO.File]::WriteAllText($configPath, (ConvertTo-Json -InputObject $config -Depth 20), $utf8)
        [IO.File]::WriteAllText($probePath, "const value = 'hello';", $utf8)
        $negative = Invoke-WebToolProcess -Command $Node -Arguments @($Prettier,'--write',$probePath) -WorkingDirectory $Project -Environment $Environment
        if ($negative.exitCode -ne 0 -or [IO.File]::ReadAllText($probePath).Trim() -cne 'const value = "hello";') {
            throw 'Prettier did not apply the changed quote setting.'
        }
        return @{ singleQuoteApplied=$true; changedSettingApplied=$true }
    }
    finally {
        [IO.File]::WriteAllBytes($configPath, $original)
        if (Test-Path -LiteralPath $probePath) { Remove-Item -LiteralPath $probePath -Force }
    }
}

function Assert-WebTypeScriptConfiguration {
    param([hashtable]$Configuration)

    $options = $Configuration.compilerOptions
    $enabled = @(
        'strict','noImplicitAny','strictNullChecks','strictFunctionTypes','strictPropertyInitialization',
        'useUnknownInCatchVariables','noUncheckedIndexedAccess','exactOptionalPropertyTypes','noImplicitReturns',
        'noFallthroughCasesInSwitch','noUnusedLocals','noUnusedParameters','noImplicitOverride',
        'forceConsistentCasingInFileNames','noEmitOnError','isolatedModules','verbatimModuleSyntax','sourceMap',
        'noImplicitThis','strictBindCallApply','strictBuiltinIteratorReturn','alwaysStrict'
    )
    foreach ($name in $enabled) {
        if ($options[$name] -isnot [bool] -or -not $options[$name]) {
            throw "TypeScript effective option must be true: $name"
        }
    }
    foreach ($name in @('allowJs','skipLibCheck')) {
        if ($options[$name] -isnot [bool] -or $options[$name]) {
            throw "TypeScript effective option must be false: $name"
        }
    }
    foreach ($name in @('module','moduleResolution')) {
        if ($options[$name] -isnot [string] -or $options[$name] -ine 'nodenext') {
            throw "TypeScript effective option must be NodeNext: $name"
        }
    }
    if ($options['target'] -isnot [string] -or $options['target'] -ine 'es2022') { throw 'TypeScript effective target must be ES2022.' }
}

function Invoke-WebTypeScriptExecutionProbe {
    param([string]$Node, [string]$Project, [hashtable]$Environment)

    $tsc = Join-Path (Split-Path -Parent $Project) 'node_modules/typescript/bin/tsc'
    $shown = Invoke-WebToolProcess -Command $Node -Arguments @($tsc,'--showConfig') -WorkingDirectory $Project -Environment $Environment
    if ($shown.exitCode -ne 0) { throw "TypeScript effective configuration failed: $($shown.error) $($shown.output)" }
    $configuration = $shown.output | ConvertFrom-Json -AsHashtable -ErrorAction Stop
    Assert-WebTypeScriptConfiguration -Configuration $configuration
    $packagePath = Join-Path $Project 'package.json'
    $package = Get-Content -LiteralPath $packagePath -Raw | ConvertFrom-Json -AsHashtable -ErrorAction Stop
    if ($package.type -cne 'module') { throw 'TypeScript package must declare type module.' }

    $emit = Invoke-WebToolProcess -Command $Node -Arguments @($tsc,'--outDir','dist','--noEmit','false') -WorkingDirectory $Project -Environment $Environment
    if ($emit.exitCode -ne 0) { throw "TypeScript ESM emit failed: $($emit.error) $($emit.output)" }
    $expression = 'import { add } from "./dist/src/add.js"; import assert from "node:assert/strict"; assert.equal(add(2, 3), 5);'
    $runtime = Invoke-WebToolProcess -Command $Node -Arguments @('--input-type=module','--eval',$expression) -WorkingDirectory $Project -Environment $Environment
    if ($runtime.exitCode -ne 0) { throw "TypeScript Node ESM execution failed: $($runtime.error) $($runtime.output)" }

    # A valid but incorrect package setting must fail in the actual Node consumer.
    $original = [IO.File]::ReadAllBytes($packagePath)
    try {
        $package.type = 'commonjs'
        [IO.File]::WriteAllText($packagePath, (ConvertTo-Json -InputObject $package -Depth 20), [Text.UTF8Encoding]::new($false))
        $negative = Invoke-WebToolProcess -Command $Node -Arguments @('--input-type=module','--eval',$expression) -WorkingDirectory $Project -Environment $Environment
        $diagnostic = $negative.output + $negative.error
        if ($negative.exitCode -eq 0 -or $diagnostic -notmatch "Named export 'add' not found|Unexpected token 'export'|Cannot use import statement outside a module") {
            throw 'Node did not reject the incorrect TypeScript package module type.'
        }
    }
    finally { [IO.File]::WriteAllBytes($packagePath, $original) }

    # A syntactically valid relaxation must be detected using the compiler's effective values.
    $configPath = Join-Path $Project 'tsconfig.json'
    $originalConfig = [IO.File]::ReadAllBytes($configPath)
    try {
        $config = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json -AsHashtable -ErrorAction Stop
        $config.compilerOptions.noUnusedLocals = $false
        [IO.File]::WriteAllText($configPath, (ConvertTo-Json -InputObject $config -Depth 20), [Text.UTF8Encoding]::new($false))
        $relaxed = Invoke-WebToolProcess -Command $Node -Arguments @($tsc,'--showConfig') -WorkingDirectory $Project -Environment $Environment
        if ($relaxed.exitCode -ne 0) { throw 'TypeScript could not read the relaxed configuration.' }
        $relaxedConfig = $relaxed.output | ConvertFrom-Json -AsHashtable -ErrorAction Stop
        $rejected = $false
        try { Assert-WebTypeScriptConfiguration -Configuration $relaxedConfig }
        catch {
            if ($_.Exception.Message -ne 'TypeScript effective option must be true: noUnusedLocals') { throw }
            $rejected = $true
        }
        if (-not $rejected) { throw 'TypeScript accepted the relaxed configuration.' }
    }
    finally { [IO.File]::WriteAllBytes($configPath, $originalConfig) }

    return @{
        compilerOptions=$configuration.compilerOptions; packageType='module'; emitExitCode=$emit.exitCode
        runtimeExitCode=$runtime.exitCode; packageNegativeExitCode=$negative.exitCode
        packageNegativeDiagnostic=$diagnostic; relaxedOption='noUnusedLocals'; relaxedRejected=$rejected
    }
}

function Invoke-WebEslintConfigurationProbe {
    param([string]$Node, [string]$Project, [string]$Language, [hashtable]$Environment)

    $extension = if ($Language -eq 'typeScript') { 'ts' } else { 'js' }
    $rule = if ($Language -eq 'typeScript') { '@typescript-eslint/no-explicit-any' } else { 'no-var' }
    $probe = Join-Path $Project "src/config-probe.$extension"
    $content = if ($Language -eq 'typeScript') { 'export const value: any = 1;' } else { 'var value = 1; console.log(value);' }
    Write-WebFixtureFile -Path $probe -Content $content
    try {
        $eslint = Join-Path (Split-Path -Parent $Project) 'node_modules/eslint/bin/eslint.js'
        $result = Invoke-WebToolProcess -Command $Node -Arguments @($eslint,'--format','json',$probe) -WorkingDirectory $Project -Environment $Environment
        if ($result.exitCode -ne 1) { throw 'ESLint did not reject the configuration probe.' }
        $diagnostics = @($result.output | ConvertFrom-Json -AsHashtable -ErrorAction Stop)
        $violations = @($diagnostics | ForEach-Object { $_.messages } | Where-Object { $_.ruleId -ceq $rule -and $_.severity -eq 2 })
        if ($violations.Count -lt 1) { throw "ESLint did not apply the expected rule: $rule" }
        return @{ ruleId=$rule; violations=$violations.Count; exitCode=$result.exitCode }
    }
    finally { Remove-Item -LiteralPath $probe -Force -ErrorAction SilentlyContinue }
}

function Get-WebConfigurationAssertion {
    param([string]$Path, [object[]]$Checks)

    $name = [IO.Path]::GetFileName($Path)
    $target = if ($Path -match '^templates/languages/([^/]+)/') { $Matches[1] } else { 'playwright' }
    $required = switch ($name) {
        'eslint.config.mjs' { @('lint') }
        '.htmlvalidate.json' { @('lint') }
        '.stylelintrc.json' { @('lint') }
        '.prettierrc.json' { @('format:check') }
        'tsconfig.json' { @('build') }
        'package.json' {
            if ($target -eq 'playwright') { @('package-consumer') }
            elseif ($target -eq 'typeScript') { @('lint','test','build') }
            elseif ($target -eq 'javaScript') { @('lint','test') }
            else { @('lint') }
        }
        'package-lock.json' { @('package-consumer') }
        default { throw "No configuration assertion is defined: $Path" }
    }
    $assertions = @()
    foreach ($name in $required) {
        $matchedChecks = @($Checks | Where-Object {
            $_.target -ceq $target -and $_.check -ceq $name -and
            $Path -cin @($_.templateFiles | ForEach-Object { $_.path })
        })
        if ($matchedChecks.Count -ne 1 -or $matchedChecks[0].passed -isnot [bool] -or -not $matchedChecks[0].passed -or $matchedChecks[0].exitCode -ne 0) {
            throw "Configuration consumer assertion failed: $Path/$name"
        }
        $assertions += [ordered]@{ check=$name; passed=$true; exitCode=$matchedChecks[0].exitCode }
    }
    return $assertions
}

function Invoke-WebConfigurationNegativeControl {
    param([string]$Node, [string]$NpmCli, [string]$Project, [string]$Name, [string]$Check, [hashtable]$Environment)

    $path = Join-Path $Project $Name
    $original = [IO.File]::ReadAllBytes($path)
    try {
        $invalid = if ($Name -eq '.htmlvalidate.json') { '{"rules":{"mycodexagent-invalid-rule":"error"}}' } else { '{ invalid configuration' }
        $expectedDiagnostic = if ($Name -eq '.htmlvalidate.json') { 'mycodexagent-invalid-rule' } else { $Name }
        [IO.File]::WriteAllText($path, $invalid, [Text.UTF8Encoding]::new($false))
        $result = Invoke-WebToolProcess -Command $Node -Arguments @($NpmCli,'run',$Check) -WorkingDirectory $Project -Environment $Environment
        $diagnostic = $result.output + $result.error
        if ($result.exitCode -eq 0 -or $diagnostic.IndexOf($expectedDiagnostic, [StringComparison]::OrdinalIgnoreCase) -lt 0) {
            throw "Consumer did not reject invalid $Name configuration."
        }
        return @{ name=$Name; check=$Check; exitCode=$result.exitCode; diagnostic=$diagnostic; expectedDiagnostic=$expectedDiagnostic }
    }
    finally { [IO.File]::WriteAllBytes($path, $original) }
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
        packageName='mycodexagent-web-fixture'; nodeVersion=$nodeVersion.output.Trim().TrimStart('v')
        eslintJsVersion='9.39.1'; eslintVersion='9.39.1'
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
            # npm scripts use the project-local dependency path, as in a real installation.
            $null = New-Item -ItemType Junction -Path (Join-Path $project 'node_modules') -Target (Join-Path $shared 'node_modules')
            Write-WebFixtureFile -Path (Join-Path $project 'src/add.ts') -Content 'export const add = (left: number, right: number): number => left + right;'
            Write-WebFixtureFile -Path (Join-Path $project 'tests/add.test.ts') -Content 'import { test, expect } from "@jest/globals"; import { add } from "../src/add.js"; test("adds values in ESM", () => { expect(import.meta.url).toMatch(/^file:/); expect(add(2, 3)).toBe(5); });'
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
        $formatArguments = @($prettier,'--write','--tab-width','4','--end-of-line','crlf') + @(if ($language -eq 'typeScript') { @('--print-width','120','--single-quote','--trailing-comma','all') }) + $fixtureFiles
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
            $checkResult = [ordered]@{ target=$language; check=$command; exitCode=$result.exitCode; passed=($result.exitCode -eq 0); templateFiles=$checkFiles; toolVersion=$toolVersion; output=$result.output; error=$result.error }
            if ($command -eq 'format:check' -and $language -eq 'javaScript' -and $result.exitCode -eq 0) {
                $checkResult.prettierQuoteProbe = Invoke-WebPrettierQuoteProbe -Node $node -Project $project -Prettier $prettier -Environment $environment
            }
            if ($command -eq 'format:check' -and $language -eq 'typeScript' -and $result.exitCode -eq 0) {
                $checkResult.typeScriptFormatProbe = Invoke-WebTypeScriptFormatProbe -Node $node -NpmCli $npmCli -Project $project -Environment $environment
            }
            if ($command -eq 'build' -and $language -eq 'typeScript' -and $result.exitCode -eq 0) {
                $checkResult.typeScriptExecution = Invoke-WebTypeScriptExecutionProbe -Node $node -Project $project -Environment $environment
            }
            if ($command -eq 'lint' -and $language -in @('javaScript','typeScript')) {
                $checkResult.eslintProbe = Invoke-WebEslintConfigurationProbe -Node $node -Project $project -Language $language -Environment $environment
            }
            $checks.Add($checkResult)
            if ($result.exitCode -ne 0) { throw "$language $command failed: $($result.output) $($result.error)" }
        }
        $negativeControls = switch ($language) {
            'html' { @{ Name='.htmlvalidate.json'; Check='lint' } }
            'css' { @{ Name='.stylelintrc.json'; Check='lint' } }
            'javaScript' { @{ Name='.prettierrc.json'; Check='format:check' } }
            'typeScript' { @{ Name='tsconfig.json'; Check='build' } }
        }
        $negative = Invoke-WebConfigurationNegativeControl -Node $node -NpmCli $npmCli -Project $project -Name $negativeControls.Name -Check $negativeControls.Check -Environment $environment
        $checkWithProbe = $checks | Where-Object { $_.target -eq $language -and $_.check -eq $negativeControls.Check } | Select-Object -First 1
        $checkWithProbe.configurationNegativeControl = $negative
        if ($language -in @('javaScript','typeScript')) {
            $coverage = Invoke-WebJestConfigurationCoverage -Node $node -Project $project -Environment $environment
            $configFile = @($templateFiles | Where-Object { $_.path.EndsWith('/jest.config.cjs') })
            $checks.Add([ordered]@{
                target=$language; check='jest-config-coverage'; exitCode=0; passed=$true
                templateFiles=$configFile; toolVersion=$toolVersion; coverageEvidence=$coverage
            })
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

function Test-WebInteger {
    param($Value)
    return ($Value -is [int] -or $Value -is [long])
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
        if (@(@('status','commit','runId') | Where-Object { $report[$_] -isnot [string] }).Count -gt 0 -or
            -not (Test-WebInteger $report['schemaVersion']) -or $report['schemaVersion'] -ne 1 -or $report.status -cne 'pass' -or
            $report.commit -cne $ExpectedCommit -or $report.runId -cne $ExpectedRunId -or $null -ne $report.error) {
            throw 'Web verification report identity or status is invalid.'
        }
        $required = @(
            'javaScript/gitignore','javaScript/format:check','javaScript/lint','javaScript/test',
            'javaScript/jest-config-coverage','typeScript/jest-config-coverage',
            'typeScript/gitignore','typeScript/format:check','typeScript/lint','typeScript/test','typeScript/build',
            'html/format:check','html/lint','css/format:check','css/lint','playwright/chromium','playwright/package-consumer'
        )
        $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        $coveredFiles = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        foreach ($check in @($report.checks)) {
            if ($check['target'] -isnot [string] -or $check['check'] -isnot [string]) { throw 'Invalid web check identity.' }
            if ($check.ContainsKey('toolVersion') -and $check['toolVersion'] -isnot [string]) { throw 'Invalid web tool version.' }
            $key = "$($check.target)/$($check.check)"
            if ($key -cnotin $required -or -not $seen.Add($key)) { throw "Unknown or duplicate web check: $key" }
            if ($check.passed -isnot [bool] -or -not $check.passed -or
                ($check['exitCode'] -isnot [int] -and $check['exitCode'] -isnot [long]) -or $check['exitCode'] -ne 0) {
                throw "Web check did not pass: $key"
            }
            if ($key -in @('javaScript/gitignore','typeScript/gitignore') -and
                (-not (Test-WebInteger $check['ignoredExitCode']) -or $check['ignoredExitCode'] -ne 0 -or
                -not (Test-WebInteger $check['retainedExitCode']) -or $check['retainedExitCode'] -ne 1)) {
                throw "Invalid Git ignore evidence: $key"
            }
            if (@($check.templateFiles).Count -eq 0) { throw "Web check has no template files: $key" }
            $fileNames = @(Get-WebCheckFileName -Check $check.check)
            foreach ($file in $check.templateFiles) {
                if ($file['path'] -isnot [string] -or $file['sha256'] -isnot [string]) { throw 'Invalid template identity.' }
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
            if ($key -eq 'typeScript/format:check' -and
                ($check.typeScriptFormatProbe.singleQuoteApplied -isnot [bool] -or -not $check.typeScriptFormatProbe.singleQuoteApplied -or
                $check.typeScriptFormatProbe.widthApplied -isnot [bool] -or -not $check.typeScriptFormatProbe.widthApplied -or
                $check.typeScriptFormatProbe.changedSettingsApplied -isnot [bool] -or -not $check.typeScriptFormatProbe.changedSettingsApplied)) {
                throw 'Invalid TypeScript format evidence.'
            }
            if ($key -eq 'typeScript/build') {
                $execution = $check.typeScriptExecution
                if ($null -eq $execution -or $execution['packageType'] -isnot [string] -or
                    $execution['packageNegativeDiagnostic'] -isnot [string] -or $execution['relaxedOption'] -isnot [string] -or $execution.packageType -cne 'module' -or
                    ($execution['emitExitCode'] -isnot [int] -and $execution['emitExitCode'] -isnot [long]) -or $execution['emitExitCode'] -ne 0 -or
                    ($execution['runtimeExitCode'] -isnot [int] -and $execution['runtimeExitCode'] -isnot [long]) -or $execution['runtimeExitCode'] -ne 0 -or
                    ($execution['packageNegativeExitCode'] -isnot [int] -and $execution['packageNegativeExitCode'] -isnot [long]) -or
                    $execution['packageNegativeExitCode'] -eq 0 -or
                    [string]$execution.packageNegativeDiagnostic -notmatch "Named export 'add' not found|Unexpected token 'export'|Cannot use import statement outside a module" -or
                    $execution.relaxedOption -cne 'noUnusedLocals' -or
                    $execution.relaxedRejected -isnot [bool] -or -not $execution.relaxedRejected) {
                    throw 'Invalid TypeScript execution evidence.'
                }
                Assert-WebTypeScriptConfiguration -Configuration @{ compilerOptions=$execution.compilerOptions }
            }
            if ($key -in @('javaScript/lint','typeScript/lint')) {
                $expectedRule = if ($check.target -eq 'typeScript') { '@typescript-eslint/no-explicit-any' } else { 'no-var' }
                if ($check.eslintProbe['ruleId'] -isnot [string] -or $check.eslintProbe.ruleId -cne $expectedRule -or -not (Test-WebInteger $check.eslintProbe['violations']) -or $check.eslintProbe['violations'] -lt 1 -or
                    ($check.eslintProbe['exitCode'] -isnot [int] -and $check.eslintProbe['exitCode'] -isnot [long]) -or $check.eslintProbe['exitCode'] -ne 1) {
                    throw "Invalid ESLint configuration probe: $key"
                }
            }
            if ($key -eq 'javaScript/format:check' -and
                ($check.prettierQuoteProbe.singleQuoteApplied -isnot [bool] -or -not $check.prettierQuoteProbe.singleQuoteApplied -or
                $check.prettierQuoteProbe.changedSettingApplied -isnot [bool] -or -not $check.prettierQuoteProbe.changedSettingApplied)) {
                throw 'Invalid Prettier quote configuration evidence.'
            }
            $negativeKey = switch ($key) {
                'html/lint' { '.htmlvalidate.json' }
                'css/lint' { '.stylelintrc.json' }
                'javaScript/format:check' { '.prettierrc.json' }
                'typeScript/build' { 'tsconfig.json' }
            }
            if ($negativeKey) {
                $negative = $check.configurationNegativeControl
                $expectedDiagnostic = if ($negativeKey -eq '.htmlvalidate.json') { 'mycodexagent-invalid-rule' } else { $negativeKey }
                if (@(@('name','check','expectedDiagnostic','diagnostic') | Where-Object { $negative[$_] -isnot [string] }).Count -gt 0 -or
                    $negative.name -cne $negativeKey -or $negative.check -cne $check.check -or
                    ($negative['exitCode'] -isnot [int] -and $negative['exitCode'] -isnot [long]) -or $negative['exitCode'] -eq 0 -or
                    $negative.expectedDiagnostic -cne $expectedDiagnostic -or
                    ([string]$negative.diagnostic).IndexOf($expectedDiagnostic, [StringComparison]::OrdinalIgnoreCase) -lt 0) {
                    throw "Invalid configuration negative control: $key"
                }
            }
            if ($key -in @('javaScript/jest-config-coverage','typeScript/jest-config-coverage')) {
                $evidence = $check.coverageEvidence
                $counts = @($evidence.coverage.s.Values)
                $integerFields = @('testsDiscovered','testsRun','testsPassed','testsFailed','coverageStatementsTotal','coverageStatementsCovered')
                if (@($integerFields | Where-Object { -not (Test-WebInteger $evidence[$_]) }).Count -gt 0 -or
                    @($counts | Where-Object { -not (Test-WebInteger $_) }).Count -gt 0 -or
                    @($check.templateFiles).Count -ne 1 -or
                    $check.templateFiles[0].path -cne "templates/languages/$($check.target)/jest.config.cjs" -or
                    $evidence.testSuccess -isnot [bool] -or -not $evidence.testSuccess -or
                    $evidence.testsDiscovered -lt 1 -or $evidence.testsRun -ne $evidence.testsDiscovered -or
                    $evidence.testsPassed -ne $evidence.testsRun -or $evidence.testsFailed -ne 0 -or
                    $counts.Count -lt 1 -or @($counts | Where-Object { $_ -le 0 }).Count -ne 0 -or
                    $evidence.coverageStatementsTotal -ne $counts.Count -or $evidence.coverageStatementsCovered -ne $counts.Count -or
                    @($evidence.coverage.f.Keys).Count -ne 0 -or @($evidence.coverage.b.Keys).Count -ne 0 -or
                    @(Compare-Object @($evidence.unmeasurableDimensions | Sort-Object) @('branches','functions')).Count -ne 0) {
                    throw "Invalid Jest configuration coverage: $key"
                }
            }
            elseif ($key -in @('playwright/chromium','playwright/package-consumer')) {
                $stats = $check.report.stats
                if (-not (Test-WebInteger $check['testsPassed']) -or
                    @(@('expected','unexpected','flaky','skipped') | Where-Object { -not (Test-WebInteger $stats[$_]) }).Count -gt 0 -or
                    $check['version'] -isnot [string] -or $check.report.config['version'] -isnot [string] -or
                    $check.version -cne '1.66.0' -or $check.report.config.version -cne $check.version -or $check.testsPassed -le 0 -or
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
        ($_.method_id -ceq 'consumer-configuration' -or
            ($_.method_id -ceq 'application-quality' -and $_.path -cmatch '^templates/languages/(javaScript|typeScript)/jest\.config\.cjs$')) -and (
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
            $_.check -in @('lint','format:check','build','test','package-consumer','jest-config-coverage') -and $path -cin @($_.templateFiles | ForEach-Object { $_.path })
        })
        if ($matching.Count -eq 0) { throw "No consumer check for web template: $path" }
        $check = $matching[0]
        if ($check['toolVersion'] -isnot [string] -or [string]::IsNullOrWhiteSpace($check['toolVersion'])) { throw "Web tool version is missing: $path" }
        $time = [DateTime]::UtcNow.ToString('O')
        $method = [string]$contract.method_id
        if ($method -ceq 'application-quality') {
            $coverageCheck = @($matching | Where-Object check -CEQ 'jest-config-coverage')
            if ($coverageCheck.Count -ne 1) { throw "Missing Jest configuration coverage: $path" }
            $evidence = $coverageCheck[0].coverageEvidence
            $metrics = [ordered]@{
                testsDiscovered=$evidence.testsDiscovered; testsRun=$evidence.testsRun
                testsPassed=$evidence.testsPassed; testsFailed=$evidence.testsFailed
                coverageStatementsCovered=$evidence.coverageStatementsCovered; coverageStatementsTotal=$evidence.coverageStatementsTotal
            }
            if (@(Compare-Object @($contract.required_metrics.Split(';') | Sort-Object) @($metrics.Keys | Sort-Object)).Count -ne 0) {
                throw "Unsupported Jest configuration coverage contract: $path"
            }
        }
        else {
            $assertions = @(Get-WebConfigurationAssertion -Path $path -Checks $web.checks)
            $metrics = [ordered]@{
                syntaxParsePassed=1; consumerLoadPassed=1
                consumerAssertionsPassed=@($assertions | Where-Object { $_.passed }).Count
                consumerAssertionsFailed=@($assertions | Where-Object { -not $_.passed }).Count
            }
        }
        $raw = [ordered]@{
            path=$path; commit=$ExpectedCommit; runId=$ExpectedRunId; generatedAtUtc=$time
            methodId=$method; tool='Web template consumer'; toolVersion=$check.toolVersion
            result='pass'; metrics=$metrics; checks=$matching
        }
        if ($method -ceq 'consumer-configuration') { $raw.assertions = $assertions }
        $stream = [IO.MemoryStream]::new([Text.Encoding]::UTF8.GetBytes($path))
        try { $digest = (Get-FileHash -InputStream $stream -Algorithm SHA256).Hash.ToLowerInvariant() }
        finally { $stream.Dispose() }
        $rawName = "raw/web-$digest.json"
        $rawPath = Join-Path $EvidenceDirectory $rawName
        [IO.File]::WriteAllText($rawPath, (ConvertTo-Json -InputObject $raw -Depth 30), [Text.UTF8Encoding]::new($false))
        $rows.Add([ordered]@{
            path=$path; commit=$ExpectedCommit; runId=$ExpectedRunId; generatedAtUtc=$time
            methodId=$method; tool='Web template consumer'; toolVersion=$check.toolVersion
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
