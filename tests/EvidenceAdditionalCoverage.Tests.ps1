BeforeAll {
    $root = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $root 'scripts/TemplateApplicationEvidence.psm1') -Force
    Import-Module (Join-Path $root 'scripts/TemplateConfigurationEvidence.psm1') -Force
}

Describe 'Additional evidence failure boundaries' {
    It 'records an error when final repository verification fails' {
        $repo = Join-Path $TestDrive 'application-repo'
        $null = New-Item -ItemType Directory -Path (Join-Path $repo 'fixture') -Force
        [IO.File]::WriteAllText((Join-Path $repo 'config.psd1'), '@{}')
        $evidence = Join-Path $TestDrive 'application-evidence'
        InModuleScope TemplateApplicationEvidence -Parameters @{ repo=$repo; evidence=$evidence } {
            param($repo,$evidence)
            Mock Get-ApplicationEvidenceRepositoryState {
                [pscustomobject]@{ Head=('a' * 40); IsClean=$true; PathsMatch=$true; IsValid=$true; PathFailures=@() }
            }
            Mock Get-ApplicationEvidenceRepositoryState { throw 'Git verification unavailable' } -ParameterFilter { $TargetPaths.Count -gt 0 }
            Mock Get-Module { @() } -ParameterFilter { $Name -eq 'Pester' }
            $result = Invoke-TemplateApplicationEvidence -Kind Pester -RepositoryRoot $repo -ConfigurationPath 'config.psd1' -FixturePath 'fixture' -ExpectedCommit ('a' * 40) -ExpectedRunId 'final-check' -EvidenceDirectory $evidence
            $result.status | Should -Be 'blocked'
            ($result.reasons -join ' ') | Should -Match 'Unable to validate repository evidence state: Git verification unavailable'
            $result.reportPath | Should -Exist
        }
    }

    It 'rejects a Pester configuration whose fixture lacks source files' {
        $repo = Join-Path $TestDrive 'configuration-repo'
        $null = New-Item -ItemType Directory -Path $repo -Force
        [IO.File]::WriteAllText((Join-Path $repo 'Pester.config.psd1'), '@{}')
        { Get-TemplateConfigurationEvidence -RepositoryRoot $repo -RelativePath 'Pester.config.psd1' -ScratchRoot (Join-Path $TestDrive 'scratch') } | Should -Throw '*Pester fixture is missing: src*'
    }

    It 'rejects failed Pester results even if the consumer exits successfully' {
        $repo = Join-Path $TestDrive 'failed-configuration'
        $null = New-Item -ItemType Directory -Path (Join-Path $repo 'docs/verification/samples/frameworks/pester/src'),(Join-Path $repo 'docs/verification/samples/frameworks/pester/tests') -Force
        [IO.File]::WriteAllText((Join-Path $repo 'Pester.config.psd1'), '@{}')
        InModuleScope TemplateConfigurationEvidence -Parameters @{ repo=$repo; scratch=(Join-Path $TestDrive 'failed-scratch') } {
            param($repo,$scratch)
            Mock Invoke-ConfigurationConsumerProcess {
                $reportDirectory = Join-Path $WorkingDirectory 'TestResults'
                $null = New-Item -ItemType Directory -Path $reportDirectory -Force
                [IO.File]::WriteAllText((Join-Path $reportDirectory 'pester.xml'), '<test-results failures="1" errors="0"><test-case success="False" executed="True"/></test-results>')
                [pscustomobject]@{ ExitCode=0; Output=''; Error='' }
            }
            $arguments = @{ RepositoryRoot=$repo; RelativePath='Pester.config.psd1'; ScratchRoot=$scratch }
            { Get-TemplateConfigurationEvidence @arguments } | Should -Throw '*incomplete or failed tests*'
        }
    }
}
