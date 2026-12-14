BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\scripts\TestRunner.psm1') -Force
    function script:Test-EntryProcessExitCode {
        param([Parameter(Mandatory)][ValidateRange(0,255)][int]$Code)

        $fixtureRoot = Join-Path $TestDrive ("entry-process-{0}" -f $Code)
        $scriptsDirectory = Join-Path $fixtureRoot 'scripts'
        $null = New-Item -ItemType Directory -Path $scriptsDirectory -Force
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot '..\scripts\Invoke-Tests.ps1') -Destination (Join-Path $scriptsDirectory 'Invoke-Tests.ps1')
        $logPath = Join-Path $fixtureRoot 'runner-invocations.txt'
        $moduleContent = @'
function Invoke-RepositoryTestRunner {
    param([string]$ScriptsDirectory)
    [IO.File]::WriteAllText($env:MYCODEXAGENT_ENTRY_TEST_LOG, $ScriptsDirectory, [Text.UTF8Encoding]::new($false))
    return [int]$env:MYCODEXAGENT_ENTRY_TEST_CODE
}
Export-ModuleMember -Function Invoke-RepositoryTestRunner
'@
        [IO.File]::WriteAllText((Join-Path $scriptsDirectory 'TestRunner.psm1'), $moduleContent, [Text.UTF8Encoding]::new($false))
        $previousLog = $env:MYCODEXAGENT_ENTRY_TEST_LOG
        $previousCode = $env:MYCODEXAGENT_ENTRY_TEST_CODE
        try {
            $env:MYCODEXAGENT_ENTRY_TEST_LOG = $logPath
            $env:MYCODEXAGENT_ENTRY_TEST_CODE = [string]$Code
            $pwsh = (Get-Command pwsh -ErrorAction Stop).Source
            $process = Invoke-RunnerProcess -Command $pwsh -Arguments @('-NoLogo','-NoProfile','-NonInteractive','-File',(Join-Path $scriptsDirectory 'Invoke-Tests.ps1'))

            (Test-Path -LiteralPath $logPath -PathType Leaf) | Should -BeTrue
            (Get-Content -LiteralPath $logPath -Raw) | Should -Be $scriptsDirectory
            $process.ExitCode | Should -Be $Code
            return $process.ExitCode
        }
        finally {
            if ($null -eq $previousLog) { Remove-Item Env:MYCODEXAGENT_ENTRY_TEST_LOG -ErrorAction SilentlyContinue } else { $env:MYCODEXAGENT_ENTRY_TEST_LOG = $previousLog }
            if ($null -eq $previousCode) { Remove-Item Env:MYCODEXAGENT_ENTRY_TEST_CODE -ErrorAction SilentlyContinue } else { $env:MYCODEXAGENT_ENTRY_TEST_CODE = $previousCode }
        }
    }
}

