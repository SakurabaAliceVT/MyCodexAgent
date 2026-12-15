BeforeAll {
    $root = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $root 'scripts/TemplateConsumerEvidence.psm1') -Force -Global
}

Describe 'Template consumer process boundaries' {
    It 'rejects Docker when its version cannot be determined' {
        InModuleScope TemplateConsumerEvidence -Parameters @{ scratch=$TestDrive; root=$root } {
            param($scratch,$root)
            $call = @{ RepositoryRoot=$root; ScratchRoot=$scratch }
            Mock Invoke-TemplateConsumerProcess { [pscustomobject]@{ ExitCode=1; Output=''; Error='unavailable' } }
            { Get-DockerIgnoreMeasurement @call -RelativePath 'docs/verification/samples/frameworks/docker/.dockerignore' } | Should -Throw '*version is unavailable*'
        }
    }

    It 'cleans up the owned Docker image after a failed build' {
        InModuleScope TemplateConsumerEvidence -Parameters @{ scratch=$TestDrive; root=$root } {
            param($scratch,$root)
            $call = @{ RepositoryRoot=$root; ScratchRoot=$scratch }
            Mock Invoke-TemplateConsumerProcess {
                if ($Arguments[0] -eq 'version') { return [pscustomobject]@{ ExitCode=0; Output='27.0'; Error='' } }
                return [pscustomobject]@{ ExitCode=1; Output=''; Error='build failed' }
            }
            { Get-DockerIgnoreMeasurement @call -RelativePath 'docs/verification/samples/frameworks/docker/.dockerignore' } | Should -Throw '*could not consume*'
            Should -Invoke Invoke-TemplateConsumerProcess -Times 1 -Exactly -ParameterFilter { $Arguments[0] -eq 'image' -and $Arguments[1] -eq 'rm' }
        }
    }

    It 'rejects a missing Compose consumer' {
        InModuleScope TemplateConsumerEvidence -Parameters @{ scratch=$TestDrive; root=$root } {
            param($scratch,$root)
            $call = @{ RepositoryRoot=$root; ScratchRoot=$scratch }
            Mock Get-Command { $null } -ParameterFilter { $Name -eq 'docker' }
            { Get-ComposeDotEnvMeasurement @call -RelativePath 'docs/verification/samples/frameworks/docker/.env' } | Should -Throw '*unavailable*'
        }
    }

    It 'rejects a Go fixture without the required setting' {
        $path = Join-Path $TestDrive 'go.env'
        [IO.File]::WriteAllText($path, 'OTHER=value')
        InModuleScope TemplateConsumerEvidence -Parameters @{ path=$path } {
            param($path)
            $call = @{ Path=$path }
            Mock Get-Command { [pscustomobject]@{ Source='go' } } -ParameterFilter { $Name -eq 'go' }
            { Get-GoEnvironmentFixtureMeasurement @call } | Should -Throw '*no GOTOOLCHAIN*'
        }
    }

    It 'rejects a Go consumer that does not load the supplied environment' {
        $path = Join-Path $TestDrive 'go.env'
        [IO.File]::WriteAllText($path, 'GOTOOLCHAIN=local')
        InModuleScope TemplateConsumerEvidence -Parameters @{ path=$path } {
            param($path)
            $call = @{ Path=$path }
            Mock Get-Command { [pscustomobject]@{ Source='go' } } -ParameterFilter { $Name -eq 'go' }
            Mock Invoke-TemplateConsumerProcess { [pscustomobject]@{ ExitCode=0; Output='wrong'; Error='' } }
            { Get-GoEnvironmentFixtureMeasurement @call } | Should -Throw '*Go rejected*'
        }
    }
}

Describe 'Application consumer evidence routing' {
    BeforeEach {
        $repo = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path (Join-Path $repo 'docs/verification') -Force
        $null = New-Item -ItemType Directory -Path (Join-Path $repo 'templates/frameworks/pester') -Force
        $paths = @('templates/frameworks/pester/Pester.config.psd1','templates/frameworks/pester/Example.Tests.ps1')
        foreach ($path in $paths) { [IO.File]::WriteAllText((Join-Path $repo $path), 'fixture') }
        $paths | ForEach-Object { [pscustomobject]@{ path=$_; method_id='application-quality' } } |
            Export-Csv -LiteralPath (Join-Path $repo 'docs/verification/templateVerificationContracts.csv')
        & git -C $repo init --quiet
        & git -C $repo add --all
        & git -C $repo -c user.name=Fixture -c user.email=fixture@example.invalid commit --quiet -m fixture
        $script:fixtureCommit = (& git -C $repo rev-parse HEAD).Trim()
        $script:fixtureEvidence = Join-Path $TestDrive ('evidence-' + [guid]::NewGuid().ToString('N'))
    }

    It 'reuses a measured Pester application for related targets' {
        InModuleScope TemplateConsumerEvidence -Parameters @{ repo=$repo; commit=$script:fixtureCommit; evidence=$script:fixtureEvidence; paths=$paths } {
            param($repo,$commit,$evidence,$paths)
            Mock Invoke-TemplateApplicationEvidence {
                [pscustomobject]@{
                    status='pass'; tool='Pester'; toolVersion='6.3.0'; targetFiles=@(); reasons=@(); rawReports=@()
                    testsDiscovered=2; testsRun=2; testsPassed=2; testsFailed=0
                    coverageStatementsCovered=0; coverageStatementsTotal=0; coverageBranchesCovered=0; coverageBranchesTotal=0
                    coverageFunctionsCovered=0; coverageFunctionsTotal=0
                    otherMeasuredCoverage=@{ instructionsCovered=4; instructionsTotal=4; linesCovered=2; linesTotal=2; methodsCovered=1; methodsTotal=1 }
                }
            }
            $result = Invoke-TemplateConsumerEvidence -RepositoryRoot $repo -EvidenceDirectory $evidence -ExpectedCommit $commit -ExpectedRunId 'unit-run' -ExpectedPaths $paths
            $result.Report.status | Should -Be 'complete'
            $result.VerifiedCount | Should -Be 2
            $result.Results[1].metrics.testsPassed | Should -Be 2
            Should -Invoke Invoke-TemplateApplicationEvidence -Times 1 -Exactly
        }
    }

    It 'records failed application metrics without emitting passing evidence' {
        InModuleScope TemplateConsumerEvidence -Parameters @{ repo=$repo; commit=$script:fixtureCommit; evidence=$script:fixtureEvidence; paths=$paths } {
            param($repo,$commit,$evidence,$paths)
            Mock Invoke-TemplateApplicationEvidence {
                [pscustomobject]@{
                    status='failed'; tool='Pester'; toolVersion='6.3.0'; targetFiles=@(); reasons=@('test failure'); rawReports=@(); reportPath='unit-report.json'
                    testsDiscovered=2; testsRun=2; testsPassed=1; testsFailed=1
                    coverageStatementsCovered=0; coverageStatementsTotal=0; coverageBranchesCovered=0; coverageBranchesTotal=0
                    coverageFunctionsCovered=0; coverageFunctionsTotal=0; otherMeasuredCoverage=@{}
                }
            }
            $result = Invoke-TemplateConsumerEvidence -RepositoryRoot $repo -EvidenceDirectory $evidence -ExpectedCommit $commit -ExpectedRunId 'unit-run' -ExpectedPaths $paths
            $result.Report.status | Should -Be 'partial'
            $result.VerifiedCount | Should -Be 0
            $result.Failures.Count | Should -Be 2
            $result.Failures[0].applicationStatus | Should -Be 'failed'
        }
    }
}
