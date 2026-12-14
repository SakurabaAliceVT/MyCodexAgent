BeforeAll {
    $script:PreviousPythonExecutable = $env:MYCODEXAGENT_PYTHON
    Remove-Item Env:MYCODEXAGENT_PYTHON -ErrorAction SilentlyContinue
    Import-Module (Join-Path $PSScriptRoot '..\scripts\TestRunner.psm1') -Force
    Import-Module (Join-Path $PSScriptRoot '..\scripts\QualityGate.psm1') -Force

    function Get-FakeRunnerPreflight {
        return [pscustomobject]@{
            IsValid = $true
            Errors = @()
            CodeInventory = [pscustomobject]@{ IsValid = $true; Errors = @() }
            TemplateInventory = [pscustomobject]@{ IsValid = $true; Errors = @() }
            TemplateRows = @([pscustomobject]@{ path = 'templates/example.txt' })
            PowerShellPaths = @('scripts/TestRunner.psm1')
            PowerShellTargets = @((Join-Path (Split-Path -Parent $PSScriptRoot) 'scripts/TestRunner.psm1'))
            PythonPaths = @('scripts/ParseFormats.py')
            TemplateEvidence = [pscustomobject]@{ IsValid = $true; Errors = @() }
        }
    }

    function Get-FakeRunnerPesterResult {
        param([int]$FailedCount = 0, [bool]$Valid = $true)
        return [pscustomobject]@{
            Result = [pscustomobject]@{ FailedCount = $FailedCount }
            TestValidation = [pscustomobject]@{ IsValid = $Valid; Errors = $(if ($Valid) { @() } else { @('Pester report invalid') }); }
            CoverageValidation = [pscustomobject]@{ IsValid = $Valid; Errors = $(if ($Valid) { @() } else { @('Coverage report invalid') }); Metrics = @() }
            TestResultPath = 'pester-results.xml'
            CoveragePath = 'powershell-coverage.xml'
        }
    }

    function Get-FakeRunnerPythonResult {
        param([bool]$TestsPassed = $true, [bool]$Valid = $true)
        return [pscustomobject]@{
            TestValidation = [pscustomobject]@{ IsValid = $Valid; Errors = $(if ($Valid) { @() } else { @('Python report invalid') }); Passed = $(if ($TestsPassed) { 2 } else { 0 }); Failed = $(if ($TestsPassed) { 0 } else { 1 }); Skipped = 0 }
            CoverageValidation = [pscustomobject]@{ IsValid = $Valid; Errors = $(if ($Valid) { @() } else { @('Python coverage invalid') }); Metrics = @() }
            TestsPassed = $TestsPassed
        }
    }

    function Invoke-FakeRepositoryTestRunner {
        param(
            [scriptblock]$Preflight = { Get-FakeRunnerPreflight },
            [scriptblock]$PesterStage = { Get-FakeRunnerPesterResult },
            [scriptblock]$PythonStage = { Get-FakeRunnerPythonResult },
            [scriptblock]$EvidenceStage = { [pscustomobject]@{ IsValid = $true; Errors = @() } }
        )

        return Invoke-RepositoryTestRunner -ScriptsDirectory (Join-Path $PSScriptRoot '..\scripts') -Preflight $Preflight -PesterStage $PesterStage -PythonStage $PythonStage -EvidenceStage $EvidenceStage
    }
}

AfterAll {
    if ($null -eq $script:PreviousPythonExecutable) { Remove-Item Env:MYCODEXAGENT_PYTHON -ErrorAction SilentlyContinue }
    else { $env:MYCODEXAGENT_PYTHON = $script:PreviousPythonExecutable }
}

