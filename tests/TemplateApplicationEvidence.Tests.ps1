BeforeAll {
    $modulePath = Join-Path $PSScriptRoot '..\scripts\TemplateApplicationEvidence.psm1'
    Import-Module $modulePath -Force
}

Describe 'Template application evidence consumers' {
    It 'rejects malformed NUnit counters and roots' {
        InModuleScope TemplateApplicationEvidence -Parameters @{ directory=$TestDrive } {
            param($directory)
            $file = Join-Path $directory 'invalid-nunit.xml'
            foreach ($case in @(
                @{ xml='<wrong/>'; error='*unexpected root*' }
                @{ xml='<test-results total="1"/>'; error='*missing required counters*' }
                @{ xml='<test-results total="bad" failures="0" errors="0" not-run="0"/>'; error='*non-integer*' }
                @{ xml='<test-results total="1" failures="0" errors="0" not-run="0"/>'; error='*do not agree*' }
                @{ xml='<test-results total="0" failures="0" errors="0" not-run="1"/>'; error='*inconsistent skipped*' }
            )) {
                [IO.File]::WriteAllText($file, $case.xml)
                { Get-ApplicationTestMetricsFromNUnit -Path $file } | Should -Throw $case.error
            }
        }
    }

    It 'rejects incomplete JaCoCo counter inventories' {
        InModuleScope TemplateApplicationEvidence -Parameters @{ directory=$TestDrive } {
            param($directory)
            $file = Join-Path $directory 'invalid-jacoco.xml'
            foreach ($case in @(
                @{ xml='<report/>'; error='*missing INSTRUCTION*' }
                @{ xml='<report><counter type="INSTRUCTION" covered="1" missed="0"/><counter type="LINE" covered="1" missed="0"/><counter type="METHOD" covered="1" missed="0"/></report>'; error='*no source-file*' }
                @{ xml='<report><sourcefile><counter type="INSTRUCTION" covered="0" missed="0"/></sourcefile><counter type="INSTRUCTION" covered="0" missed="0"/><counter type="LINE" covered="0" missed="0"/><counter type="METHOD" covered="0" missed="0"/></report>'; error='*empty measurable*' }
            )) {
                [IO.File]::WriteAllText($file, $case.xml)
                { Get-ApplicationCoverageMetricsFromJaCoCo -Path $file } | Should -Throw $case.error
            }
        }
    }
    It 'rejects missing configuration, incomplete Playwright fixtures and missing tools' {
        $repo = Join-Path $TestDrive 'missing-consumers'
        $fixture = Join-Path $repo 'sample'
        $evidence = Join-Path $TestDrive 'missing-consumers-evidence'
        $null = New-Item -ItemType Directory -Path $fixture -Force
        $arguments = @{ RepositoryRoot=$repo; ConfigurationPath='sample/config.psd1'; FixturePath='sample'; ExpectedCommit=('a' * 40); ExpectedRunId='missing'; EvidenceDirectory=$evidence }
        $result = Invoke-TemplateApplicationEvidence @arguments -Kind Pester
        ($result.reasons -join ' ') | Should -Match 'required configuration file or fixture directory is missing'
        [IO.File]::WriteAllText((Join-Path $fixture 'config.psd1'), '@{}')
        $result = Invoke-TemplateApplicationEvidence @arguments -Kind Playwright
        ($result.reasons -join ' ') | Should -Match 'package lock and package manifest'
        InModuleScope TemplateApplicationEvidence -Parameters @{ arguments=$arguments; fixture=$fixture } {
            param($arguments,$fixture)
            Mock Get-Module { @() } -ParameterFilter { $Name -eq 'Pester' }
            $result = Invoke-TemplateApplicationEvidence @arguments -Kind Pester
            ($result.reasons -join ' ') | Should -Match 'Pester 6.3.0 or newer is unavailable'
            [IO.File]::WriteAllText((Join-Path $fixture 'package.json'), '{}')
            [IO.File]::WriteAllText((Join-Path $fixture 'package-lock.json'), '{}')
            $executable = (Get-Process -Id $PID).Path
            Mock Get-Command {
                if ($Name -eq 'node') { [pscustomobject]@{ Source=$executable } }
                elseif ($Name -eq 'npm.cmd') { [pscustomobject]@{ Source=(Join-Path $fixture 'missing/npm.cmd') } }
            }
            $result = Invoke-TemplateApplicationEvidence @arguments -Kind Playwright
            ($result.reasons -join ' ') | Should -Match 'npm CLI JavaScript entry point is unavailable'
        }
    }

    It 'reports Playwright installation, browser setup and reporter failures without installing tools' {
        $repo = Join-Path $TestDrive 'playwright-boundary'
        $project = Join-Path $repo 'project'
        $evidence = Join-Path $TestDrive 'playwright-boundary-evidence'
        $null = New-Item -ItemType Directory -Path $project -Force
        [IO.File]::WriteAllText((Join-Path $project 'package.json'), '{"name":"fixture"}')
        [IO.File]::WriteAllText((Join-Path $project 'package-lock.json'), '{}')
        [IO.File]::WriteAllText((Join-Path $project 'playwright.config.ts'), 'export default {}')
        $arguments = @{ Kind='Playwright'; RepositoryRoot=$repo; ConfigurationPath='project/playwright.config.ts'; FixturePath='project'; ExpectedCommit=('b' * 40); ExpectedRunId='boundary'; EvidenceDirectory=$evidence }
        foreach ($stage in @('install','browser','report','failed-test')) {
            $invoker = {
                param($command,$argsList,$workingDirectory,$environment)
                if (-not $command -or -not (Test-Path -LiteralPath $workingDirectory -PathType Container)) { throw 'Invalid consumer invocation.' }
                $current = if ($argsList -contains 'ci') { 'install' } elseif ($argsList -contains 'chromium') { 'browser' } else { 'report' }
                if ($stage -eq 'failed-test' -and $current -eq 'report') {
                    $json = '{"config":{"version":"1.0"},"stats":{"expected":0,"unexpected":1,"skipped":0,"flaky":0},"suites":[{"specs":[{"tests":[{"status":"unexpected","expectedStatus":"passed","results":[{"status":"failed"}]}]}]}]}'
                    [IO.File]::WriteAllText($environment.PLAYWRIGHT_JSON_OUTPUT_FILE, $json)
                    return [pscustomobject]@{ ExitCode=1; Output=''; Error='test failed' }
                }
                [pscustomobject]@{ ExitCode=$(if ($current -eq $stage -and $stage -ne 'report') { 1 } else { 0 }); Output=''; Error='fixture failure' }
            }.GetNewClosure()
            $result = Invoke-TemplateApplicationEvidence @arguments -ProcessInvoker $invoker
            $result.status | Should -Be 'failed'
            $expected = switch ($stage) {
                'install' { 'npm ci failed' }
                'browser' { 'Chromium installation/check failed' }
                'report' { 'did not emit its JSON reporter' }
                'failed-test' { 'Playwright reported a failed' }
            }
            ($result.reasons -join ' ') | Should -Match $expected
        }
    }

    It 'reports missing Pester output files and a failed consumer exit' {
        $repo = Join-Path $TestDrive 'pester-boundary'
        $fixture = Join-Path $repo 'sample'
        $evidence = Join-Path $TestDrive 'pester-boundary-evidence'
        $null = New-Item -ItemType Directory -Path (Join-Path $fixture 'src'),(Join-Path $fixture 'tests') -Force
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot '../templates/frameworks/pester/Pester.config.psd1') -Destination (Join-Path $repo 'Pester.config.psd1')
        [IO.File]::WriteAllText((Join-Path $fixture 'src/Greeting.psm1'), 'function Get-Greeting { 1 }')
        [IO.File]::WriteAllText((Join-Path $fixture 'tests/Greeting.Tests.ps1'), '# fixture')
        $arguments = @{ Kind='Pester'; RepositoryRoot=$repo; ConfigurationPath='Pester.config.psd1'; FixturePath='sample'; ExpectedCommit=('a' * 40); ExpectedRunId='boundary'; EvidenceDirectory=$evidence }
        $noOutput = { [pscustomobject]@{ ExitCode=0; Output=''; Error='' } }
        $result = Invoke-TemplateApplicationEvidence @arguments -ProcessInvoker $noOutput
        $result.status | Should -Be 'failed'
        ($result.reasons -join ' ') | Should -Match 'did not emit the configured NUnit'
        $onlyTests = {
            param($command,$arguments,$workingDirectory,$environment)
            if (-not $command -or $arguments -notcontains '-NoProfile' -or $environment.Count -ne 0) { throw 'Invalid Pester invocation.' }
            $null = New-Item -ItemType Directory -Path (Join-Path $workingDirectory 'TestResults') -Force
            [IO.File]::WriteAllText((Join-Path $workingDirectory 'TestResults/pester.xml'), '<test-results total="1" failures="0" errors="0" not-run="0"><test-case executed="True" success="True" result="Success"/></test-results>')
            [pscustomobject]@{ ExitCode=0; Output=''; Error='' }
        }
        $result = Invoke-TemplateApplicationEvidence @arguments -ProcessInvoker $onlyTests
        $result.status | Should -Be 'failed'
        ($result.reasons -join ' ') | Should -Match 'did not emit its coverage XML'
        $failed = {
            param($command,$arguments,$workingDirectory,$environment)
            if (-not $command -or $arguments -notcontains '-NoProfile' -or $environment.Count -ne 0) { throw 'Invalid Pester invocation.' }
            $null = New-Item -ItemType Directory -Path (Join-Path $workingDirectory 'TestResults') -Force
            [IO.File]::WriteAllText((Join-Path $workingDirectory 'TestResults/pester.xml'), '<test-results total="1" failures="0" errors="0" not-run="0"><test-case executed="True" success="True" result="Success"/></test-results>')
            [IO.File]::WriteAllText((Join-Path $workingDirectory 'coverage.xml'), '<report><sourcefile name="x"><counter type="INSTRUCTION" missed="0" covered="1"/></sourcefile><counter type="INSTRUCTION" missed="0" covered="1"/><counter type="LINE" missed="0" covered="1"/><counter type="METHOD" missed="0" covered="1"/></report>')
            [pscustomobject]@{ ExitCode=1; Output=''; Error='failed' }
        }
        $result = Invoke-TemplateApplicationEvidence @arguments -ProcessInvoker $failed
        $result.status | Should -Be 'failed'
        ($result.reasons -join ' ') | Should -Match 'Pester reported a failed'
    }

    It 'runs the real Pester consumer in a clean committed fixture and retains its measured reports' {
        $repo = Join-Path $TestDrive 'pester-repository'
        $evidence = Join-Path $TestDrive 'pester-evidence'
        $fixture = Join-Path $repo 'sample'
        $null = New-Item -ItemType Directory -Path (Join-Path $fixture 'src'),(Join-Path $fixture 'tests') -Force
        $config = Join-Path $repo 'Pester.config.psd1'
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot '../templates/frameworks/pester/Pester.config.psd1') -Destination $config
        [IO.File]::WriteAllText((Join-Path $fixture 'src/Greeting.psm1'), 'function Get-Greeting { ''hello'' }')
        [IO.File]::WriteAllText((Join-Path $fixture 'tests/Greeting.Tests.ps1'), @'
BeforeAll { Import-Module (Join-Path $PSScriptRoot '../src/Greeting.psm1') -Force }
Describe 'Greeting' { It 'returns hello' { Get-Greeting | Should -Be 'hello' } }
'@)
        & git -C $repo init --quiet
        & git -C $repo add --all
        & git -C $repo -c user.name=Fixture -c user.email=fixture@example.invalid commit --quiet -m fixture
        $commit = (& git -C $repo rev-parse HEAD).Trim()
        $result = Invoke-TemplateApplicationEvidence -Kind Pester -RepositoryRoot $repo -ConfigurationPath 'Pester.config.psd1' -FixturePath 'sample' -ExpectedCommit $commit -ExpectedRunId 'real-pester' -EvidenceDirectory $evidence
        $result.testsPassed | Should -Be 1
        $result.otherMeasuredCoverage.instructionsCovered | Should -Be $result.otherMeasuredCoverage.instructionsTotal
        $result.otherMeasuredCoverage.instructionsTotal | Should -BeGreaterThan 0
        $result.worktreeCleanAtEnd | Should -BeTrue
        $result.targetFilesMatchCommit | Should -BeTrue
        $result.status | Should -Be 'pass'
        $result.results.Count | Should -Be 1
        $result.failures.Count | Should -Be 0
        foreach ($report in $result.rawReports.Values) {
            (Get-FileHash -LiteralPath (Join-Path $evidence $report.path) -Algorithm SHA256).Hash.ToLowerInvariant() | Should -Be $report.sha256
        }
    }

    It 'checks tracked and changed targets against a real isolated Git commit' {
        $repo = Join-Path $TestDrive 'repository-state'
        $null = New-Item -ItemType Directory -Path $repo
        & git -C $repo init --quiet
        [IO.File]::WriteAllText((Join-Path $repo 'target.txt'), 'original')
        & git -C $repo add -- target.txt
        & git -C $repo -c user.name=Fixture -c user.email=fixture@example.invalid commit --quiet -m fixture
        $commit = (& git -C $repo rev-parse HEAD).Trim()
        InModuleScope TemplateApplicationEvidence -Parameters @{ repo=$repo; commit=$commit } {
            param($repo,$commit)
            $state = Get-ApplicationEvidenceRepositoryState -RepositoryRoot $repo -ExpectedCommit $commit -TargetPaths @('target.txt')
            $state.IsValid | Should -BeTrue
            [IO.File]::WriteAllText((Join-Path $repo 'target.txt'), 'changed')
            $state = Get-ApplicationEvidenceRepositoryState -RepositoryRoot $repo -ExpectedCommit $commit -TargetPaths @('target.txt','missing.txt')
            $state.IsValid | Should -BeFalse
            $state.PathFailures.Count | Should -Be 2
            ($state.PathFailures -join ' ') | Should -Match 'differs from expected commit'
            ($state.PathFailures -join ' ') | Should -Match 'not tracked'
        }
    }

    It 'passes environment to a real isolated consumer process' {
        InModuleScope TemplateApplicationEvidence -Parameters @{ scratch=$TestDrive } {
            param($scratch)
            $result = Invoke-ApplicationEvidenceProcess -Command (Get-Process -Id $PID).Path -Arguments @('-NoProfile','-Command','$env:MYCODEXAGENT_PROBE') -WorkingDirectory $scratch -Environment @{ MYCODEXAGENT_PROBE='fixture-value' }
            $result.ExitCode | Should -Be 0
            $result.Output.Trim() | Should -Be 'fixture-value'
        }
    }
    It 'rejects missing and malformed consumer reports' {
        $missing = Join-Path $TestDrive 'missing.xml'
        InModuleScope TemplateApplicationEvidence -Parameters @{ missing=$missing; scratch=$TestDrive } {
            param($missing,$scratch)
            $missingPath = $missing
            { Get-ApplicationTestMetricsFromNUnit -Path $missingPath } | Should -Throw '*missing*'
            { Get-ApplicationCoverageMetricsFromJaCoCo -Path $missingPath } | Should -Throw '*missing*'
            { Get-PlaywrightTestMetricsFromJson -Json '{"config":{"version":null},"stats":{},"suites":[]}' } | Should -Throw '*missing suites, stats, or the consumer version*'
            $file = Join-Path $scratch 'invalid-coverage.xml'
            [IO.File]::WriteAllText($file, '<wrong/>')
            { Get-ApplicationCoverageMetricsFromJaCoCo -Path $file } | Should -Throw '*report root*'
            [IO.File]::WriteAllText($file, '<report><counter type="LINE" missed="bad" covered="1"/></report>')
            { Get-ApplicationCoverageMetricsFromJaCoCo -Path $file } | Should -Throw '*invalid LINE missed*'
            [IO.File]::WriteAllText($file, '<report><counter type="LINE" missed="0" covered="1"/><counter type="LINE" missed="0" covered="1"/></report>')
            { Get-ApplicationCoverageMetricsFromJaCoCo -Path $file } | Should -Throw '*duplicate counter*'
        }
    }

    It 'counts nested Playwright skipped, failed and unrun cases and rejects inconsistent totals' {
        InModuleScope TemplateApplicationEvidence {
            $report = @{
                config = @{ version='1.0' }
                stats = @{ expected=1; unexpected=1; skipped=1; flaky=0 }
                suites = @(@{ suites=@(@{ specs=@(@{ tests=@(
                    @{ status='expected'; expectedStatus='passed'; results=@(@{ status='passed' }) }
                    @{ status='unexpected'; expectedStatus='passed'; results=@(@{ status='failed' }) }
                    @{ status='skipped'; results=@() }
                    @{ status='expected'; results=@() }
                ) }) }) })
            }
            $metrics = Get-PlaywrightTestMetricsFromJson -Json ($report | ConvertTo-Json -Depth 15)
            $metrics.TestsDiscovered | Should -Be 4
            $metrics.TestsRun | Should -Be 2
            $metrics.TestsPassed | Should -Be 1
            $metrics.TestsFailed | Should -Be 1
            $metrics.TestsSkipped | Should -Be 1
            $metrics.TestsNotRun | Should -Be 1
            $report.stats.expected = 2
            { Get-PlaywrightTestMetricsFromJson -Json ($report | ConvertTo-Json -Depth 15) } | Should -Throw '*counts*inconsistent*'
            $report.stats.Remove('flaky')
            { Get-PlaywrightTestMetricsFromJson -Json ($report | ConvertTo-Json -Depth 15) } | Should -Throw '*valid flaky*'
        }
    }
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
            $coverage = '<?xml version="1.0"?><report name="Pester"><sourcefile name="Greeting.psm1"><counter type="INSTRUCTION" missed="1" covered="2" /></sourcefile><counter type="INSTRUCTION" missed="1" covered="2"/><counter type="LINE" missed="0" covered="1"/><counter type="METHOD" missed="0" covered="1"/></report>'
            [IO.File]::WriteAllText((Join-Path $WorkingDirectory 'TestResults/pester.xml'), $nunit)
            [IO.File]::WriteAllText((Join-Path $WorkingDirectory 'coverage.xml'), $coverage)
            return [pscustomobject]@{ ExitCode = 0; Output = ''; Error = '' }
        }.GetNewClosure()

        try {
            $result = Invoke-TemplateApplicationEvidence -Kind Pester -RepositoryRoot $repoRoot -ConfigurationPath 'pester/Pester.config.psd1' -FixturePath 'sample' -ExpectedCommit ('a' * 40) -ExpectedRunId 'pester-unit-test' -EvidenceDirectory $evidence -ProcessInvoker $invoker
            $result.status | Should -Be 'blocked' -Because ($result.reasons -join ' | ')
            $result.testsDiscovered | Should -Be 1
            $result.testsRun | Should -Be 1
            $result.testsPassed | Should -Be 1
            $result.testsFailed | Should -Be 0
            $result.otherMeasuredCoverage.instructionsCovered | Should -Be 2
            $result.coverageStatementsCovered | Should -BeNullOrEmpty
            $result.coverageBranchesCovered | Should -BeNullOrEmpty
            $result.coverageFunctionsCovered | Should -BeNullOrEmpty
            ($result.reasons -join ' ') | Should -Match 'instruction, line, or method coverage is incomplete'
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
        & git -C $repo init --quiet
        & git -C $repo add --all
        & git -C $repo -c user.name=Fixture -c user.email=fixture@example.invalid commit --quiet -m fixture
        $commit = (& git -C $repo rev-parse HEAD).Trim()
        $invoker = {
            param($Command, $Arguments, $WorkingDirectory, $Environment)
            if ($Command -notmatch 'npm|node' -or -not (Test-Path -LiteralPath $WorkingDirectory -PathType Container)) { throw 'Unexpected Playwright child-process command.' }
            if ($Arguments -contains '--list') {
                if ((Get-Content (Join-Path $WorkingDirectory 'playwright.config.ts') -Raw) -ne 'export default {') { throw 'Invalid configuration probe was not applied.' }
                return [pscustomobject]@{ ExitCode=1; Output=''; Error='SyntaxError: Unexpected end of input' }
            }
            if ($Arguments -contains 'test') {
                $report = @{ config = @{ version = '1.66.0' }; stats = @{ expected = 1; unexpected = 0; skipped = 0; flaky = 0 }; suites = @(@{ title = 'suite'; file = 'test.spec.ts'; suites = @(); specs = @(@{ title = 'spec'; tests = @(@{ title = 'passes'; status = 'expected'; expectedStatus = 'passed'; results = @(@{ status = 'passed' }) }) }) }) }
                [IO.File]::WriteAllText($Environment.PLAYWRIGHT_JSON_OUTPUT_FILE, (ConvertTo-Json -InputObject $report -Depth 12))
            }
            return [pscustomobject]@{ ExitCode = 0; Output = ''; Error = '' }
        }.GetNewClosure()
        $evidence = Join-Path $env:TEMP ('template-app-evidence-' + [guid]::NewGuid().ToString('N'))

        try {
            $result = Invoke-TemplateApplicationEvidence -Kind Playwright -RepositoryRoot $repo -ConfigurationPath 'project/playwright.config.ts' -FixturePath 'project' -ExpectedCommit $commit -ExpectedRunId 'playwright-unit-test' -EvidenceDirectory $evidence -ProcessInvoker $invoker
            $result.status | Should -Be 'pass'
            $result.configurationProbe.positiveExitCode | Should -Be 0
            $result.configurationProbe.negativeExitCode | Should -Be 1
            $result.configurationProbe.diagnostic | Should -Match 'SyntaxError'
            $result.toolVersion | Should -Be '1.66.0'
            $result.testsDiscovered | Should -Be 1
            $result.testsRun | Should -Be 1
            $result.testsPassed | Should -Be 1
            $result.coverageStatementsCovered | Should -BeNullOrEmpty
            $result.coverageBranchesCovered | Should -BeNullOrEmpty
            $result.coverageFunctionsCovered | Should -BeNullOrEmpty
            $result.results.Count | Should -Be 1
            $result.failures.Count | Should -Be 0
            $result.results[0].metrics.testsPassed | Should -Be 1
            $result.results[0].rawReports.playwrightJson.path | Should -Not -BeNullOrEmpty
            $rawPlaywrightPath = Join-Path $evidence $result.results[0].rawReports.playwrightJson.path
            (Test-Path -LiteralPath $rawPlaywrightPath) | Should -BeTrue
            (Get-FileHash -LiteralPath $rawPlaywrightPath -Algorithm SHA256).Hash.ToLowerInvariant() | Should -Be $result.results[0].rawReports.playwrightJson.sha256
            $result.reportPath | Should -Exist
            $acceptInvalid = {
                param($Command, $Arguments, $WorkingDirectory, $Environment)
                if ($Arguments -contains '--list') { return [pscustomobject]@{ ExitCode=0; Output=''; Error='' } }
                & $invoker $Command $Arguments $WorkingDirectory $Environment
            }.GetNewClosure()
            $rejected = Invoke-TemplateApplicationEvidence -Kind Playwright -RepositoryRoot $repo -ConfigurationPath 'project/playwright.config.ts' -FixturePath 'project' -ExpectedCommit $commit -ExpectedRunId 'playwright-negative-test' -EvidenceDirectory $evidence -ProcessInvoker $acceptInvalid
            $rejected.status | Should -Be 'failed'
            ($rejected.reasons -join ' ') | Should -Match 'did not reject the invalid configuration'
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

    It 'rejects unsafe run identities and evidence locations before invoking a consumer' {
        $root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
        $evidence = Join-Path $env:TEMP ('template-app-evidence-' + [guid]::NewGuid().ToString('N'))
        try {
            $invalid = Invoke-TemplateApplicationEvidence -Kind Pester -RepositoryRoot $root -ConfigurationPath 'pester.psd1' -FixturePath 'sample' -ExpectedCommit 'bad' -ExpectedRunId '../bad' -EvidenceDirectory $evidence
            $invalid.status | Should -Be 'failed'
            ($invalid.reasons -join ' ') | Should -Match 'path-safe run identifier'
            $inside = Invoke-TemplateApplicationEvidence -Kind Pester -RepositoryRoot $root -ConfigurationPath 'pester.psd1' -FixturePath 'sample' -ExpectedCommit ('a' * 40) -ExpectedRunId 'safe' -EvidenceDirectory (Join-Path $root 'forbidden-evidence')
            $inside.status | Should -Be 'failed'
            ($inside.reasons -join ' ') | Should -Match 'outside the repository'
        }
        finally { if (Test-Path -LiteralPath $evidence) { Remove-Item -LiteralPath $evidence -Recurse -Force } }
    }

    It 'blocks evidence when the final repository state cannot be verified' {
        InModuleScope TemplateApplicationEvidence -Parameters @{ root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path; evidence=(Join-Path $TestDrive 'state-failure') } {
            param($root,$evidence)
            $script:stateCalls = 0
            Mock Get-ApplicationEvidenceRepositoryState {
                $script:stateCalls++
                if ($script:stateCalls -gt 1) { throw 'Repository became unavailable.' }
                [pscustomobject]@{ Head=('a' * 40); IsClean=$true; PathsMatch=$true; PathFailures=@(); IsValid=$true }
            }
            $unavailable = { throw 'Consumer unavailable.' }
            $result = Invoke-TemplateApplicationEvidence -Kind Pester -RepositoryRoot $root -ConfigurationPath 'docs/verification/samples/frameworks/pester/Pester.config.psd1' -FixturePath 'docs/verification/samples/frameworks/pester' -ExpectedCommit ('a' * 40) -ExpectedRunId 'state-failure' -EvidenceDirectory $evidence -ProcessInvoker $unavailable
            $result.status | Should -Be 'blocked'
            ($result.reasons -join ' ') | Should -Match 'Unable to validate repository evidence state'
            $result.results.Count | Should -Be 0
        }
    }

    It 'rejects inconsistent Pester coverage totals' {
        $path = Join-Path ([IO.Path]::GetTempPath()) ('bad-coverage-' + [guid]::NewGuid().ToString('N') + '.xml')
        [IO.File]::WriteAllText($path, '<report><sourcefile name="a"><counter type="INSTRUCTION" missed="1" covered="1" /></sourcefile><counter type="INSTRUCTION" missed="1" covered="2"/><counter type="LINE" missed="0" covered="1"/><counter type="METHOD" missed="0" covered="1"/></report>')
        try {
            { InModuleScope TemplateApplicationEvidence -Parameters @{ CoveragePath = $path } { param($CoveragePath) Get-ApplicationCoverageMetricsFromJaCoCo -Path $CoveragePath } } | Should -Throw '*totals disagree*'
        }
        finally { Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue }
    }
}
