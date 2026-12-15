Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot 'ParserRuntime.psm1') -Force
Import-Module (Join-Path $PSScriptRoot 'QualityGate.psm1') -Force

function New-QualityEvidenceDirectory {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Low')]
    param([string]$BaseDirectory = $env:MYCODEXAGENT_EVIDENCE_DIR)

    if ([string]::IsNullOrWhiteSpace($BaseDirectory)) {
        $BaseDirectory = Join-Path ([IO.Path]::GetTempPath()) 'MyCodexAgent-quality-evidence'
    }

    $basePath = [IO.Path]::GetFullPath($BaseDirectory)
    $null = New-Item -ItemType Directory -Path $basePath -Force
    $runPath = Join-Path $basePath ([guid]::NewGuid().ToString('N'))
    if (-not $PSCmdlet.ShouldProcess($runPath, 'Create isolated quality evidence directory')) {
        throw 'Creation of the isolated evidence directory was not approved.'
    }
    $null = New-Item -ItemType Directory -Path $runPath -ErrorAction Stop
    return Assert-QualityEvidenceDirectory -Path $runPath
}

function Assert-QualityEvidenceDirectory {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)

    $fullPath = [IO.Path]::GetFullPath($Path)
    if (-not (Test-Path -LiteralPath $fullPath -PathType Container)) {
        throw 'The isolated evidence directory does not exist.'
    }

    $currentPath = $fullPath
    while (-not [string]::IsNullOrWhiteSpace($currentPath)) {
        if (Test-Path -LiteralPath $currentPath) {
            $attributes = [IO.File]::GetAttributes($currentPath)
            if (($attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
                throw 'The isolated evidence directory has a reparse-point path component.'
            }
        }
        $parentPath = [IO.Directory]::GetParent($currentPath)
        if ($null -eq $parentPath) { break }
        $currentPath = $parentPath.FullName
    }

    return $fullPath
}

function Get-TemplateEvidenceReportPath {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$EvidenceDirectory)

    $isolatedRoot = Assert-QualityEvidenceDirectory -Path $EvidenceDirectory
    $reportPath = [IO.Path]::GetFullPath((Join-Path $isolatedRoot 'template-evidence.json'))
    return Assert-QualityEvidenceChildPath -DirectoryPath $isolatedRoot -CandidatePath $reportPath
}

function Assert-QualityEvidenceChildPath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$DirectoryPath,
        [Parameter(Mandatory)][string]$CandidatePath
    )

    $directoryFullPath = [IO.Path]::GetFullPath($DirectoryPath).TrimEnd([IO.Path]::DirectorySeparatorChar)
    $candidateFullPath = [IO.Path]::GetFullPath($CandidatePath)
    if (-not $candidateFullPath.StartsWith(($directoryFullPath + [IO.Path]::DirectorySeparatorChar), [StringComparison]::OrdinalIgnoreCase)) {
        throw 'Template evidence output path escaped its isolated run directory.'
    }
    return $candidateFullPath
}

