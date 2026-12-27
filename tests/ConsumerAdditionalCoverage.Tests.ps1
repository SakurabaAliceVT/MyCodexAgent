BeforeAll {
    $script:Root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
    Import-Module (Join-Path $script:Root 'scripts/TemplateConsumerEvidence.psm1') -Force
    $script:Head = (& git -C $script:Root rev-parse HEAD).Trim()
}

Describe 'Application consumer routing' {
    It 'reuses a repeated configuration probe and routes a template application contract' {
        InModuleScope TemplateConsumerEvidence -Parameters @{ root=$script:Root; head=$script:Head; evidence=(Join-Path $TestDrive 'duplicate-probe') } {
            param($root,$head,$evidence)
            $script:routePath = 'templates/frameworks/playwright/playwright.config.ts'
            Mock Import-Csv {
                @(
                    [pscustomobject]@{ path=$script:routePath; method_id='consumer-configuration' }
                    [pscustomobject]@{ path=$script:routePath; method_id='consumer-configuration' }
                    [pscustomobject]@{ path=$script:routePath; method_id='application-quality' }
                )
            }
            Mock Invoke-TemplateApplicationEvidence {
                [pscustomobject]@{
                    tool='Playwright'; toolVersion='1'; status='pass'; targetFiles=@($script:routePath); reasons=@()
                    rawReports=@{ playwrightJson=@{ path='raw.json' } }
                    configurationProbe=@{ name='playwright.config.ts'; positiveExitCode=0; negativeExitCode=1; diagnostic='SyntaxError' }
                    testsDiscovered=1; testsRun=1; testsPassed=1; testsFailed=0; otherMeasuredCoverage=@{}
                    coverageStatementsCovered=1; coverageStatementsTotal=1
                    coverageBranchesCovered=1; coverageBranchesTotal=1
                    coverageFunctionsCovered=1; coverageFunctionsTotal=1
                }
            }
            $provider = { param($repo) [pscustomobject]@{ IsClean=$true; Commit=(& git -C $repo rev-parse HEAD).Trim() } }
            $result = Invoke-TemplateConsumerEvidence -RepositoryRoot $root -EvidenceDirectory $evidence -ExpectedCommit $head -ExpectedRunId 'duplicate-probe' -ExpectedPaths @($script:routePath) -RepositoryStateProvider $provider
            $result.Report.status | Should -Be 'partial'
            $result.VerifiedCount | Should -Be 3
            Should -Invoke Invoke-TemplateApplicationEvidence -Times 1 -Exactly
            Should -Invoke Invoke-TemplateApplicationEvidence -Times 1 -Exactly -ParameterFilter { $ConfigurationPath -eq 'templates/frameworks/playwright/playwright.config.ts' -and $Kind -eq 'Playwright' }
        }
    }

    It 'routes sample and template paths to the appropriate consumer and reuses results' {
        InModuleScope TemplateConsumerEvidence -Parameters @{ root=$script:Root; head=$script:Head; evidence=(Join-Path $TestDrive 'evidence') } {
            param($root,$head,$evidence)
            Mock Invoke-TemplateApplicationEvidence {
                [pscustomobject]@{
                    tool='fixture'; toolVersion='1'; status='pass'; targetFiles=@('docs/verification/samples/frameworks/playwright/tests/e2e/template.spec.ts'); reasons=@()
                    rawReports=@{ playwrightJson=@{ path='raw.json'; sha256='fixture' } }
                    configurationProbe=@{ name='playwright.config.ts'; positiveExitCode=0; negativeExitCode=1; diagnostic='SyntaxError' }
                    testsDiscovered=1; testsRun=1; testsPassed=1; testsFailed=0; otherMeasuredCoverage=@{}
                    coverageStatementsCovered=1; coverageStatementsTotal=1
                    coverageBranchesCovered=1; coverageBranchesTotal=1
                    coverageFunctionsCovered=1; coverageFunctionsTotal=1
                }
            }
            $paths = @(
                'docs/verification/samples/frameworks/pester/src/Greeting.psm1'
                'docs/verification/samples/frameworks/pester/tests/Greeting.Tests.ps1'
                'docs/verification/samples/languages/powerShell/src/Get-NonEmptyLineCount.ps1'
                'docs/verification/samples/frameworks/playwright/playwright.config.ts'
                'docs/verification/samples/frameworks/playwright/tests/e2e/template.spec.ts'
                'templates/frameworks/playwright/playwright.config.ts'
            )
            $provider = { param($repo) [pscustomobject]@{ IsClean=$true; Commit=(& git -C $repo rev-parse HEAD).Trim() } }
            $result = Invoke-TemplateConsumerEvidence -RepositoryRoot $root -EvidenceDirectory $evidence -ExpectedCommit $head -ExpectedRunId 'routing' -ExpectedPaths $paths -RepositoryStateProvider $provider
            $result.Report.status | Should -Be 'complete' -Because ($result.Failures | ConvertTo-Json -Compress -Depth 5)
            $result.VerifiedCount | Should -Be $paths.Count
            Should -Invoke Invoke-TemplateApplicationEvidence -Times 4 -Exactly
            Should -Invoke Invoke-TemplateApplicationEvidence -Times 1 -Exactly -ParameterFilter { $Kind -eq 'Pester' -and $ConfigurationPath -eq 'docs/verification/samples/frameworks/pester/Pester.config.psd1' }
            Should -Invoke Invoke-TemplateApplicationEvidence -Times 1 -Exactly -ParameterFilter { $Kind -eq 'Pester' -and $FixturePath -eq 'docs/verification/samples/languages/powerShell' }
            Should -Invoke Invoke-TemplateApplicationEvidence -Times 1 -Exactly -ParameterFilter { $Kind -eq 'Playwright' -and $ConfigurationPath -eq 'docs/verification/samples/frameworks/playwright/playwright.config.ts' }
            Should -Invoke Invoke-TemplateApplicationEvidence -Times 1 -Exactly -ParameterFilter { $Kind -eq 'Playwright' -and $ConfigurationPath -eq 'templates/frameworks/playwright/playwright.config.ts' }
        }
    }

    It 'rejects application paths without a supported mapping' {
        $provider = { param($repo) [pscustomobject]@{ IsClean=$true; Commit=(& git -C $repo rev-parse HEAD).Trim() } }
        $path = 'docs/verification/samples/languages/c/tests/test.c'
        $result = Invoke-TemplateConsumerEvidence -RepositoryRoot $script:Root -EvidenceDirectory (Join-Path $TestDrive 'unsupported') -ExpectedCommit $script:Head -ExpectedRunId 'unsupported' -ExpectedPaths @($path) -RepositoryStateProvider $provider
        $result.Report.status | Should -Be 'partial'
        $result.Failures[0].Reason | Should -Match 'No application-quality consumer mapping'
    }

    It 'rejects invalid configuration consumer metrics' {
        InModuleScope TemplateConsumerEvidence -Parameters @{ root=$script:Root; head=$script:Head; evidence=(Join-Path $TestDrive 'bad-config') } {
            param($root,$head,$evidence)
            $script:probeMetrics = @{ syntaxParsePassed=0; consumerLoadPassed=1; consumerAssertionsPassed=1; consumerAssertionsFailed=0 }
            Mock Get-TemplateConfigurationEvidence {
                [pscustomobject]@{ tool='probe'; toolVersion='1'; metrics=$script:probeMetrics; observations=@{} }
            }
            $provider = { param($repo) [pscustomobject]@{ IsClean=$true; Commit=(& git -C $repo rev-parse HEAD).Trim() } }
            $path = 'templates/languages/javaScript/package.json'
            foreach ($metric in @('syntaxParsePassed','consumerLoadPassed','consumerAssertionsPassed','consumerAssertionsFailed')) {
                $script:probeMetrics = @{ syntaxParsePassed=1; consumerLoadPassed=1; consumerAssertionsPassed=1; consumerAssertionsFailed=0 }
                $script:probeMetrics[$metric] = if ($metric -eq 'consumerAssertionsFailed') { 1 } else { 0 }
                $result = Invoke-TemplateConsumerEvidence -RepositoryRoot $root -EvidenceDirectory $evidence -ExpectedCommit $head -ExpectedRunId 'bad-config' -ExpectedPaths @($path) -RepositoryStateProvider $provider
                $result.Report.status | Should -Be 'partial'
                $result.Failures[0].Reason | Should -Match 'Configuration did not pass'
            }
        }
    }

    It 'rejects an unavailable application consumer' {
        InModuleScope TemplateConsumerEvidence -Parameters @{ root=$script:Root; head=$script:Head; evidence=(Join-Path $TestDrive 'missing-app') } {
            param($root,$head,$evidence)
            Mock Get-Command { $null } -ParameterFilter { $Name -eq 'Invoke-TemplateApplicationEvidence' }
            $provider = { param($repo) [pscustomobject]@{ IsClean=$true; Commit=(& git -C $repo rev-parse HEAD).Trim() } }
            $result = Invoke-TemplateConsumerEvidence -RepositoryRoot $root -EvidenceDirectory $evidence -ExpectedCommit $head -ExpectedRunId 'missing-app' -ExpectedPaths @('docs/verification/samples/frameworks/pester/src/Greeting.psm1') -RepositoryStateProvider $provider
            $result.Failures[0].Reason | Should -Match 'not implemented'
        }
    }

    It 'rejects missing or invalid Playwright configuration probes and test results' {
        InModuleScope TemplateConsumerEvidence -Parameters @{ root=$script:Root; head=$script:Head; evidence=(Join-Path $TestDrive 'bad-playwright') } {
            param($root,$head,$evidence)
            $script:playwrightProbe = @{
                tool='Playwright'; toolVersion='1'; status='pass'; reasons=@(); reportPath='fixture.json'
                targetFiles=@('docs/verification/samples/frameworks/playwright/tests/e2e/template.spec.ts')
                rawReports=@{ playwrightJson=@{ path='raw.json' } }
                testsDiscovered=1; testsRun=1; testsPassed=1; testsFailed=0
                coverageStatementsCovered=$null; coverageStatementsTotal=$null
                coverageBranchesCovered=$null; coverageBranchesTotal=$null
                coverageFunctionsCovered=$null; coverageFunctionsTotal=$null
                configurationProbe=@{ name='playwright.config.ts'; positiveExitCode=0; negativeExitCode=1; diagnostic='SyntaxError' }
            }
            Mock Invoke-TemplateApplicationEvidence { [pscustomobject]$script:playwrightProbe }
            $provider = { param($repo) [pscustomobject]@{ IsClean=$true; Commit=(& git -C $repo rev-parse HEAD).Trim() } }
            $config = 'docs/verification/samples/frameworks/playwright/playwright.config.ts'
            $spec = 'docs/verification/samples/frameworks/playwright/tests/e2e/template.spec.ts'
            foreach ($mutation in @('missing','name','positive','negative','nullExit','boolExit','stringExit','floatExit','missingExit','diagnostic','status','run','passed','failed','raw','target')) {
                $script:playwrightProbe.status='pass'
                $script:playwrightProbe.testsRun=1
                $script:playwrightProbe.testsPassed=1
                $script:playwrightProbe.testsFailed=0
                $script:playwrightProbe.rawReports=@{ playwrightJson=@{ path='raw.json' } }
                $script:playwrightProbe.targetFiles=@($spec)
                $script:playwrightProbe.configurationProbe=@{ name='playwright.config.ts'; positiveExitCode=0; negativeExitCode=1; diagnostic='SyntaxError' }
                switch ($mutation) {
                    'missing' { $script:playwrightProbe.configurationProbe=$null }
                    'name' { $script:playwrightProbe.configurationProbe.name='other.ts' }
                    'positive' { $script:playwrightProbe.configurationProbe.positiveExitCode=1 }
                    'negative' { $script:playwrightProbe.configurationProbe.negativeExitCode=0 }
                    'nullExit' { $script:playwrightProbe.configurationProbe.negativeExitCode=$null }
                    'boolExit' { $script:playwrightProbe.configurationProbe.negativeExitCode=$true }
                    'stringExit' { $script:playwrightProbe.configurationProbe.negativeExitCode='1' }
                    'floatExit' { $script:playwrightProbe.configurationProbe.negativeExitCode=1.5 }
                    'missingExit' { $script:playwrightProbe.configurationProbe.Remove('negativeExitCode') }
                    'diagnostic' { $script:playwrightProbe.configurationProbe.diagnostic='unrelated failure' }
                    'status' { $script:playwrightProbe.status='failed' }
                    'run' { $script:playwrightProbe.testsRun=0 }
                    'passed' { $script:playwrightProbe.testsPassed=0 }
                    'failed' { $script:playwrightProbe.testsFailed=1 }
                    'raw' { $script:playwrightProbe.rawReports=@{ playwrightJson=$null } }
                    'target' { $script:playwrightProbe.targetFiles=@() }
                }
                $path = if ($mutation -eq 'target') { $spec } else { $config }
                $result = Invoke-TemplateConsumerEvidence -RepositoryRoot $root -EvidenceDirectory $evidence -ExpectedCommit $head -ExpectedRunId 'bad-playwright' -ExpectedPaths @($path) -RepositoryStateProvider $provider
                $result.Report.status | Should -Be 'partial' -Because $mutation
                $result.Failures[0].Reason | Should -Match 'Playwright (configuration|test execution)'
            }
        }
    }

    It 'rejects failed Pester execution and incomplete measured coverage' {
        InModuleScope TemplateConsumerEvidence -Parameters @{ root=$script:Root; head=$script:Head; evidence=(Join-Path $TestDrive 'bad-pester') } {
            param($root,$head,$evidence)
            $script:pesterProbe = @{
                tool='Pester'; toolVersion='6.3.0'; status='pass'; targetFiles=@(); reasons=@(); rawReports=@{}; reportPath='fixture'
                testsDiscovered=2; testsRun=2; testsPassed=2; testsFailed=0
                coverageStatementsCovered=$null; coverageStatementsTotal=$null
                coverageBranchesCovered=$null; coverageBranchesTotal=$null
                coverageFunctionsCovered=$null; coverageFunctionsTotal=$null
                otherMeasuredCoverage=@{ instructionsCovered=2; instructionsTotal=2; linesCovered=2; linesTotal=2; methodsCovered=1; methodsTotal=1 }
            }
            Mock Invoke-TemplateApplicationEvidence { [pscustomobject]$script:pesterProbe }
            $provider = { param($repo) [pscustomobject]@{ IsClean=$true; Commit=(& git -C $repo rev-parse HEAD).Trim() } }
            $path = 'docs/verification/samples/frameworks/pester/src/Greeting.psm1'
            foreach ($metric in @('status','testsDiscovered','testsRun','testsPassed','testsFailed','instructionsTotal','linesCovered','methodsCovered')) {
                $script:pesterProbe.status='pass'
                $script:pesterProbe.testsDiscovered=2
                $script:pesterProbe.testsRun=2
                $script:pesterProbe.testsPassed=2
                $script:pesterProbe.testsFailed=0
                $script:pesterProbe.otherMeasuredCoverage=@{ instructionsCovered=2; instructionsTotal=2; linesCovered=2; linesTotal=2; methodsCovered=1; methodsTotal=1 }
                if ($metric -eq 'status') { $script:pesterProbe.status='failed' }
                elseif ($metric -in @('instructionsTotal','linesCovered','methodsCovered')) { $script:pesterProbe.otherMeasuredCoverage[$metric]=0 }
                else { $script:pesterProbe[$metric]=if ($metric -eq 'testsFailed') { 1 } else { 0 } }
                $result = Invoke-TemplateConsumerEvidence -RepositoryRoot $root -EvidenceDirectory $evidence -ExpectedCommit $head -ExpectedRunId 'bad-pester' -ExpectedPaths @($path) -RepositoryStateProvider $provider
                $result.Report.status | Should -Be 'partial'
                $result.Failures[0].Reason | Should -Match 'Pester (consumer failed|coverage is incomplete)'
            }
        }
    }
}
