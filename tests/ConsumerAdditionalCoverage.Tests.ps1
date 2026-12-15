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
}