function Invoke-PesterQualityStage {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ScriptsDirectory,
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$EvidenceDirectory,
        [Parameter(Mandatory)][string[]]$PowerShellPaths,
        [Parameter(Mandatory)][string[]]$PowerShellTargets,
        [scriptblock]$TestInvoker,
        [scriptblock]$PesterCommandResolver,
        [scriptblock]$TestReportValidator,
        [scriptblock]$CoverageReportValidator
    )

    $configuration = New-PesterConfiguration
    $configuration.Run.Path = Join-Path $ScriptsDirectory '..\tests'
    $configuration.Run.Exit = $false
    $configuration.Run.PassThru = $true
    $configuration.Output.Verbosity = 'Detailed'
    $configuration.CodeCoverage.Enabled = $true
    $configuration.CodeCoverage.Path = $PowerShellTargets
    $configuration.CodeCoverage.CoveragePercentTarget = 0
    $coveragePath = Join-Path $EvidenceDirectory 'powershell-coverage.xml'
    $configuration.CodeCoverage.OutputPath = $coveragePath
    $configuration.TestResult.Enabled = $true
    $testResultPath = Join-Path $EvidenceDirectory 'pester-results.xml'
    $configuration.TestResult.OutputPath = $testResultPath
    $configuration.TestResult.OutputFormat = 'NUnitXml'

    $pesterCommand = if ($PesterCommandResolver) { & $PesterCommandResolver } else { Get-Command -Name Invoke-Pester -ErrorAction Stop }
    if ($null -eq $pesterCommand) { throw 'The installed Pester command could not be resolved.' }
    if ($TestInvoker) {
        $result = & $TestInvoker $configuration
    }
    else {
        $result = & $pesterCommand -Configuration $configuration
    }

    $requiredTestsPath = Join-Path $RepositoryRoot 'docs/verification/requiredPesterTests.txt'
    if ($TestReportValidator) {
        $testValidation = & $TestReportValidator $testResultPath $requiredTestsPath $RepositoryRoot
    }
    else {
        $testValidation = Get-PesterReportValidation -ReportPath $testResultPath -RequiredTestsPath $requiredTestsPath -RepositoryRoot $RepositoryRoot
    }
    if ($CoverageReportValidator) {
        $coverageValidation = & $CoverageReportValidator $coveragePath $PowerShellPaths $RepositoryRoot
    }
    else {
        $coverageValidation = Get-CoverageReportValidation -ReportPath $coveragePath -ExpectedFiles $PowerShellPaths -RepositoryRoot $RepositoryRoot
    }

    return [pscustomobject]@{ Result = $result; TestValidation = $testValidation; CoverageValidation = $coverageValidation; TestResultPath = $testResultPath; CoveragePath = $coveragePath }
}

function Invoke-RunnerProcess {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Command, [string[]]$Arguments = @())

    $output = @(& $Command @Arguments 2>&1)
    return [pscustomobject]@{ Output = $output; ExitCode = $LASTEXITCODE }
}

function Get-QualityRepositoryState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [scriptblock]$ProcessInvoker
    )

    $invokeProcess = if ($ProcessInvoker) { $ProcessInvoker } else { { param($command, $arguments) Invoke-RunnerProcess -Command $command -Arguments $arguments } }
    $commitResult = & $invokeProcess 'git' @('-C', $RepositoryRoot, 'rev-parse', 'HEAD')
    if ($commitResult.ExitCode -ne 0 -or @($commitResult.Output).Count -ne 1 -or ([string]$commitResult.Output[0]) -notmatch '^[0-9a-fA-F]{40}$') {
        return [pscustomobject]@{ IsClean = $false; Commit = $null; ChangedPaths = @(); Errors = @('Unable to identify the exact repository HEAD.') }
    }

    $statusResult = & $invokeProcess 'git' @('-C', $RepositoryRoot, 'status', '--porcelain=v1', '--untracked-files=all')
    $changedPaths = @($statusResult.Output | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
    $errors = [Collections.Generic.List[string]]::new()
    if ($statusResult.ExitCode -ne 0) { $errors.Add('Unable to verify the repository worktree status.') }
    if ($changedPaths.Count -gt 0) { $errors.Add('Quality evidence requires a clean worktree at the recorded HEAD.') }
    return [pscustomobject]@{ IsClean = $statusResult.ExitCode -eq 0 -and $changedPaths.Count -eq 0; Commit = ([string]$commitResult.Output[0]).Trim(); ChangedPaths = $changedPaths; Errors = @($errors) }
}

