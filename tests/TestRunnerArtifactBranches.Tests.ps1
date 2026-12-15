BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '../scripts/TestRunner.psm1') -Force
}

Describe 'Test runner artifact and resolver boundaries' {
    It 'rejects unresolved Pester commands and stages' {
        $root = Split-Path -Parent $PSScriptRoot
        $stageArgs = @{
            ScriptsDirectory=(Join-Path $root 'scripts')
            RepositoryRoot=$root
            EvidenceDirectory=$TestDrive
            PowerShellPaths=@('scripts/TestRunner.psm1')
            PowerShellTargets=@((Join-Path $root 'scripts/TestRunner.psm1'))
        }
        { Invoke-PesterQualityStage @stageArgs -PesterCommandResolver { $null } } | Should -Throw '*Pester command could not be resolved*'
        { Invoke-RepositoryTestRunner -ScriptsDirectory (Join-Path $root 'scripts') -Preflight {
            [pscustomobject]@{ IsValid=$true; CodeInventory=@{}; TemplateInventory=@{}; PowerShellPaths=@('x'); PowerShellTargets=@('x'); PythonPaths=@('y'); TemplateEvidence=@{} }
        } -PesterStageResolver { $null } } | Should -Throw '*Pester quality stage could not be resolved*'
    }

    It 'fails closed for missing <kind> artifacts in the default evidence stage' -ForEach @(
        @{ kind='ignore'; variable='MYCODEXAGENT_IGNORE_ARTIFACT_DIR'; expected='missing-ignore-artifact' }
        @{ kind='compiled'; variable='MYCODEXAGENT_COMPILED_ARTIFACT_DIR'; expected='missing-compiled-artifact' }
        @{ kind='interpreted'; variable='MYCODEXAGENT_INTERPRETED_ARTIFACT_DIR'; expected='missing-interpreted-artifact' }
        @{ kind='web'; variable='MYCODEXAGENT_WEB_ARTIFACT_PATH'; expected='Invalid web verification artifact' }
    ) {
        $repo = Join-Path $TestDrive ('repo-' + $kind)
        $scripts = Join-Path $repo 'scripts'
        $verification = Join-Path $repo 'docs/verification'
        $null = New-Item -ItemType Directory -Path $scripts,$verification -Force
        [IO.File]::WriteAllText((Join-Path $scripts 'fixture.ps1'), 'Write-Output 1')
        [IO.File]::WriteAllText((Join-Path $scripts 'fixture.py'), 'print(1)')
        [IO.File]::WriteAllText((Join-Path $repo 'fixture.txt'), 'fixture')
        [IO.File]::WriteAllText((Join-Path $verification 'codeInventory.csv'), "path,kind,language`nscripts/fixture.ps1,product-code,PowerShell`nscripts/fixture.py,product-code,Python`n")
        [IO.File]::WriteAllText((Join-Path $verification 'templateInventory.csv'), "path`nfixture.txt`n")
        [IO.File]::WriteAllText((Join-Path $verification 'templateVerificationContracts.csv'), "path,method_id`nfixture.txt,unsupported`n")
        & git -C $repo init --quiet
        & git -C $repo add --all
        & git -C $repo -c user.name=Fixture -c user.email=fixture@example.invalid -c commit.gpgsign=false commit --quiet -m fixture
        if ($LASTEXITCODE -ne 0) { throw 'Fixture commit failed.' }
        $names = @('MYCODEXAGENT_IGNORE_ARTIFACT_DIR','MYCODEXAGENT_COMPILED_ARTIFACT_DIR','MYCODEXAGENT_INTERPRETED_ARTIFACT_DIR','MYCODEXAGENT_WEB_ARTIFACT_PATH','MYCODEXAGENT_EVIDENCE_DIR','GITHUB_RUN_ID','GITHUB_RUN_ATTEMPT')
        $previous = @{}
        foreach ($name in $names) {
            $previous[$name] = [Environment]::GetEnvironmentVariable($name)
            [Environment]::SetEnvironmentVariable($name, $null)
        }
        $writer = [IO.StringWriter]::new()
        $oldError = [Console]::Error
        try {
            [Environment]::SetEnvironmentVariable($variable, (Join-Path $TestDrive ("missing-$kind-artifact")))
            $env:MYCODEXAGENT_EVIDENCE_DIR = Join-Path $TestDrive 'evidence'
            $env:GITHUB_RUN_ID = '123'
            $env:GITHUB_RUN_ATTEMPT = '1'
            [Console]::SetError($writer)
            InModuleScope TestRunner -Parameters @{ scripts=$scripts } {
                param($scripts)
                Mock Get-CodeInventoryValidation { [pscustomobject]@{ IsValid=$true; Errors=@() } }
                Mock Get-TemplateInventoryValidation { [pscustomobject]@{ IsValid=$true; Errors=@() } }
                $pester = { [pscustomobject]@{
                    Result=[pscustomobject]@{ FailedCount=0 }; TestValidation=[pscustomobject]@{ IsValid=$true; Errors=@() }
                    CoverageValidation=[pscustomobject]@{ IsValid=$true; Errors=@(); Metrics=@() }
                    TestResultPath='test.xml'; CoveragePath='coverage.xml'
                } }
                $python = { [pscustomobject]@{
                    TestValidation=[pscustomobject]@{ IsValid=$true; Errors=@() }
                    CoverageValidation=[pscustomobject]@{ IsValid=$true; Errors=@(); Metrics=@() }; TestsPassed=$true
                } }
                $code = Invoke-RepositoryTestRunner -ScriptsDirectory $scripts -PesterStageResolver { 'fixture' } -PesterStage $pester -PythonStage $python
                $code | Should -Be 1
            }
        }
        finally {
            [Console]::SetError($oldError)
            foreach ($name in $names) { [Environment]::SetEnvironmentVariable($name, $previous[$name]) }
        }
        $writer.ToString() | Should -Match $expected
        $writer.Dispose()
    }
}
