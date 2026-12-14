BeforeAll {
    $modulePath = Join-Path $PSScriptRoot '..\scripts\TemplateApplicationEvidence.psm1'
    Import-Module $modulePath -Force
}

Describe 'Template application evidence consumers' {
    It 'reports truthful Pester test and coverage counters and blocks unsupported contract indicators' {
        $repo = Join-Path ([IO.Path]::GetTempPath()) ('template-app-test-' + [guid]::NewGuid().ToString('N'))
        $config = Join-Path $repo 'pester/Pester.config.psd1'
        $fixture = Join-Path $repo 'sample'
        $null = New-Item -ItemType Directory -Path (Split-Path $config -Parent) -Force
        $null = New-Item -ItemType Directory -Path (Join-Path $fixture 'src') -Force
        $null = New-Item -ItemType Directory -Path (Join-Path $fixture 'tests') -Force
        [IO.File]::WriteAllText($config, '@{ Run = @{ Path = ''tests'' }; CodeCoverage = @{ Enabled = $true; Path = @(''src'') }; TestResult = @{ Enabled = $true; OutputFormat = ''NUnitXml''; OutputPath = ''TestResults/pester.xml'' } }')
        [IO.File]::WriteAllText((Join-Path $fixture 'src/Greeting.psm1'), 'function Get-Greeting { ''hi'' }')
        [IO.File]::WriteAllText((Join-Path $fixture 'tests/Greeting.Tests.ps1'), 'Describe ''x'' { It ''x'' { $true | Should -BeTrue } }')
        $repoRoot = $repo
        $evidence = Join-Path $env:TEMP ('template-app-evidence-' + [guid]::NewGuid().ToString('N'))
        $invoker = {
            param($Command, $Arguments, $WorkingDirectory, $Environment)
            if ($Command -notmatch 'pwsh' -or $Arguments[-1] -notmatch 'invoke-pester\.ps1' -or $Environment.Count -ne 0) { throw 'Unexpected Pester child-process command.' }
            $null = New-Item -ItemType Directory -Path (Join-Path $WorkingDirectory 'TestResults') -Force
            $nunit = '<?xml version="1.0"?><test-results total="1" failures="0" errors="0" not-run="0" skipped="0" ignored="0" inconclusive="0"><test-suite><results><test-case name="passes" executed="True" success="True" result="Success" /></results></test-suite></test-results>'
            $coverage = '<?xml version="1.0"?><report name="Pester"><sourcefile name="Greeting.psm1"><counter type="INSTRUCTION" missed="0" covered="2" /></sourcefile><counter type="INSTRUCTION" missed="0" covered="2"/><counter type="LINE" missed="0" covered="1"/><counter type="METHOD" missed="0" covered="1"/></report>'
            [IO.File]::WriteAllText((Join-Path $WorkingDirectory 'TestResults/pester.xml'), $nunit)
            [IO.File]::WriteAllText((Join-Path $WorkingDirectory 'coverage.xml'), $coverage)
            return [pscustomobject]@{ ExitCode = 0; Output = ''; Error = '' }
        }.GetNewClosure()

        try {
            $result = Invoke-TemplateApplicationEvidence -Kind Pester -RepositoryRoot $repoRoot -ConfigurationPath 'pester/Pester.config.psd1' -FixturePath 'sample' -ExpectedCommit ('a' * 40) -ExpectedRunId 'pester-unit-test' -EvidenceDirectory $evidence -ProcessInvoker $invoker
            $result.status | Should -Be 'blocked'
            $result.testsDiscovered | Should -Be 1
            $result.testsRun | Should -Be 1
            $result.testsPassed | Should -Be 1
            $result.testsFailed | Should -Be 0
            $result.otherMeasuredCoverage.instructionsCovered | Should -Be 2
            $result.coverageStatementsCovered | Should -BeNullOrEmpty
            $result.coverageBranchesCovered | Should -BeNullOrEmpty
            $result.coverageFunctionsCovered | Should -BeNullOrEmpty
            ($result.reasons -join ' ') | Should -Match 'no statement, branch, or function counters'
            $result.results.Count | Should -Be 0
            $result.failures[0].metrics.testsPassed | Should -Be 1
            $result.failures[0].rawReports.pesterNUnit.path | Should -Not -BeNullOrEmpty
            $rawNUnitPath = Join-Path $evidence $result.failures[0].rawReports.pesterNUnit.path
            (Test-Path -LiteralPath $rawNUnitPath) | Should -BeTrue
            (Get-FileHash -LiteralPath $rawNUnitPath -Algorithm SHA256).Hash.ToLowerInvariant() | Should -Be $result.failures[0].rawReports.pesterNUnit.sha256
            $result.reportPath | Should -Exist
            $nextResult = Invoke-TemplateApplicationEvidence -Kind Pester -RepositoryRoot $repoRoot -ConfigurationPath 'pester/Pester.config.psd1' -FixturePath 'sample' -ExpectedCommit ('a' * 40) -ExpectedRunId 'pester-unit-test' -EvidenceDirectory $evidence -ProcessInvoker $invoker
            $nextResult.reportPath | Should -Not -Be $result.reportPath
            $result.reportPath | Should -Exist
            $nextResult.reportPath | Should -Exist
        }
        finally { Remove-Item -LiteralPath $repo,$evidence -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It 'reports Playwright discoveries and does not invent coverage counters' {
        $repo = Join-Path ([IO.Path]::GetTempPath()) ('template-app-test-' + [guid]::NewGuid().ToString('N'))
        $project = Join-Path $repo 'project'
        $null = New-Item -ItemType Directory -Path (Join-Path $project 'tests/e2e') -Force
        [IO.File]::WriteAllText((Join-Path $project 'package.json'), '{"name":"fixture","private":true}')
        [IO.File]::WriteAllText((Join-Path $project 'package-lock.json'), '{"name":"fixture","lockfileVersion":3,"packages":{}}')
        [IO.File]::WriteAllText((Join-Path $project 'playwright.config.ts'), 'export default {}')
        [IO.File]::WriteAllText((Join-Path $project 'tests/e2e/test.spec.ts'), 'test("sample", async () => {})')
        $invoker = {
            param($Command, $Arguments, $WorkingDirectory, $Environment)
            if ($Command -notmatch 'npm|node' -or -not (Test-Path -LiteralPath $WorkingDirectory -PathType Container)) { throw 'Unexpected Playwright child-process command.' }
            if ($Arguments -contains 'test') {
                $report = @{ config = @{ version = '1.66.0' }; stats = @{ expected = 1; unexpected = 0; skipped = 0; flaky = 0 }; suites = @(@{ title = 'suite'; file = 'test.spec.ts'; suites = @(); specs = @(@{ title = 'spec'; tests = @(@{ title = 'passes'; status = 'expected'; expectedStatus = 'passed'; results = @(@{ status = 'passed' }) }) }) }) }
                [IO.File]::WriteAllText($Environment.PLAYWRIGHT_JSON_OUTPUT_FILE, (ConvertTo-Json -InputObject $report -Depth 12))
            }
            return [pscustomobject]@{ ExitCode = 0; Output = ''; Error = '' }
        }.GetNewClosure()
        $evidence = Join-Path $env:TEMP ('template-app-evidence-' + [guid]::NewGuid().ToString('N'))

        try {
            $result = Invoke-TemplateApplicationEvidence -Kind Playwright -RepositoryRoot $repo -ConfigurationPath 'project/playwright.config.ts' -FixturePath 'project' -ExpectedCommit ('b' * 40) -ExpectedRunId 'playwright-unit-test' -EvidenceDirectory $evidence -ProcessInvoker $invoker
            $result.status | Should -Be 'blocked'
            $result.toolVersion | Should -Be '1.66.0'
            $result.testsDiscovered | Should -Be 1
            $result.testsRun | Should -Be 1
            $result.testsPassed | Should -Be 1
            $result.coverageStatementsCovered | Should -BeNullOrEmpty
            $result.coverageBranchesCovered | Should -BeNullOrEmpty
            $result.coverageFunctionsCovered | Should -BeNullOrEmpty
            ($result.reasons -join ' ') | Should -Match 'do not measure statement, branch, or function coverage'
            $result.results.Count | Should -Be 0
            $result.failures[0].metrics.testsPassed | Should -Be 1
            $result.failures[0].rawReports.playwrightJson.path | Should -Not -BeNullOrEmpty
            $rawPlaywrightPath = Join-Path $evidence $result.failures[0].rawReports.playwrightJson.path
            (Test-Path -LiteralPath $rawPlaywrightPath) | Should -BeTrue
            (Get-FileHash -LiteralPath $rawPlaywrightPath -Algorithm SHA256).Hash.ToLowerInvariant() | Should -Be $result.failures[0].rawReports.playwrightJson.sha256
            $result.reportPath | Should -Exist
        }
        finally { Remove-Item -LiteralPath $repo,$evidence -Recurse -Force -ErrorAction SilentlyContinue }
    }

    It 'rejects paths outside the repository before invoking a consumer' {
        $root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
        $evidence = Join-Path $env:TEMP ('template-app-evidence-' + [guid]::NewGuid().ToString('N'))
        $result = Invoke-TemplateApplicationEvidence -Kind Pester -RepositoryRoot $root -ConfigurationPath '..\outside.psd1' -FixturePath 'docs/verification/samples/frameworks/pester' -ExpectedCommit ('c' * 40) -ExpectedRunId 'path-boundary-test' -EvidenceDirectory $evidence
        $result.status | Should -Be 'failed'
        ($result.reasons -join ' ') | Should -Match 'remain inside the repository'
        Remove-Item -LiteralPath $evidence -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'rejects inconsistent Pester coverage totals' {
        $path = Join-Path ([IO.Path]::GetTempPath()) ('bad-coverage-' + [guid]::NewGuid().ToString('N') + '.xml')
        [IO.File]::WriteAllText($path, '<report><sourcefile name="a"><counter type="INSTRUCTION" missed="1" covered="1" /></sourcefile><counter type="INSTRUCTION" missed="0" covered="2"/><counter type="LINE" missed="0" covered="1"/><counter type="METHOD" missed="0" covered="1"/></report>')
        try {
            { InModuleScope TemplateApplicationEvidence -Parameters @{ CoveragePath = $path } { param($CoveragePath) Get-ApplicationCoverageMetricsFromJaCoCo -Path $CoveragePath } } | Should -Throw '*totals disagree*'
        }
        finally { Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue }
    }
}