Describe 'Test runner command and process boundaries' {
    It 'resolves and invokes the configured Pester command with report collection enabled' {
        $fixtureRoot = Join-Path $TestDrive 'pester-command-boundary'
        $scriptsDirectory = Join-Path $fixtureRoot 'scripts'
        $testsDirectory = Join-Path $fixtureRoot 'tests'
        $null = New-Item -ItemType Directory -Path $scriptsDirectory,$testsDirectory -Force
        $modulePath = Join-Path $scriptsDirectory 'fixture.psm1'
        [IO.File]::WriteAllText($modulePath, "function Get-Value { 'fixture' }`n", [Text.UTF8Encoding]::new($false))
        $requiredTestsPath = Join-Path $fixtureRoot 'docs/verification/requiredPesterTests.txt'
        $null = New-Item -ItemType Directory -Path (Split-Path -Parent $requiredTestsPath) -Force
        [IO.File]::WriteAllText($requiredTestsPath, 'fixture test', [Text.UTF8Encoding]::new($false))
        $evidenceDirectory = New-QualityEvidenceDirectory -BaseDirectory $TestDrive -Confirm:$false
        $resolved = [Collections.Generic.List[bool]]::new()
        $executed = [Collections.Generic.List[bool]]::new()
        $pesterCommand = {
            param($Configuration)
            [IO.Path]::GetFullPath($Configuration.Run.Path.Value) | Should -Be ([IO.Path]::GetFullPath($testsDirectory))
            $Configuration.Run.PassThru.Value | Should -BeTrue
            $Configuration.CodeCoverage.Enabled.Value | Should -BeTrue
            $Configuration.TestResult.Enabled.Value | Should -BeTrue
            [IO.File]::WriteAllText($Configuration.CodeCoverage.OutputPath.Value, '<coverage />', [Text.UTF8Encoding]::new($false))
            [IO.File]::WriteAllText($Configuration.TestResult.OutputPath.Value, '<test-results />', [Text.UTF8Encoding]::new($false))
            $executed.Add($true)
            [pscustomobject]@{ PassedCount = 1; FailedCount = 0 }
        }
        $resolver = { $resolved.Add($true); return $pesterCommand }
        $testValidator = { param($path, $required, $repository) [pscustomobject]@{ IsValid = (Test-Path -LiteralPath $path -PathType Leaf) -and (Test-Path -LiteralPath $required -PathType Leaf) -and $repository -eq $fixtureRoot; Errors = @() } }
        $coverageValidator = { param($path, $files, $repository) [pscustomobject]@{ IsValid = (Test-Path -LiteralPath $path -PathType Leaf) -and $files.Count -eq 1 -and $repository -eq $fixtureRoot; Errors = @(); Metrics = @() } }

        $stage = Invoke-PesterQualityStage -ScriptsDirectory $scriptsDirectory -RepositoryRoot $fixtureRoot -EvidenceDirectory $evidenceDirectory -PowerShellPaths @('scripts/fixture.psm1') -PowerShellTargets @($modulePath) -PesterCommandResolver $resolver -TestReportValidator $testValidator -CoverageReportValidator $coverageValidator

        $resolved.Count | Should -Be 1
        $executed.Count | Should -Be 1
        $stage.Result.PassedCount | Should -Be 1
        $stage.Result.FailedCount | Should -Be 0
        $stage.TestValidation.IsValid | Should -BeTrue
        $stage.CoverageValidation.IsValid | Should -BeTrue
    }

    It 'fails closed when the Pester command resolver returns no command' {
        $evidenceDirectory = New-QualityEvidenceDirectory -BaseDirectory $TestDrive -Confirm:$false

        {
            Invoke-PesterQualityStage -ScriptsDirectory $PSScriptRoot -RepositoryRoot $PSScriptRoot -EvidenceDirectory $evidenceDirectory -PowerShellPaths @('scripts/TestRunner.psm1') -PowerShellTargets @((Join-Path $PSScriptRoot '..\scripts\TestRunner.psm1')) -PesterCommandResolver { $null }
        } | Should -Throw '*installed Pester command could not be resolved*'
    }

    It 'uses the installed-command lookup when no Pester command resolver is supplied' {
        $fixtureRoot = Join-Path $TestDrive 'default-command-lookup'
        $scriptsDirectory = Join-Path $fixtureRoot 'scripts'
        $null = New-Item -ItemType Directory -Path $scriptsDirectory -Force
        $evidenceDirectory = New-QualityEvidenceDirectory -BaseDirectory $TestDrive -Confirm:$false
        $pesterCommand = {
            param($Configuration)
            [IO.File]::WriteAllText($Configuration.CodeCoverage.OutputPath.Value, '<coverage />', [Text.UTF8Encoding]::new($false))
            [IO.File]::WriteAllText($Configuration.TestResult.OutputPath.Value, '<test-results />', [Text.UTF8Encoding]::new($false))
            [pscustomobject]@{ PassedCount = 2; FailedCount = 0 }
        }
        Mock Get-Command -ModuleName TestRunner -ParameterFilter { $Name -eq 'Invoke-Pester' } -MockWith { return $pesterCommand }
        $testValidator = { param($path, $requiredPath, $repository) [pscustomobject]@{ IsValid = (Test-Path -LiteralPath $path -PathType Leaf) -and -not [string]::IsNullOrWhiteSpace($requiredPath) -and $repository -eq $fixtureRoot; Errors = @() } }
        $coverageValidator = { param($path, $files, $repository) [pscustomobject]@{ IsValid = (Test-Path -LiteralPath $path -PathType Leaf) -and $files.Count -eq 1 -and $repository -eq $fixtureRoot; Errors = @(); Metrics = @() } }

        $stage = Invoke-PesterQualityStage -ScriptsDirectory $scriptsDirectory -RepositoryRoot $fixtureRoot -EvidenceDirectory $evidenceDirectory -PowerShellPaths @('scripts/fixture.psm1') -PowerShellTargets @((Join-Path $scriptsDirectory 'fixture.psm1')) -TestReportValidator $testValidator -CoverageReportValidator $coverageValidator

        $stage.Result.PassedCount | Should -Be 2
        $stage.TestValidation.IsValid | Should -BeTrue
        $stage.CoverageValidation.IsValid | Should -BeTrue
        Should -Invoke Get-Command -ModuleName TestRunner -Times 1 -Exactly -ParameterFilter { $Name -eq 'Invoke-Pester' }
    }

    It 'uses the resolved Pester stage when every injected quality stage passes' {
        $preflight = {
            param($repositoryRoot, $commit, $runId, $evidenceDirectory, $reportPath)
            if ($repositoryRoot -notmatch 'MyCodexAgent' -or $commit -notmatch '^[0-9a-f]{40}$' -or [string]::IsNullOrWhiteSpace($runId) -or -not (Test-Path -LiteralPath $evidenceDirectory -PathType Container) -or -not $reportPath.StartsWith($evidenceDirectory, [StringComparison]::OrdinalIgnoreCase)) { throw 'Runner preflight did not receive its repository and isolated evidence identity.' }
            [pscustomobject]@{
                IsValid = $true
                Errors = @()
                CodeInventory = [pscustomobject]@{ IsValid = $true; Errors = @() }
                TemplateInventory = [pscustomobject]@{ IsValid = $true; Errors = @() }
                TemplateRows = @()
                PowerShellPaths = @('scripts/TestRunner.psm1')
                PowerShellTargets = @((Join-Path $repositoryRoot 'scripts/TestRunner.psm1'))
                PythonPaths = @('scripts/ParseFormats.py')
                TemplateEvidence = [pscustomobject]@{ IsValid = $true; Errors = @() }
            }
        }
        $pesterResult = [pscustomobject]@{ Result = [pscustomobject]@{ FailedCount = 0 }; TestValidation = [pscustomobject]@{ IsValid = $true; Errors = @() }; CoverageValidation = [pscustomobject]@{ IsValid = $true; Errors = @(); Metrics = @() }; TestResultPath = 'pester.xml'; CoveragePath = 'coverage.xml' }
        $stage = {
            param($ScriptsDirectory, $RepositoryRoot, $EvidenceDirectory, $PowerShellPaths, $PowerShellTargets)
            if (-not (Test-Path -LiteralPath $ScriptsDirectory -PathType Container) -or -not (Test-Path -LiteralPath $RepositoryRoot -PathType Container) -or -not (Test-Path -LiteralPath $EvidenceDirectory -PathType Container) -or $PowerShellPaths.Count -ne 1 -or $PowerShellTargets.Count -ne 1) { throw 'Resolved Pester stage received incomplete runner inputs.' }
            $pesterResult
        }
        $stageResolver = { $stage }
        $python = { [pscustomobject]@{ TestValidation = [pscustomobject]@{ IsValid = $true; Errors = @() }; CoverageValidation = [pscustomobject]@{ IsValid = $true; Errors = @(); Metrics = @() }; TestsPassed = $true } }
        $evidence = { [pscustomobject]@{ IsValid = $true; Errors = @() } }

        $result = Invoke-RepositoryTestRunner -ScriptsDirectory (Join-Path $PSScriptRoot '..\scripts') -Preflight $preflight -PesterStageResolver $stageResolver -PythonStage $python -EvidenceStage $evidence

        $result | Should -Be 0
    }

    It 'fails closed when the Pester stage resolver returns no stage' {
        $preflight = {
            param($repositoryRoot)
            [pscustomobject]@{ IsValid = $true; Errors = @(); CodeInventory = [pscustomobject]@{ IsValid = $true; Errors = @() }; TemplateInventory = [pscustomobject]@{ IsValid = $true; Errors = @() }; TemplateRows = @(); PowerShellPaths = @('scripts/TestRunner.psm1'); PowerShellTargets = @((Join-Path $repositoryRoot 'scripts/TestRunner.psm1')); PythonPaths = @('scripts/ParseFormats.py'); TemplateEvidence = [pscustomobject]@{ IsValid = $true; Errors = @() } }
        }

        { Invoke-RepositoryTestRunner -ScriptsDirectory (Join-Path $PSScriptRoot '..\scripts') -Preflight $preflight -PesterStageResolver { $null } } | Should -Throw '*Pester quality stage could not be resolved*'
    }

    It 'validates preflight template evidence when no evidence generator is provided' {
        $preflight = {
            param($repositoryRoot)
            [pscustomobject]@{
                IsValid = $true
                Errors = @()
                CodeInventory = [pscustomobject]@{ IsValid = $true; Errors = @() }
                TemplateInventory = [pscustomobject]@{ IsValid = $true; Errors = @() }
                TemplateRows = @()
                PowerShellPaths = @('scripts/TestRunner.psm1')
                PowerShellTargets = @((Join-Path $repositoryRoot 'scripts/TestRunner.psm1'))
                PythonPaths = @('scripts/ParseFormats.py')
                TemplateEvidence = [pscustomobject]@{ IsValid = $true; Errors = @() }
            }
        }
        $pesterResult = [pscustomobject]@{ Result = [pscustomobject]@{ FailedCount = 0 }; TestValidation = [pscustomobject]@{ IsValid = $true; Errors = @() }; CoverageValidation = [pscustomobject]@{ IsValid = $true; Errors = @(); Metrics = @() }; TestResultPath = 'pester.xml'; CoveragePath = 'coverage.xml' }
        $stageResolver = {
            {
                param($ScriptsDirectory, $RepositoryRoot, $EvidenceDirectory, $PowerShellPaths, $PowerShellTargets)
                $ScriptsDirectory | Should -Be (Join-Path $PSScriptRoot '..\scripts')
                [IO.Path]::GetFullPath($RepositoryRoot) | Should -Be ([IO.Path]::GetFullPath((Split-Path -Parent $PSScriptRoot)))
                $PowerShellPaths | Should -Contain 'scripts/TestRunner.psm1'
                $PowerShellTargets.Count | Should -Be 1
                Test-Path -LiteralPath $EvidenceDirectory -PathType Container | Should -BeTrue
                $pesterResult
            }
        }
        $python = { [pscustomobject]@{ TestValidation = [pscustomobject]@{ IsValid = $true; Errors = @() }; CoverageValidation = [pscustomobject]@{ IsValid = $true; Errors = @(); Metrics = @() }; TestsPassed = $true } }

        $result = Invoke-RepositoryTestRunner -ScriptsDirectory (Join-Path $PSScriptRoot '..\scripts') -Preflight $preflight -PesterStageResolver $stageResolver -PythonStage $python

        $result | Should -Be 1 -Because 'an injected preflight does not supply the real template evidence report'
    }

    It 'returns a successful operating-system process exit after the real entry script invokes its runner' {
        Test-EntryProcessExitCode -Code 0 | Should -Be 0
    }

    It 'preserves a failing operating-system process exit after the real entry script invokes its runner' {
        Test-EntryProcessExitCode -Code 9 | Should -Be 9
    }

    It 'confirms child-process Pester coverage cannot count the production exit statement from its grandchild' {
        $coverageDirectory = Join-Path $TestDrive 'child-process-coverage'
        $null = New-Item -ItemType Directory -Path $coverageDirectory -Force
        $fixtureTest = Join-Path $coverageDirectory 'EntryCoverage.Tests.ps1'
        $entryPath = (Resolve-Path (Join-Path $PSScriptRoot '..\scripts\Invoke-Tests.ps1')).Path
        $coveragePath = Join-Path $coverageDirectory 'entry-coverage.xml'
        $harnessScripts = Join-Path $coverageDirectory 'harness/scripts'
        $null = New-Item -ItemType Directory -Path $harnessScripts -Force
        $harnessEntry = Join-Path $harnessScripts 'Invoke-Tests.ps1'
        Copy-Item -LiteralPath $entryPath -Destination $harnessEntry
        $harnessLog = Join-Path $coverageDirectory 'grandchild-invocations.txt'
        $harnessScriptsLiteral = "'{0}'" -f $harnessScripts.Replace("'", "''")
        $moduleContent = @'
function Invoke-RepositoryTestRunner {
    param([string]$ScriptsDirectory)
    [IO.File]::WriteAllText($env:MYCODEXAGENT_ENTRY_COVERAGE_LOG, $ScriptsDirectory, [Text.UTF8Encoding]::new($false))
    return [int]$env:MYCODEXAGENT_ENTRY_COVERAGE_CODE
}
Export-ModuleMember -Function Invoke-RepositoryTestRunner
'@
        [IO.File]::WriteAllText((Join-Path $harnessScripts 'TestRunner.psm1'), $moduleContent, [Text.UTF8Encoding]::new($false))
        $entryLiteral = "'{0}'" -f $entryPath.Replace("'", "''")
        $harnessEntryLiteral = "'{0}'" -f $harnessEntry.Replace("'", "''")
        $harnessLogLiteral = "'{0}'" -f $harnessLog.Replace("'", "''")
        $fixtureBody = @"
BeforeAll { . $entryLiteral }
Describe 'entry coverage boundary' {
    It 'observes the real CLI subprocess exit without tracing its instructions in this Pester process' {
        `$pwsh = (Get-Command pwsh -ErrorAction Stop).Source
        `$child = Invoke-RunnerProcess -Command `$pwsh -Arguments @('-NoLogo','-NoProfile','-NonInteractive','-File',$harnessEntryLiteral)
        `$child.ExitCode | Should -Be 9
        (Get-Content -LiteralPath $harnessLogLiteral -Raw) | Should -Be $harnessScriptsLiteral
    }
}
"@
        [IO.File]::WriteAllText($fixtureTest, $fixtureBody, [Text.UTF8Encoding]::new($false))
        $fixtureLiteral = "'{0}'" -f $fixtureTest.Replace("'", "''")
        $coverageLiteral = "'{0}'" -f $coveragePath.Replace("'", "''")
        $coverageTargetLiteral = $entryLiteral
        $command = "Import-Module Pester -MinimumVersion 6.3.0; `$configuration = New-PesterConfiguration; `$configuration.Run.Path = $fixtureLiteral; `$configuration.Run.PassThru = `$true; `$configuration.CodeCoverage.Enabled = `$true; `$configuration.CodeCoverage.Path = @($coverageTargetLiteral); `$configuration.CodeCoverage.CoveragePercentTarget = 0; `$configuration.CodeCoverage.OutputPath = $coverageLiteral; `$result = Invoke-Pester -Configuration `$configuration; if (`$result.FailedCount -gt 0) { exit 1 }"
        $pwsh = (Get-Command pwsh -ErrorAction Stop).Source
        $previousLog = $env:MYCODEXAGENT_ENTRY_COVERAGE_LOG
        $previousCode = $env:MYCODEXAGENT_ENTRY_COVERAGE_CODE
        try {
            $env:MYCODEXAGENT_ENTRY_COVERAGE_LOG = $harnessLog
            $env:MYCODEXAGENT_ENTRY_COVERAGE_CODE = '9'
            $process = Invoke-RunnerProcess -Command $pwsh -Arguments @('-NoLogo','-NoProfile','-NonInteractive','-Command',$command)

            $process.ExitCode | Should -Be 0
            Test-Path -LiteralPath $coveragePath -PathType Leaf | Should -BeTrue
            [xml]$coverage = Get-Content -LiteralPath $coveragePath -Raw
            $class = @($coverage.report.package.class | Where-Object sourcefilename -eq 'Invoke-Tests.ps1') | Select-Object -First 1
            $class | Should -Not -BeNullOrEmpty
            $scriptMethod = $class.method | Where-Object name -eq '<script>'
            [int]($scriptMethod.counter | Where-Object type -eq 'INSTRUCTION').missed | Should -Be 2
            [int]($scriptMethod.counter | Where-Object type -eq 'INSTRUCTION').covered | Should -BeGreaterThan 0
        }
        finally {
            if ($null -eq $previousLog) { Remove-Item Env:MYCODEXAGENT_ENTRY_COVERAGE_LOG -ErrorAction SilentlyContinue } else { $env:MYCODEXAGENT_ENTRY_COVERAGE_LOG = $previousLog }
            if ($null -eq $previousCode) { Remove-Item Env:MYCODEXAGENT_ENTRY_COVERAGE_CODE -ErrorAction SilentlyContinue } else { $env:MYCODEXAGENT_ENTRY_COVERAGE_CODE = $previousCode }
        }
    }
}
