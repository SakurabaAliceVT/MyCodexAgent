BeforeAll {
    $script:Root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
    Import-Module (Join-Path $script:Root 'scripts/TemplateConsumerEvidence.psm1') -Force
    $script:Head = (& git -C $script:Root rev-parse HEAD).Trim()
}

Describe 'Application consumer routing' {
    It 'routes sample and template paths to the appropriate consumer and reuses results' {
        InModuleScope TemplateConsumerEvidence -Parameters @{ root=$script:Root; head=$script:Head; evidence=(Join-Path $TestDrive 'evidence') } {
            param($root,$head,$evidence)
            Mock Invoke-TemplateApplicationEvidence {
                [pscustomobject]@{
                    tool='fixture'; toolVersion='1'; status='pass'; targetFiles=@(); reasons=@(); rawReports=@{}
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
        $path = 'docs/verification/samples/frameworks/docker/Dockerfile'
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
