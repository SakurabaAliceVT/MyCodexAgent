BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\scripts\TestRunner.psm1') -Force
    . (Join-Path $PSScriptRoot '..\scripts\Invoke-Tests.ps1')
    if (-not ('MyCodexAgentRecordingHost' -as [type])) {
        Add-Type -TypeDefinition 'public class MyCodexAgentRecordingHost { public int ExitCode { get; private set; } public void SetShouldExit(int code) { ExitCode = code; } }'
    }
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
    It 'routes a successful entry result through the host exit contract' {
        $hostAdapter = [MyCodexAgentRecordingHost]::new()
        $code = Invoke-TestsFileEntry -InvocationName 'Invoke-Tests.ps1' -HostAdapter $hostAdapter -Runner { 0 }
        $code | Should -Be 0
        $hostAdapter.ExitCode | Should -Be 0
    }

    It 'routes a failing entry result through the host exit contract' {
        $hostAdapter = [MyCodexAgentRecordingHost]::new()
        $code = Invoke-TestsFileEntry -InvocationName 'Invoke-Tests.ps1' -HostAdapter $hostAdapter -Runner { 9 }
        $code | Should -Be 9
        $hostAdapter.ExitCode | Should -Be 9
    }

    It 'does not request a process exit when the script is dot sourced' {
        $hostAdapter = [MyCodexAgentRecordingHost]::new()
        $code = Invoke-TestsFileEntry -InvocationName '.' -HostAdapter $hostAdapter -Runner { throw 'The dot source path must not run the test runner.' }
        $code | Should -Be 0
        $hostAdapter.ExitCode | Should -Be 0
    }

    It 'returns a no-op result from the main adapter when it is dot sourced' {
        $code = Invoke-TestsMain -InvocationName '.' -Runner { throw 'The dot source path must not run the test runner.' } -ReturnExitCode
        $code | Should -Be 0
    }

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
        $executed = [Collections.Generic.List[bool]]::new()
        $testInvoker = {
            param($Configuration)
            [IO.Path]::GetFullPath($Configuration.Run.Path.Value) | Should -Be ([IO.Path]::GetFullPath((Join-Path $fixtureRoot 'tests')))
            $Configuration.CodeCoverage.Enabled.Value | Should -BeTrue
            $Configuration.TestResult.Enabled.Value | Should -BeTrue
            [IO.File]::WriteAllText($Configuration.CodeCoverage.OutputPath.Value, '<coverage />', [Text.UTF8Encoding]::new($false))
            [IO.File]::WriteAllText($Configuration.TestResult.OutputPath.Value, '<test-results />', [Text.UTF8Encoding]::new($false))
            $executed.Add($true)
            [pscustomobject]@{ PassedCount = 2; FailedCount = 0 }
        }
        $testValidator = { param($path, $requiredPath, $repository) [pscustomobject]@{ IsValid = (Test-Path -LiteralPath $path -PathType Leaf) -and -not [string]::IsNullOrWhiteSpace($requiredPath) -and $repository -eq $fixtureRoot; Errors = @() } }
        $coverageValidator = { param($path, $files, $repository) [pscustomobject]@{ IsValid = (Test-Path -LiteralPath $path -PathType Leaf) -and $files.Count -eq 1 -and $repository -eq $fixtureRoot; Errors = @(); Metrics = @() } }

        $stage = Invoke-PesterQualityStage -ScriptsDirectory $scriptsDirectory -RepositoryRoot $fixtureRoot -EvidenceDirectory $evidenceDirectory -PowerShellPaths @('scripts/fixture.psm1') -PowerShellTargets @((Join-Path $scriptsDirectory 'fixture.psm1')) -TestReportValidator $testValidator -CoverageReportValidator $coverageValidator -TestInvoker $testInvoker

        $stage.Result.PassedCount | Should -Be 2
        $executed.Count | Should -Be 1
        $stage.TestValidation.IsValid | Should -BeTrue
        $stage.CoverageValidation.IsValid | Should -BeTrue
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
        $pesterStage = {
            param($ScriptsDirectory, $RepositoryRoot, $EvidenceDirectory, $PowerShellPaths, $PowerShellTargets)
            $ScriptsDirectory | Should -Be (Join-Path $PSScriptRoot '..\scripts')
            [IO.Path]::GetFullPath($RepositoryRoot) | Should -Be ([IO.Path]::GetFullPath((Split-Path -Parent $PSScriptRoot)))
            $PowerShellPaths | Should -Contain 'scripts/TestRunner.psm1'
            $PowerShellTargets.Count | Should -Be 1
            Test-Path -LiteralPath $EvidenceDirectory -PathType Container | Should -BeTrue
            $pesterResult
        }
        $python = { [pscustomobject]@{ TestValidation = [pscustomobject]@{ IsValid = $true; Errors = @() }; CoverageValidation = [pscustomobject]@{ IsValid = $true; Errors = @(); Metrics = @() }; TestsPassed = $true } }

        $result = Invoke-RepositoryTestRunner -ScriptsDirectory (Join-Path $PSScriptRoot '..\scripts') -Preflight $preflight -PesterStage $pesterStage -PythonStage $python

        $result | Should -Be 1 -Because 'an injected preflight does not supply the real template evidence report'
    }

    It 'returns a successful operating-system process exit after the real entry script invokes its runner' {
        Test-EntryProcessExitCode -Code 0 | Should -Be 0
    }

    It 'preserves a failing operating-system process exit after the real entry script invokes its runner' {
        Test-EntryProcessExitCode -Code 9 | Should -Be 9
    }
}