function Invoke-PythonQualityStage {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string[]]$PythonPaths,
        [Parameter(Mandatory)][string]$Commit,
        [Parameter(Mandatory)][string]$PythonReportPath,
        [Parameter(Mandatory)][string]$PythonTestReportPath,
        [scriptblock]$RuntimeResolver,
        [scriptblock]$ProcessInvoker,
        [scriptblock]$TestReportValidator,
        [scriptblock]$CoverageReportValidator
    )

    $runtime = if ($RuntimeResolver) { & $RuntimeResolver $env:MYCODEXAGENT_PYTHON } else { Resolve-ParserRuntime -PythonExecutable $env:MYCODEXAGENT_PYTHON }
    $testValidation = [pscustomobject]@{ IsValid = $false; Errors = @('Python test report was not validated.'); Passed = 0; Failed = 0; Skipped = 0 }
    $coverageValidation = [pscustomobject]@{ IsValid = $false; Errors = @('Python coverage was not run.'); Metrics = @() }
    $testsPassed = $false

    if (-not $runtime.IsAvailable) {
        $coverageValidation = [pscustomobject]@{ IsValid = $false; Errors = @($runtime.Error); Metrics = @() }
    }
    else {
        $prefix = @($runtime.Prefix)
        $invokeProcess = if ($ProcessInvoker) { $ProcessInvoker } else { { param($command, $arguments) Invoke-RunnerProcess -Command $command -Arguments $arguments } }
        $versionResult = & $invokeProcess $runtime.Command (@($prefix) + @('-m', 'coverage', '--version'))
        $coverageVersion = $versionResult.Output -join ' '
        if ($versionResult.ExitCode -ne 0 -or $coverageVersion -notmatch '(?i)coverage(?:\.py)?, version 7\.18\.0(?:\s|$)') {
            $coverageValidation = [pscustomobject]@{ IsValid = $false; Errors = @('coverage.py 7.18.0 is required in the selected Python environment.'); Metrics = @() }
        }
        else {
            $eraseResult = & $invokeProcess $runtime.Command (@($prefix) + @('-m', 'coverage', 'erase'))
            if ($eraseResult.ExitCode -eq 0) {
                $runnerPath = Join-Path $RepositoryRoot 'tests/python/run_tests.py'
                $sourceDirectories = @($PythonPaths | ForEach-Object { Split-Path -Parent (Join-Path $RepositoryRoot $_) } | Sort-Object -Unique)
                $runArguments = @($prefix) + @('-m', 'coverage', 'run', '--branch', "--source=$($sourceDirectories -join ',')", $runnerPath, '--report', $PythonTestReportPath)
                $testResult = & $invokeProcess $runtime.Command $runArguments
                $requiredPythonTests = @(Get-Content -LiteralPath (Join-Path $RepositoryRoot 'docs/verification/requiredPythonTests.txt') | Where-Object { $_ -and -not $_.StartsWith('#') })
                if ($TestReportValidator) {
                    $testValidation = & $TestReportValidator $PythonTestReportPath $requiredPythonTests $Commit
                }
                else {
                    $testValidation = Get-PythonTestReportValidation -ReportPath $PythonTestReportPath -RequiredTests $requiredPythonTests -ExpectedCommit $Commit
                }
                $testsPassed = $testResult.ExitCode -eq 0 -and $testValidation.IsValid
                if ($testsPassed) {
                    $coverageArguments = @($prefix) + @('-m', 'coverage', 'json', '--pretty-print', '-o', $PythonReportPath)
                    $coverageResult = & $invokeProcess $runtime.Command $coverageArguments
                    if ($coverageResult.ExitCode -eq 0) {
                        if ($CoverageReportValidator) {
                            $coverageValidation = & $CoverageReportValidator $PythonReportPath $PythonPaths $RepositoryRoot
                        }
                        else {
                            $coverageValidation = Get-PythonCoverageReportValidation -ReportPath $PythonReportPath -ExpectedFiles $PythonPaths -RepositoryRoot $RepositoryRoot -RequiredVersion '7.18.0'
                        }
                    }
                    else {
                        $coverageValidation = [pscustomobject]@{ IsValid = $false; Errors = @('coverage.py could not write its JSON report.'); Metrics = @() }
                    }
                }
            }
            else {
                $coverageValidation = [pscustomobject]@{ IsValid = $false; Errors = @('coverage.py could not erase stale measurement data.'); Metrics = @() }
            }
        }
    }

    return [pscustomobject]@{ TestValidation = $testValidation; CoverageValidation = $coverageValidation; TestsPassed = $testsPassed }
}