Describe 'Quality test-run evidence isolation' {
    BeforeEach {
        $script:PreviousEvidenceRoot = $env:MYCODEXAGENT_EVIDENCE_DIR
        $env:MYCODEXAGENT_EVIDENCE_DIR = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
    }

    AfterEach {
        if ($null -eq $script:PreviousEvidenceRoot) { Remove-Item Env:MYCODEXAGENT_EVIDENCE_DIR -ErrorAction SilentlyContinue }
        else { $env:MYCODEXAGENT_EVIDENCE_DIR = $script:PreviousEvidenceRoot }
    }

    It 'creates a unique invocation directory below the configured evidence root' {
        $base = Join-Path $TestDrive 'evidence-root'

        $first = New-QualityEvidenceDirectory -BaseDirectory $base -Confirm:$false
        $second = New-QualityEvidenceDirectory -BaseDirectory $base -Confirm:$false

        (Test-Path -LiteralPath $first -PathType Container) | Should -BeTrue
        (Test-Path -LiteralPath $second -PathType Container) | Should -BeTrue
        $first | Should -Not -Be $second
        [IO.Path]::GetDirectoryName($first) | Should -Be ([IO.Path]::GetFullPath($base))
        [IO.Path]::GetDirectoryName($second) | Should -Be ([IO.Path]::GetFullPath($base))
    }

    It 'binds quality evidence to one exact commit and rejects tracked or untracked worktree changes' {
        $commit = 'a' * 40
        $cleanGit = { param($command, $arguments) if ($command -cne 'git') { throw 'Expected Git.' }; if ($arguments -contains 'rev-parse') { [pscustomobject]@{ Output = @($commit); ExitCode = 0 } } else { [pscustomobject]@{ Output = @(); ExitCode = 0 } } }
        $clean = Get-QualityRepositoryState -RepositoryRoot $TestDrive -ProcessInvoker $cleanGit

        $clean.IsClean | Should -BeTrue
        $clean.Commit | Should -Be $commit
        $clean.ChangedPaths.Count | Should -Be 0

        $dirtyGit = { param($command, $arguments) if ($command -cne 'git') { throw 'Expected Git.' }; if ($arguments -contains 'rev-parse') { [pscustomobject]@{ Output = @($commit); ExitCode = 0 } } else { [pscustomobject]@{ Output = @(' M scripts/TestRunner.psm1', '?? untracked.txt'); ExitCode = 0 } } }
        $dirty = Get-QualityRepositoryState -RepositoryRoot $TestDrive -ProcessInvoker $dirtyGit

        $dirty.IsClean | Should -BeFalse
        $dirty.Errors | Should -Contain 'Quality evidence requires a clean worktree at the recorded HEAD.'
        $dirty.ChangedPaths.Count | Should -Be 2

        $invalidHead = { param($command, $arguments) if ($command -cne 'git' -or $arguments -notcontains 'rev-parse') { throw 'Expected the Git HEAD probe.' }; [pscustomobject]@{ Output = @('not-a-commit'); ExitCode = 0 } }
        (Get-QualityRepositoryState -RepositoryRoot $TestDrive -ProcessInvoker $invalidHead).IsClean | Should -BeFalse
    }

    It 'fails closed when Git cannot determine the worktree status' {
        $commit = 'b' * 40
        $statusFailure = {
            param($command, $arguments)
            if ($command -cne 'git') { throw 'Expected Git.' }
            if ($arguments -contains 'rev-parse') { return [pscustomobject]@{ Output = @($commit); ExitCode = 0 } }
            return [pscustomobject]@{ Output = @(); ExitCode = 1 }
        }

        $state = Get-QualityRepositoryState -RepositoryRoot $TestDrive -ProcessInvoker $statusFailure

        $state.IsClean | Should -BeFalse
        $state.Commit | Should -Be $commit
        $state.ChangedPaths.Count | Should -Be 0
        $state.Errors | Should -Contain 'Unable to verify the repository worktree status.'
    }

    It 'rejects a clean repository before tests when the required code inventory is missing' {
        $repositoryRoot = Join-Path $TestDrive 'clean-missing-inventory'
        $scriptsDirectory = Join-Path $repositoryRoot 'scripts'
        $verificationDirectory = Join-Path $repositoryRoot 'docs/verification'
        $null = New-Item -ItemType Directory -Path $scriptsDirectory -Force
        $null = New-Item -ItemType Directory -Path $verificationDirectory -Force
        & git -C $repositoryRoot init --quiet
        & git -C $repositoryRoot config user.name 'MyCodexAgent test'
        & git -C $repositoryRoot config user.email 'mycodexagent-test@example.invalid'
        [IO.File]::WriteAllText((Join-Path $verificationDirectory 'templateInventory.csv'), "path,classification,verification_method,verification_status,evidence_reference`n", [Text.UTF8Encoding]::new($false))
        & git -C $repositoryRoot add -- .
        & git -C $repositoryRoot -c commit.gpgsign=false commit --quiet -m 'test fixture baseline'
        if ($LASTEXITCODE -ne 0) { throw 'Could not create the clean test repository.' }

        { Invoke-RepositoryTestRunner -ScriptsDirectory $scriptsDirectory } | Should -Throw '*Code inventory is missing*'
    }

    It 'distinguishes a real clean Git worktree from tracked and untracked changes' {
        $repositoryRoot = Join-Path $TestDrive 'real-git-state'
        $null = New-Item -ItemType Directory -Path $repositoryRoot
        & git -C $repositoryRoot init --quiet
        & git -C $repositoryRoot config user.name 'MyCodexAgent test'
        & git -C $repositoryRoot config user.email 'mycodexagent-test@example.invalid'
        [IO.File]::WriteAllText((Join-Path $repositoryRoot 'tracked.txt'), 'initial')
        & git -C $repositoryRoot add -- tracked.txt
        & git -C $repositoryRoot -c commit.gpgsign=false commit --quiet -m 'isolated test baseline'
        if ($LASTEXITCODE -ne 0) { throw 'Could not create the isolated repository commit.' }

        $clean = Get-QualityRepositoryState -RepositoryRoot $repositoryRoot
        $clean.IsClean | Should -BeTrue
        $clean.Commit | Should -Be ((& git -C $repositoryRoot rev-parse HEAD).Trim())

        [IO.File]::WriteAllText((Join-Path $repositoryRoot 'tracked.txt'), 'modified')
        [IO.File]::WriteAllText((Join-Path $repositoryRoot 'untracked.txt'), 'new')
        $dirty = Get-QualityRepositoryState -RepositoryRoot $repositoryRoot

        $dirty.IsClean | Should -BeFalse
        $dirty.ChangedPaths.Count | Should -Be 2
        $dirty.ChangedPaths | Should -Contain ' M tracked.txt'
        $dirty.ChangedPaths | Should -Contain '?? untracked.txt'
    }

    It 'defaults to an invocation-specific child of the system temporary evidence root' {
        $previous = $env:MYCODEXAGENT_EVIDENCE_DIR
        $directory = $null
        try {
            Remove-Item Env:MYCODEXAGENT_EVIDENCE_DIR -ErrorAction SilentlyContinue
            $directory = New-QualityEvidenceDirectory -Confirm:$false

            (Test-Path -LiteralPath $directory -PathType Container) | Should -BeTrue
            [IO.Path]::GetDirectoryName($directory) | Should -Be (Join-Path ([IO.Path]::GetTempPath()) 'MyCodexAgent-quality-evidence')
        }
        finally {
            if ($directory -and (Test-Path -LiteralPath $directory)) { Remove-Item -LiteralPath $directory -Force -Recurse }
            if ($null -eq $previous) { Remove-Item Env:MYCODEXAGENT_EVIDENCE_DIR -ErrorAction SilentlyContinue }
            else { $env:MYCODEXAGENT_EVIDENCE_DIR = $previous }
        }
    }

    It 'keeps template evidence output inside the isolated run even if a shared override is set' {
        $runDirectory = New-QualityEvidenceDirectory -BaseDirectory $TestDrive -Confirm:$false
        $externalReport = Join-Path $TestDrive 'stale-template-evidence.json'
        $env:MYCODEXAGENT_TEMPLATE_EVIDENCE = $externalReport
        try {
            $reportPath = Get-TemplateEvidenceReportPath -EvidenceDirectory $runDirectory

            $reportPath | Should -Be (Join-Path $runDirectory 'template-evidence.json')
            $reportPath.StartsWith($runDirectory, [StringComparison]::OrdinalIgnoreCase) | Should -BeTrue
        }
        finally {
            Remove-Item Env:MYCODEXAGENT_TEMPLATE_EVIDENCE -ErrorAction SilentlyContinue
        }
    }

    It 'fails when the configured evidence root is a file' {
        $filePath = Join-Path $TestDrive 'not-a-directory'
        [IO.File]::WriteAllText($filePath, 'fixture')

        { New-QualityEvidenceDirectory -BaseDirectory $filePath -Confirm:$false } | Should -Throw
    }

    It 'honors WhatIf and does not create an evidence run directory' {
        $base = Join-Path $TestDrive 'what-if-root'
        $null = New-Item -ItemType Directory -Path $base

        { New-QualityEvidenceDirectory -BaseDirectory $base -WhatIf } | Should -Throw '*not approved*'
        @(Get-ChildItem -LiteralPath $base -Force).Count | Should -Be 0
    }

    It 'passes the combined gate when all injected quality stages pass' {
        Invoke-FakeRepositoryTestRunner | Should -Be 0
    }

    It 'returns only the scalar process exit code when coverage diagnostics are present' {
        $pesterStage = {
            $result = Get-FakeRunnerPesterResult
            $result.CoverageValidation.Metrics = @([pscustomobject]@{ File = 'scripts/TestRunner.psm1'; Metric = 'LINE'; Covered = 1; Total = 1; Percent = 100 })
            $result
        }
        $pythonStage = {
            $result = Get-FakeRunnerPythonResult
            $result.CoverageValidation.Metrics = @([pscustomobject]@{ File = 'scripts/ParseFormats.py'; Metric = 'STATEMENT'; Covered = 1; Total = 1; Percent = 100 })
            $result
        }

        $output = @(Invoke-FakeRepositoryTestRunner -PesterStage $pesterStage -PythonStage $pythonStage)

        $output.Count | Should -Be 1
        $output[0] | Should -BeOfType ([int])
        $output[0] | Should -Be 0
    }

    It 'fails the combined gate when required Pester tests fail' {
        $pesterStage = { Get-FakeRunnerPesterResult -FailedCount 1 }

        Invoke-FakeRepositoryTestRunner -PesterStage $pesterStage | Should -Be 1
    }

    It 'fails closed before running tests when preflight validation fails' {
        $preflight = { [pscustomobject]@{ IsValid = $false; Errors = @('inventory mismatch') } }
        $unexpectedStage = { throw 'A test stage must not run after failed preflight.' }

        Invoke-FakeRepositoryTestRunner -Preflight $preflight -PesterStage $unexpectedStage -PythonStage $unexpectedStage | Should -Be 1
    }

    It 'fails the combined gate when Python tests or their report fail validation' {
        $pythonStage = { Get-FakeRunnerPythonResult -TestsPassed $false -Valid $false }

        Invoke-FakeRepositoryTestRunner -PythonStage $pythonStage | Should -Be 1
    }

    It 'fails the combined gate when template evidence is invalid' {
        $evidenceStage = { [pscustomobject]@{ IsValid = $false; Errors = @('template evidence missing') } }

        Invoke-FakeRepositoryTestRunner -EvidenceStage $evidenceStage | Should -Be 1
    }

    It 'fails the integrated runner when the real template evidence validator finds no report' {
        $preflight = {
            param($repositoryRoot, $commit, $runId, $evidenceDirectory, $reportPath)
            $rows = @(Import-Csv -LiteralPath (Join-Path $repositoryRoot 'docs/verification/templateInventory.csv'))
            $evidence = Get-TemplateEvidenceValidation -ReportPath $reportPath -ExpectedPaths @($rows.path) -ExpectedCommit $commit -ContractPath (Join-Path $repositoryRoot 'docs/verification/templateVerificationContracts.csv') -EvidenceRoot $evidenceDirectory -ExpectedRunId $runId
            $result = Get-FakeRunnerPreflight
            $result.TemplateRows = $rows
            $result.TemplateEvidence = $evidence
            return $result
        }

        Invoke-FakeRepositoryTestRunner -Preflight $preflight -EvidenceStage $null | Should -Be 1
    }

    It 'builds the Pester run configuration and validates both generated reports through injected tools' {
        $invoker = { param($configuration) if ($configuration.CodeCoverage.Enabled -and $configuration.TestResult.Enabled) { [pscustomobject]@{ FailedCount = 0; PassedCount = 1 } } else { throw 'Pester configuration is missing required reports.' } }
        $validReport = { param($path, $requiredPath, $repository) if ($path -and $requiredPath -and $repository) { [pscustomobject]@{ IsValid = $true; Errors = @() } } else { throw 'Pester validator inputs are incomplete.' } }
        $validCoverage = { param($path, $files, $repository) if ($path -and $files.Count -gt 0 -and $repository) { [pscustomobject]@{ IsValid = $true; Errors = @(); Metrics = @() } } else { throw 'Coverage validator inputs are incomplete.' } }
        $runDirectory = New-QualityEvidenceDirectory -BaseDirectory $TestDrive -Confirm:$false

        $stage = Invoke-PesterQualityStage -ScriptsDirectory (Join-Path $PSScriptRoot '..\scripts') -RepositoryRoot (Split-Path -Parent $PSScriptRoot) -EvidenceDirectory $runDirectory -PowerShellPaths @('scripts/TestRunner.psm1') -PowerShellTargets @((Join-Path (Split-Path -Parent $PSScriptRoot) 'scripts/TestRunner.psm1')) -TestInvoker $invoker -TestReportValidator $validReport -CoverageReportValidator $validCoverage

        $stage.Result.FailedCount | Should -Be 0
        $stage.TestValidation.IsValid | Should -BeTrue
        $stage.CoverageValidation.IsValid | Should -BeTrue
        $stage.TestResultPath | Should -Be (Join-Path $runDirectory 'pester-results.xml')
        $stage.CoveragePath | Should -Be (Join-Path $runDirectory 'powershell-coverage.xml')
    }

    It 'fails the Pester stage when the default report validators find missing reports' {
        $runDirectory = New-QualityEvidenceDirectory -BaseDirectory $TestDrive -Confirm:$false
        $invoker = {
            param($configuration)
            if (-not $configuration.TestResult.Enabled -or -not $configuration.CodeCoverage.Enabled) { throw 'Pester reports must be enabled even when their files are missing.' }
            [pscustomobject]@{ FailedCount = 0; PassedCount = 1 }
        }

        $stage = Invoke-PesterQualityStage -ScriptsDirectory (Join-Path $PSScriptRoot '..\scripts') -RepositoryRoot (Split-Path -Parent $PSScriptRoot) -EvidenceDirectory $runDirectory -PowerShellPaths @('scripts/TestRunner.psm1') -PowerShellTargets @((Join-Path (Split-Path -Parent $PSScriptRoot) 'scripts/TestRunner.psm1')) -TestInvoker $invoker

        $stage.Result.FailedCount | Should -Be 0
        $stage.TestValidation.IsValid | Should -BeFalse
        $stage.TestValidation.Errors | Should -Contain 'Test result or required-test manifest is missing.'
        $stage.CoverageValidation.IsValid | Should -BeFalse
        $stage.CoverageValidation.Errors | Should -Contain 'Coverage report is missing or expected target set is empty.'
    }

    It 'runs the Python coverage stage and validates test and coverage reports through injected tools' {
        $runtime = { param($configured) if (-not [string]::IsNullOrWhiteSpace($configured)) { throw 'The fake runtime expects the default interpreter selection.' }; [pscustomobject]@{ IsAvailable = $true; Command = 'python'; Prefix = @(); Error = $null } }
        $process = {
            param($command, $arguments)
            if ($command -cne 'python') { throw 'Unexpected Python executable.' }
            if ($arguments -contains '--version') { return [pscustomobject]@{ Output = @('Coverage.py, version 7.18.0'); ExitCode = 0 } }
            return [pscustomobject]@{ Output = @(); ExitCode = 0 }
        }
        $validTests = { param($path, $required, $commit) if ($path -and $required.Count -gt 0 -and $commit.Length -eq 40) { [pscustomobject]@{ IsValid = $true; Errors = @(); Passed = 2; Failed = 0; Skipped = 0 } } else { throw 'Python report validator inputs are incomplete.' } }
        $validCoverage = { param($path, $files, $repository) if ($path -and $files.Count -gt 0 -and $repository) { [pscustomobject]@{ IsValid = $true; Errors = @(); Metrics = @() } } else { throw 'Python coverage validator inputs are incomplete.' } }

        $stage = Invoke-PythonQualityStage -RepositoryRoot (Split-Path -Parent $PSScriptRoot) -PythonPaths @('scripts/ParseFormats.py') -Commit ('a' * 40) -PythonReportPath (Join-Path $TestDrive 'coverage.json') -PythonTestReportPath (Join-Path $TestDrive 'tests.json') -RuntimeResolver $runtime -ProcessInvoker $process -TestReportValidator $validTests -CoverageReportValidator $validCoverage

        $stage.TestsPassed | Should -BeTrue
        $stage.TestValidation.Passed | Should -Be 2
        $stage.CoverageValidation.IsValid | Should -BeTrue
    }

    It 'captures a real child process output and zero exit status without starting Pester recursively' {
        $powershell = (Get-Command pwsh -ErrorAction Stop).Source
        $process = Invoke-RunnerProcess -Command $powershell -Arguments @('-NoLogo', '-NoProfile', '-Command', '[Console]::WriteLine("runner probe"); exit 0')

        $process.ExitCode | Should -Be 0
        ($process.Output -join ' ') | Should -Match 'runner probe'
    }

    It 'preserves a failing child process exit status' {
        $powershell = (Get-Command pwsh -ErrorAction Stop).Source
        $process = Invoke-RunnerProcess -Command $powershell -Arguments @('-NoLogo', '-NoProfile', '-Command', 'exit 7')

        $process.ExitCode | Should -Be 7
    }

    It 'returns a successful runner result from the entry script without exiting the Pester process' {
        $entryPath = (Resolve-Path (Join-Path $PSScriptRoot '..\scripts\Invoke-Tests.ps1')).Path
        $expectedScriptsDirectory = (Resolve-Path (Join-Path $PSScriptRoot '..\scripts')).Path
        $runner = { param($scriptsDirectory) if ($scriptsDirectory -ne $expectedScriptsDirectory) { throw 'The entry point passed an unexpected scripts directory.' }; return 0 }
        . $entryPath

        $exitCode = Invoke-TestsEntryPoint -Runner $runner -ReturnExitCode

        $exitCode | Should -BeOfType ([int])
        $exitCode | Should -Be 0
    }

    It 'returns a failing runner result from the entry script without exiting the Pester process' {
        $entryPath = (Resolve-Path (Join-Path $PSScriptRoot '..\scripts\Invoke-Tests.ps1')).Path
        $runner = { param($scriptsDirectory) if ([string]::IsNullOrWhiteSpace($scriptsDirectory)) { throw 'The entry point omitted its scripts directory.' }; return 9 }
        . $entryPath

        $exitCode = Invoke-TestsEntryPoint -Runner $runner -ReturnExitCode

        $exitCode | Should -Be 9
    }

    It 'passes the runner result to the injected exit action when the entry is dot-sourced' {
        $entryPath = (Resolve-Path (Join-Path $PSScriptRoot '..\scripts\Invoke-Tests.ps1')).Path
        $runner = { param($scriptsDirectory) if ([string]::IsNullOrWhiteSpace($scriptsDirectory)) { throw 'The entry point omitted its scripts directory.' }; return 9 }
        $receivedExitCodes = [Collections.Generic.List[int]]::new()
        $exitAction = { param($code) $receivedExitCodes.Add($code) }
        . $entryPath

        Invoke-TestsEntryPoint -Runner $runner -ExitAction $exitAction

        $receivedExitCodes.Count | Should -Be 1
        $receivedExitCodes[0] | Should -Be 9
    }

    It 'uses the real CLI exit path for a successful entry result in pwsh' {
        $fixtureRoot = Join-Path $TestDrive 'entry-success'
        $fixtureScripts = Join-Path $fixtureRoot 'scripts'
        $null = New-Item -ItemType Directory -Path $fixtureScripts -Force
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot '..\scripts\Invoke-Tests.ps1') -Destination (Join-Path $fixtureScripts 'Invoke-Tests.ps1')
        $fakeRunner = "function Invoke-RepositoryTestRunner { param([string]`$ScriptsDirectory) if ([string]::IsNullOrWhiteSpace(`$ScriptsDirectory)) { throw 'Missing scripts path.' }; return 0 }`nExport-ModuleMember -Function Invoke-RepositoryTestRunner"
        [IO.File]::WriteAllText((Join-Path $fixtureScripts 'TestRunner.psm1'), $fakeRunner, [Text.UTF8Encoding]::new($false))
        $powershell = (Get-Command pwsh -ErrorAction Stop).Source
        $process = Invoke-RunnerProcess -Command $powershell -Arguments @('-NoLogo', '-NoProfile', '-NonInteractive', '-File', (Join-Path $fixtureScripts 'Invoke-Tests.ps1'))

        $process.ExitCode | Should -Be 0
    }

    It 'uses the real CLI exit path for a failing entry result in pwsh' {
        $fixtureRoot = Join-Path $TestDrive 'entry-failure'
        $fixtureScripts = Join-Path $fixtureRoot 'scripts'
        $null = New-Item -ItemType Directory -Path $fixtureScripts -Force
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot '..\scripts\Invoke-Tests.ps1') -Destination (Join-Path $fixtureScripts 'Invoke-Tests.ps1')
        $fakeRunner = "function Invoke-RepositoryTestRunner { param([string]`$ScriptsDirectory) if ([string]::IsNullOrWhiteSpace(`$ScriptsDirectory)) { throw 'Missing scripts path.' }; return 9 }`nExport-ModuleMember -Function Invoke-RepositoryTestRunner"
        [IO.File]::WriteAllText((Join-Path $fixtureScripts 'TestRunner.psm1'), $fakeRunner, [Text.UTF8Encoding]::new($false))
        $powershell = (Get-Command pwsh -ErrorAction Stop).Source
        $process = Invoke-RunnerProcess -Command $powershell -Arguments @('-NoLogo', '-NoProfile', '-NonInteractive', '-File', (Join-Path $fixtureScripts 'Invoke-Tests.ps1'))

        $process.ExitCode | Should -Be 9
    }

    It 'rejects a runner result that is not a nonnegative integer' {
        $entryPath = (Resolve-Path (Join-Path $PSScriptRoot '..\scripts\Invoke-Tests.ps1')).Path
        $runner = { param($scriptsDirectory) if ([string]::IsNullOrWhiteSpace($scriptsDirectory)) { throw 'The entry point omitted its scripts directory.' }; return 'pass' }
        . $entryPath

        { Invoke-TestsEntryPoint -Runner $runner -ReturnExitCode } | Should -Throw '*nonnegative integer exit code*'
    }

    It 'requires an explicit exit action when the entry point owns process termination' {
        $entryPath = (Resolve-Path (Join-Path $PSScriptRoot '..\scripts\Invoke-Tests.ps1')).Path
        $runner = { param($scriptsDirectory) if ([string]::IsNullOrWhiteSpace($scriptsDirectory)) { throw 'The entry point omitted its scripts directory.' }; return 0 }
        . $entryPath

        { Invoke-TestsEntryPoint -Runner $runner } | Should -Throw '*An exit action is required*'
    }

    It 'fails the Python stage when its runtime is unavailable' {
        $runtime = { param($configured) if (-not [string]::IsNullOrWhiteSpace($configured)) { throw 'The fake runtime expects the default interpreter selection.' }; [pscustomobject]@{ IsAvailable = $false; Command = $null; Prefix = @(); Error = 'runtime missing' } }
        $unexpectedProcess = { throw 'Python process must not run without a validated runtime.' }

        $stage = Invoke-PythonQualityStage -RepositoryRoot (Split-Path -Parent $PSScriptRoot) -PythonPaths @('scripts/ParseFormats.py') -Commit ('a' * 40) -PythonReportPath (Join-Path $TestDrive 'coverage.json') -PythonTestReportPath (Join-Path $TestDrive 'tests.json') -RuntimeResolver $runtime -ProcessInvoker $unexpectedProcess

        $stage.TestsPassed | Should -BeFalse
        $stage.CoverageValidation.IsValid | Should -BeFalse
        $stage.CoverageValidation.Errors | Should -Contain 'runtime missing'
    }

    It 'fails the Python stage when the selected coverage tool has the wrong version' {
        $runtime = { param($configured) if (-not [string]::IsNullOrWhiteSpace($configured)) { throw 'The fake runtime expects the default interpreter selection.' }; [pscustomobject]@{ IsAvailable = $true; Command = 'python'; Prefix = @(); Error = $null } }
        $process = { param($command, $arguments) if ($command -cne 'python' -or $arguments -notcontains '--version') { throw 'Unexpected Python coverage version probe.' }; [pscustomobject]@{ Output = @('Coverage.py, version 7.17.0'); ExitCode = 0 } }

        $stage = Invoke-PythonQualityStage -RepositoryRoot (Split-Path -Parent $PSScriptRoot) -PythonPaths @('scripts/ParseFormats.py') -Commit ('a' * 40) -PythonReportPath (Join-Path $TestDrive 'coverage.json') -PythonTestReportPath (Join-Path $TestDrive 'tests.json') -RuntimeResolver $runtime -ProcessInvoker $process

        $stage.CoverageValidation.IsValid | Should -BeFalse
        $stage.CoverageValidation.Errors | Should -Contain 'coverage.py 7.18.0 is required in the selected Python environment.'
    }

    It 'fails the Python stage when the coverage version probe exits unsuccessfully' {
        $runtime = { param($configured) if (-not [string]::IsNullOrWhiteSpace($configured)) { throw 'The fake runtime expects the default interpreter selection.' }; [pscustomobject]@{ IsAvailable = $true; Command = 'python'; Prefix = @(); Error = $null } }
        $process = {
            param($command, $arguments)
            if ($command -cne 'python' -or $arguments -notcontains '--version') { throw 'No later Python command should run after the failed version probe.' }
            [pscustomobject]@{ Output = @('Coverage.py, version 7.18.0'); ExitCode = 1 }
        }

        $stage = Invoke-PythonQualityStage -RepositoryRoot (Split-Path -Parent $PSScriptRoot) -PythonPaths @('scripts/ParseFormats.py') -Commit ('d' * 40) -PythonReportPath (Join-Path $TestDrive 'coverage.json') -PythonTestReportPath (Join-Path $TestDrive 'tests.json') -RuntimeResolver $runtime -ProcessInvoker $process

        $stage.TestsPassed | Should -BeFalse
        $stage.CoverageValidation.IsValid | Should -BeFalse
        $stage.CoverageValidation.Errors | Should -Contain 'coverage.py 7.18.0 is required in the selected Python environment.'
    }

    It 'fails the Python stage when stale coverage data cannot be erased' {
        $runtime = { param($configured) if (-not [string]::IsNullOrWhiteSpace($configured)) { throw 'The fake runtime expects the default interpreter selection.' }; [pscustomobject]@{ IsAvailable = $true; Command = 'python'; Prefix = @(); Error = $null } }
        $process = {
            param($command, $arguments)
            if ($command -cne 'python') { throw 'Unexpected Python executable.' }
            if ($arguments -contains '--version') { return [pscustomobject]@{ Output = @('Coverage.py, version 7.18.0'); ExitCode = 0 } }
            return [pscustomobject]@{ Output = @(); ExitCode = 1 }
        }

        $stage = Invoke-PythonQualityStage -RepositoryRoot (Split-Path -Parent $PSScriptRoot) -PythonPaths @('scripts/ParseFormats.py') -Commit ('a' * 40) -PythonReportPath (Join-Path $TestDrive 'coverage.json') -PythonTestReportPath (Join-Path $TestDrive 'tests.json') -RuntimeResolver $runtime -ProcessInvoker $process

        $stage.TestsPassed | Should -BeFalse
        $stage.CoverageValidation.Errors | Should -Contain 'coverage.py could not erase stale measurement data.'
    }

    It 'fails the Python stage when the test process fails even if its report validator passes' {
        $runtime = { param($configured) if (-not [string]::IsNullOrWhiteSpace($configured)) { throw 'The fake runtime expects the default interpreter selection.' }; [pscustomobject]@{ IsAvailable = $true; Command = 'python'; Prefix = @(); Error = $null } }
        $process = {
            param($command, $arguments)
            if ($command -cne 'python') { throw 'Unexpected Python executable.' }
            if ($arguments -contains '--version') { return [pscustomobject]@{ Output = @('Coverage.py, version 7.18.0'); ExitCode = 0 } }
            if ($arguments -contains 'erase') { return [pscustomobject]@{ Output = @(); ExitCode = 0 } }
            return [pscustomobject]@{ Output = @(); ExitCode = 1 }
        }
        $validTests = { param($path, $required, $commit) if ($path -and $required.Count -gt 0 -and $commit.Length -eq 40) { [pscustomobject]@{ IsValid = $true; Errors = @(); Passed = 2; Failed = 0; Skipped = 0 } } else { throw 'Python report validator inputs are incomplete.' } }

        $stage = Invoke-PythonQualityStage -RepositoryRoot (Split-Path -Parent $PSScriptRoot) -PythonPaths @('scripts/ParseFormats.py') -Commit ('a' * 40) -PythonReportPath (Join-Path $TestDrive 'coverage.json') -PythonTestReportPath (Join-Path $TestDrive 'tests.json') -RuntimeResolver $runtime -ProcessInvoker $process -TestReportValidator $validTests

        $stage.TestsPassed | Should -BeFalse
        $stage.TestValidation.IsValid | Should -BeTrue
        $stage.CoverageValidation.Errors | Should -Contain 'Python coverage was not run.'
    }

    It 'fails the Python stage when the test report is invalid despite a successful process exit' {
        $runtime = { param($configured) if (-not [string]::IsNullOrWhiteSpace($configured)) { throw 'The fake runtime expects the default interpreter selection.' }; [pscustomobject]@{ IsAvailable = $true; Command = 'python'; Prefix = @(); Error = $null } }
        $process = {
            param($command, $arguments)
            if ($command -cne 'python') { throw 'Unexpected Python executable.' }
            if ($arguments -contains '--version') { return [pscustomobject]@{ Output = @('Coverage.py, version 7.18.0'); ExitCode = 0 } }
            if ($arguments -contains 'erase') { return [pscustomobject]@{ Output = @(); ExitCode = 0 } }
            if ($arguments -contains 'run') { return [pscustomobject]@{ Output = @(); ExitCode = 0 } }
            throw 'Coverage reporting must not run when the test report is invalid.'
        }
        $invalidTests = {
            param($path, $required, $commit)
            if ([string]::IsNullOrWhiteSpace($path) -or $required.Count -eq 0 -or $commit.Length -ne 40) { throw 'Python report validator inputs are incomplete.' }
            [pscustomobject]@{ IsValid = $false; Errors = @('required test missing'); Passed = 1; Failed = 0; Skipped = 0 }
        }

        $stage = Invoke-PythonQualityStage -RepositoryRoot (Split-Path -Parent $PSScriptRoot) -PythonPaths @('scripts/ParseFormats.py') -Commit ('c' * 40) -PythonReportPath (Join-Path $TestDrive 'coverage.json') -PythonTestReportPath (Join-Path $TestDrive 'tests.json') -RuntimeResolver $runtime -ProcessInvoker $process -TestReportValidator $invalidTests

        $stage.TestsPassed | Should -BeFalse
        $stage.TestValidation.IsValid | Should -BeFalse
        $stage.TestValidation.Errors | Should -Contain 'required test missing'
        $stage.CoverageValidation.Errors | Should -Contain 'Python coverage was not run.'
    }

    It 'fails the Python stage when the default test report validator finds no report' {
        $runtime = { param($configured) if (-not [string]::IsNullOrWhiteSpace($configured)) { throw 'The fake runtime expects the default interpreter selection.' }; [pscustomobject]@{ IsAvailable = $true; Command = 'python'; Prefix = @(); Error = $null } }
        $process = {
            param($command, $arguments)
            if ($command -cne 'python') { throw 'Unexpected Python executable.' }
            if ($arguments -contains '--version') { return [pscustomobject]@{ Output = @('Coverage.py, version 7.18.0'); ExitCode = 0 } }
            if ($arguments -contains 'erase') { return [pscustomobject]@{ Output = @(); ExitCode = 0 } }
            if ($arguments -contains 'run') { return [pscustomobject]@{ Output = @(); ExitCode = 0 } }
            throw 'Coverage JSON must not be requested when the default test report is missing.'
        }
        $reportPath = Join-Path $TestDrive 'missing-python-tests.json'

        $stage = Invoke-PythonQualityStage -RepositoryRoot (Split-Path -Parent $PSScriptRoot) -PythonPaths @('scripts/ParseFormats.py') -Commit ('e' * 40) -PythonReportPath (Join-Path $TestDrive 'coverage.json') -PythonTestReportPath $reportPath -RuntimeResolver $runtime -ProcessInvoker $process

        $stage.TestsPassed | Should -BeFalse
        $stage.TestValidation.IsValid | Should -BeFalse
        $stage.TestValidation.Errors | Should -Contain 'Python test report is missing.'
        $stage.CoverageValidation.Errors | Should -Contain 'Python coverage was not run.'
    }

    It 'fails the Python coverage stage when the default validator finds no generated JSON report' {
        $runtime = { param($configured) if (-not [string]::IsNullOrWhiteSpace($configured)) { throw 'The fake runtime expects the default interpreter selection.' }; [pscustomobject]@{ IsAvailable = $true; Command = 'python'; Prefix = @(); Error = $null } }
        $process = {
            param($command, $arguments)
            if ($command -cne 'python') { throw 'Unexpected Python executable.' }
            if ($arguments -contains '--version') { return [pscustomobject]@{ Output = @('Coverage.py, version 7.18.0'); ExitCode = 0 } }
            return [pscustomobject]@{ Output = @(); ExitCode = 0 }
        }
        $validTests = { param($path, $required, $commit) if ($path -and $required.Count -gt 0 -and $commit.Length -eq 40) { [pscustomobject]@{ IsValid = $true; Errors = @(); Passed = 2; Failed = 0; Skipped = 0 } } else { throw 'Python report validator inputs are incomplete.' } }
        $reportPath = Join-Path $TestDrive 'missing-python-coverage.json'

        $stage = Invoke-PythonQualityStage -RepositoryRoot (Split-Path -Parent $PSScriptRoot) -PythonPaths @('scripts/ParseFormats.py') -Commit ('f' * 40) -PythonReportPath $reportPath -PythonTestReportPath (Join-Path $TestDrive 'python-tests.json') -RuntimeResolver $runtime -ProcessInvoker $process -TestReportValidator $validTests

        $stage.TestsPassed | Should -BeTrue
        $stage.TestValidation.IsValid | Should -BeTrue
        $stage.CoverageValidation.IsValid | Should -BeFalse
        $stage.CoverageValidation.Errors | Should -Contain 'Python coverage report is missing or expected target set is empty.'
    }

    It 'fails the Python stage when the coverage command cannot write its report' {
        $runtime = { param($configured) if (-not [string]::IsNullOrWhiteSpace($configured)) { throw 'The fake runtime expects the default interpreter selection.' }; [pscustomobject]@{ IsAvailable = $true; Command = 'python'; Prefix = @(); Error = $null } }
        $process = {
            param($command, $arguments)
            if ($command -cne 'python') { throw 'Unexpected Python executable.' }
            if ($arguments -contains '--version') { return [pscustomobject]@{ Output = @('Coverage.py, version 7.18.0'); ExitCode = 0 } }
            if ($arguments -contains 'erase') { return [pscustomobject]@{ Output = @(); ExitCode = 0 } }
            if ($arguments -contains 'run') { return [pscustomobject]@{ Output = @(); ExitCode = 0 } }
            return [pscustomobject]@{ Output = @(); ExitCode = 1 }
        }
        $validTests = { param($path, $required, $commit) if ($path -and $required.Count -gt 0 -and $commit.Length -eq 40) { [pscustomobject]@{ IsValid = $true; Errors = @(); Passed = 2; Failed = 0; Skipped = 0 } } else { throw 'Python report validator inputs are incomplete.' } }

        $stage = Invoke-PythonQualityStage -RepositoryRoot (Split-Path -Parent $PSScriptRoot) -PythonPaths @('scripts/ParseFormats.py') -Commit ('a' * 40) -PythonReportPath (Join-Path $TestDrive 'coverage.json') -PythonTestReportPath (Join-Path $TestDrive 'tests.json') -RuntimeResolver $runtime -ProcessInvoker $process -TestReportValidator $validTests

        $stage.TestsPassed | Should -BeTrue
        $stage.CoverageValidation.IsValid | Should -BeFalse
        $stage.CoverageValidation.Errors | Should -Contain 'coverage.py could not write its JSON report.'
    }
}