function Invoke-RepositoryTestRunner {
    [CmdletBinding()]
    param(
        [string]$ScriptsDirectory = $PSScriptRoot,
        [scriptblock]$Preflight,
        [scriptblock]$PesterStage,
        [scriptblock]$PesterStageResolver,
        [scriptblock]$PesterModuleResolver,
        [scriptblock]$PythonStage,
        [scriptblock]$EvidenceStage
    )

    $ErrorActionPreference = 'Stop'
    $repositoryRoot = Split-Path -Parent $ScriptsDirectory
    $evidenceDirectory = New-QualityEvidenceDirectory -Confirm:$false
    if ($Preflight) {
        $commit = (git -C $repositoryRoot rev-parse HEAD).Trim()
    }
    else {
        $repositoryState = Get-QualityRepositoryState -RepositoryRoot $repositoryRoot
        if (-not $repositoryState.IsClean) {
            $repositoryState.Errors | ForEach-Object { [Console]::Error.WriteLine($_) }
            return 1
        }
        $commit = $repositoryState.Commit
    }
    $runAttempt = if ($env:GITHUB_RUN_ATTEMPT) { $env:GITHUB_RUN_ATTEMPT } else { '1' }
    $runId = if ($env:GITHUB_RUN_ID) { "$($env:GITHUB_RUN_ID)-$runAttempt" } else { [guid]::NewGuid().ToString('N') }
    $templateInventoryPath = Join-Path $repositoryRoot 'docs/verification/templateInventory.csv'
    $templateRows = @(Import-Csv -LiteralPath $templateInventoryPath)
    $templateEvidencePath = Get-TemplateEvidenceReportPath -EvidenceDirectory $evidenceDirectory

    if ($Preflight) {
        $preflightResult = & $Preflight $repositoryRoot $commit $runId $evidenceDirectory $templateEvidencePath
    }
    else {
        if ($PesterModuleResolver) {
            $pester = & $PesterModuleResolver
        }
        else {
            $pester = Get-Module Pester -ListAvailable | Where-Object Version -ge ([version]'6.3.0') | Sort-Object Version -Descending | Select-Object -First 1
        }
        if (-not $pester) {
            throw 'Pester 6.3.0 or later is required. Install only in an approved isolated environment.'
        }
        Import-Module Pester -MinimumVersion 6.3.0 -ErrorAction Stop
        $codeInventory = Get-CodeInventoryValidation -RepositoryRoot $repositoryRoot
        $templateInventory = Get-TemplateInventoryValidation -RepositoryRoot $repositoryRoot
        if (-not $codeInventory.IsValid -or -not $templateInventory.IsValid) {
            @($codeInventory.Errors) + @($templateInventory.Errors) | ForEach-Object { [Console]::Error.WriteLine($_) }
            return 1
        }

        $inventoryPath = Join-Path $repositoryRoot 'docs/verification/codeInventory.csv'
        $inventory = @(Import-Csv -LiteralPath $inventoryPath)
        $powerShellPaths = @($inventory | Where-Object { $_.kind -eq 'product-code' -and $_.language -eq 'PowerShell' } | ForEach-Object { $_.path })
        $pythonPaths = @($inventory | Where-Object { $_.kind -eq 'product-code' -and $_.language -eq 'Python' } | ForEach-Object { $_.path })
        $powerShellTargets = @($powerShellPaths | ForEach-Object { Join-Path $repositoryRoot $_ })
        if ($powerShellTargets.Count -eq 0 -or $pythonPaths.Count -eq 0) {
            throw 'Language-specific product-code coverage targets are missing.'
        }

        $templateEvidence = [pscustomobject]@{ IsValid = $false; Errors = @('Template evidence has not been generated for this execution.'); VerifiedCount = 0 }
        $preflightResult = [pscustomobject]@{
            IsValid = $true
            Errors = @()
            CodeInventory = $codeInventory
            TemplateInventory = $templateInventory
            TemplateRows = $templateRows
            PowerShellPaths = $powerShellPaths
            PowerShellTargets = $powerShellTargets
            PythonPaths = $pythonPaths
            TemplateEvidence = $templateEvidence
        }
    }

    if (-not $preflightResult.IsValid) {
        $preflightResult.Errors | ForEach-Object { [Console]::Error.WriteLine($_) }
        return 1
    }
    $codeInventory = $preflightResult.CodeInventory
    $templateInventory = $preflightResult.TemplateInventory
    $powerShellPaths = @($preflightResult.PowerShellPaths)
    $powerShellTargets = @($preflightResult.PowerShellTargets)
    $pythonPaths = @($preflightResult.PythonPaths)
    $templateEvidence = $preflightResult.TemplateEvidence

    $pesterStageCommand = if ($PesterStageResolver) { & $PesterStageResolver } else { Get-Command -Name Invoke-PesterQualityStage -ErrorAction Stop }
    if ($null -eq $pesterStageCommand) { throw 'The Pester quality stage could not be resolved.' }
    if ($PesterStage) {
        $pesterResult = & $PesterStage $ScriptsDirectory $repositoryRoot $evidenceDirectory $powerShellPaths $powerShellTargets
        $result = $pesterResult.Result
        $testValidation = $pesterResult.TestValidation
        $coverageValidation = $pesterResult.CoverageValidation
        $testResultPath = $pesterResult.TestResultPath
        $coveragePath = $pesterResult.CoveragePath
    }
    else {
        $pesterResult = & $pesterStageCommand -ScriptsDirectory $ScriptsDirectory -RepositoryRoot $repositoryRoot -EvidenceDirectory $evidenceDirectory -PowerShellPaths $powerShellPaths -PowerShellTargets $powerShellTargets
        $result = $pesterResult.Result
        $testValidation = $pesterResult.TestValidation
        $coverageValidation = $pesterResult.CoverageValidation
        $testResultPath = $pesterResult.TestResultPath
        $coveragePath = $pesterResult.CoveragePath
    }
    $pythonReportPath = Join-Path $evidenceDirectory 'python-coverage.json'
    $pythonTestReportPath = Join-Path $evidenceDirectory 'python-tests.json'
    if ($PythonStage) {
        $pythonResult = & $PythonStage $repositoryRoot $evidenceDirectory $pythonPaths $commit $pythonReportPath $pythonTestReportPath
        $pythonTestValidation = $pythonResult.TestValidation
        $pythonCoverageValidation = $pythonResult.CoverageValidation
        $pythonTestsPassed = $pythonResult.TestsPassed
    }
    else {
        $pythonResult = Invoke-PythonQualityStage -RepositoryRoot $repositoryRoot -PythonPaths $pythonPaths -Commit $commit -PythonReportPath $pythonReportPath -PythonTestReportPath $pythonTestReportPath
        $pythonTestValidation = $pythonResult.TestValidation
        $pythonCoverageValidation = $pythonResult.CoverageValidation
        $pythonTestsPassed = $pythonResult.TestsPassed
    }

    if ($EvidenceStage) {
        $templateEvidence = & $EvidenceStage $templateEvidencePath $preflightResult $commit $runId $evidenceDirectory
    }
    elseif (-not $Preflight) {
        try {
            Import-Module (Join-Path $PSScriptRoot 'TemplateConsumerEvidence.psm1') -Force -ErrorAction Stop
            $generatedEvidence = Invoke-TemplateConsumerEvidence -RepositoryRoot $repositoryRoot -EvidenceDirectory $evidenceDirectory -ExpectedCommit $commit -ExpectedRunId $runId -ExpectedPaths @($templateRows.path)
            $mergedReport = $generatedEvidence.Report
            if ($env:MYCODEXAGENT_IGNORE_ARTIFACT_DIR) {
                Import-Module (Join-Path $PSScriptRoot 'TemplateIgnoreArtifact.psm1') -Force -ErrorAction Stop
                $mergedReport = Merge-TemplateIgnoreEvidence -Report $mergedReport -ArtifactDirectory $env:MYCODEXAGENT_IGNORE_ARTIFACT_DIR -EvidenceDirectory $evidenceDirectory -ExpectedCommit $commit -RunId $env:GITHUB_RUN_ID -RunAttempt ([int]$env:GITHUB_RUN_ATTEMPT) -ContractPath (Join-Path $repositoryRoot 'docs/verification/templateVerificationContracts.csv')
            }
            if ($env:MYCODEXAGENT_COMPILED_ARTIFACT_DIR) {
                Import-Module (Join-Path $PSScriptRoot 'CompiledTemplateArtifact.psm1') -Force -ErrorAction Stop
                $mergedReport = Merge-CompiledTemplateEvidence -Report $mergedReport -ArtifactRoot $env:MYCODEXAGENT_COMPILED_ARTIFACT_DIR -EvidenceDirectory $evidenceDirectory -ExpectedCommit $commit -RunId $env:GITHUB_RUN_ID -RunAttempt ([int]$env:GITHUB_RUN_ATTEMPT) -ContractPath (Join-Path $repositoryRoot 'docs/verification/templateVerificationContracts.csv')
            }
            if ($env:MYCODEXAGENT_INTERPRETED_ARTIFACT_DIR) {
                Import-Module (Join-Path $PSScriptRoot 'InterpretedTemplateArtifact.psm1') -Force -ErrorAction Stop
                $mergedReport = Merge-InterpretedTemplateEvidence -Report $mergedReport -ArtifactRoot $env:MYCODEXAGENT_INTERPRETED_ARTIFACT_DIR -EvidenceDirectory $evidenceDirectory -ExpectedCommit $commit -RunId $env:GITHUB_RUN_ID -RunAttempt ([int]$env:GITHUB_RUN_ATTEMPT) -ContractPath (Join-Path $repositoryRoot 'docs/verification/templateVerificationContracts.csv')
            }
            if ($env:MYCODEXAGENT_WEB_ARTIFACT_PATH) {
                Import-Module (Join-Path $PSScriptRoot 'WebTemplateVerification.psm1') -Force -ErrorAction Stop
                $mergedReport = Merge-WebTemplateEvidence -Report $mergedReport -ReportPath $env:MYCODEXAGENT_WEB_ARTIFACT_PATH -RepositoryRoot $repositoryRoot -EvidenceDirectory $evidenceDirectory -ExpectedCommit $commit -ExpectedRunId $runId -ArtifactRunId "$($env:GITHUB_RUN_ID)-$($env:GITHUB_RUN_ATTEMPT)"
            }
            [IO.File]::WriteAllText($templateEvidencePath, (ConvertTo-Json -InputObject $mergedReport -Depth 14), [Text.UTF8Encoding]::new($false))
            foreach ($failure in $mergedReport.failures) {
                [Console]::Error.WriteLine("Template consumer not verified: $($failure.Path)")
            }
        }
        catch {
            [Console]::Error.WriteLine("Template consumer evidence generation failed: $($_.Exception.Message)")
        }
        $templateEvidence = Get-TemplateEvidenceValidation -ReportPath $templateEvidencePath -ExpectedPaths @($templateRows.path) -ExpectedCommit $commit -ContractPath (Join-Path $repositoryRoot 'docs/verification/templateVerificationContracts.csv') -EvidenceRoot $evidenceDirectory -ExpectedRunId $runId
    }
    else {
        $templateEvidence = Get-TemplateEvidenceValidation -ReportPath $templateEvidencePath -ExpectedPaths @($templateRows.path) -ExpectedCommit $commit -ContractPath (Join-Path $repositoryRoot 'docs/verification/templateVerificationContracts.csv') -EvidenceRoot $evidenceDirectory -ExpectedRunId $runId
    }

    $gateFailed = $result.FailedCount -gt 0 -or -not $testValidation.IsValid -or -not $coverageValidation.IsValid -or -not $codeInventory.IsValid -or -not $templateInventory.IsValid -or -not $templateEvidence.IsValid -or -not $pythonTestValidation.IsValid -or -not $pythonCoverageValidation.IsValid -or -not $pythonTestsPassed
    foreach ($validation in @($testValidation, $pythonTestValidation, $coverageValidation, $pythonCoverageValidation, $codeInventory, $templateInventory, $templateEvidence)) {
        if (-not $validation.IsValid) {
            $validation.Errors | ForEach-Object { [Console]::Error.WriteLine($_) }
        }
    }
    if (-not $pythonTestsPassed) {
        [Console]::Error.WriteLine('Required Python tests failed, were not run, or produced no passing result.')
    }
    $coverageValidation.Metrics + $pythonCoverageValidation.Metrics | ForEach-Object {
        [Console]::Out.WriteLine(("Coverage {0} {1}: {2}/{3} ({4:N4}%)" -f $_.File, $_.Metric, $_.Covered, $_.Total, $_.Percent))
    }

    [Console]::Out.WriteLine("EvidenceDirectory: $evidenceDirectory")
    [Console]::Out.WriteLine("EvidenceRunId: $runId")
    [Console]::Out.WriteLine("PesterResult: $testResultPath")
    [Console]::Out.WriteLine("PowerShellCoverage: $coveragePath")
    [Console]::Out.WriteLine("PythonTestResult: $pythonTestReportPath")
    [Console]::Out.WriteLine("PythonCoverage: $pythonReportPath")
    [Console]::Out.WriteLine("TemplateEvidence: $templateEvidencePath")
    if ($gateFailed) {
        return 1
    }
    return 0
}

Export-ModuleMember -Function Assert-QualityEvidenceDirectory, Get-TemplateEvidenceReportPath, New-QualityEvidenceDirectory, Get-QualityRepositoryState, Invoke-RepositoryTestRunner, Invoke-PesterQualityStage, Invoke-PythonQualityStage, Invoke-RunnerProcess
