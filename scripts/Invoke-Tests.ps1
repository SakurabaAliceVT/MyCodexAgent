[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$pester = Get-Module Pester -ListAvailable | Where-Object Version -ge ([version]'6.3.0') | Sort-Object Version -Descending | Select-Object -First 1
if (-not $pester) { throw 'Pester 6.3.0 or later is required. Install only in an approved isolated environment.' }
Import-Module Pester -MinimumVersion 6.3.0 -ErrorAction Stop
Import-Module (Join-Path $PSScriptRoot 'QualityGate.psm1') -Force

$repositoryRoot = Split-Path -Parent $PSScriptRoot
$codeInventory = Get-CodeInventoryValidation -RepositoryRoot $repositoryRoot
$templateInventory = Get-TemplateInventoryValidation -RepositoryRoot $repositoryRoot
if (-not $codeInventory.IsValid -or -not $templateInventory.IsValid) {
    @($codeInventory.Errors) + @($templateInventory.Errors) | ForEach-Object { Write-Error $_ }
    exit 1
}
$inventory = @(Import-Csv -LiteralPath (Join-Path $repositoryRoot 'docs/verification/codeInventory.csv'))
$powerShellPaths = @($inventory | Where-Object { $_.kind -eq 'product-code' -and $_.language -eq 'PowerShell' } | ForEach-Object { $_.path })
$pythonPaths = @($inventory | Where-Object { $_.kind -eq 'product-code' -and $_.language -eq 'Python' } | ForEach-Object { $_.path })
$powerShellTargets = @($powerShellPaths | ForEach-Object { Join-Path $repositoryRoot $_ })
if ($powerShellTargets.Count -eq 0 -or $pythonPaths.Count -eq 0) { throw 'Language-specific product-code coverage targets are missing.' }
$templateRows = @(Import-Csv -LiteralPath (Join-Path $repositoryRoot 'docs/verification/templateInventory.csv'))
$templateEvidencePath = if ($env:MYCODEXAGENT_TEMPLATE_EVIDENCE) { $env:MYCODEXAGENT_TEMPLATE_EVIDENCE } else { Join-Path ([IO.Path]::GetTempPath()) 'MyCodexAgent-template-evidence.json' }
$templateEvidence = Get-TemplateEvidenceValidation -ReportPath $templateEvidencePath -ExpectedPaths @($templateRows.path) -ExpectedCommit (git -C $repositoryRoot rev-parse HEAD).Trim()

$configuration = New-PesterConfiguration
$configuration.Run.Path = Join-Path $PSScriptRoot '..\tests'
$configuration.Run.Exit = $false
$configuration.Run.PassThru = $true
$configuration.Output.Verbosity = 'Detailed'
$configuration.CodeCoverage.Enabled = $true
$configuration.CodeCoverage.Path = $powerShellTargets
$configuration.CodeCoverage.CoveragePercentTarget = 0
$coveragePath = Join-Path ([IO.Path]::GetTempPath()) ("MyCodexAgent-Coverage-" + [guid]::NewGuid().ToString('N') + '.xml')
$configuration.CodeCoverage.OutputPath = $coveragePath
$configuration.TestResult.Enabled = $true
$testResultPath = Join-Path ([IO.Path]::GetTempPath()) ("MyCodexAgent-Pester-" + [guid]::NewGuid().ToString('N') + '.xml')
$configuration.TestResult.OutputPath = $testResultPath
$configuration.TestResult.OutputFormat = 'NUnitXml'

$result = Invoke-Pester -Configuration $configuration
$requiredTestsPath = Join-Path $repositoryRoot 'docs/verification/requiredPesterTests.txt'
$testValidation = Get-PesterReportValidation -ReportPath $testResultPath -RequiredTestsPath $requiredTestsPath -RepositoryRoot $repositoryRoot
$coverageValidation = Get-CoverageReportValidation -ReportPath $coveragePath -ExpectedFiles $powerShellPaths -RepositoryRoot $repositoryRoot
$pythonRuntime = Resolve-ParserRuntime -PythonExecutable $env:MYCODEXAGENT_PYTHON
$pythonReportPath = Join-Path ([IO.Path]::GetTempPath()) ("MyCodexAgent-PythonCoverage-" + [guid]::NewGuid().ToString('N') + '.json')
$pythonTestReportPath = Join-Path ([IO.Path]::GetTempPath()) ("MyCodexAgent-PythonTests-" + [guid]::NewGuid().ToString('N') + '.json')
$pythonTestValidation = [pscustomobject]@{ IsValid = $false; Errors = @('Python test report was not validated.'); Passed = 0; Failed = 0; Skipped = 0 }
$pythonCoverageValidation = [pscustomobject]@{ IsValid = $false; Errors = @('Python coverage was not run.'); Metrics = @() }
$pythonTestsPassed = $false
if (-not $pythonRuntime.IsAvailable) {
    $pythonCoverageValidation = [pscustomobject]@{ IsValid = $false; Errors = @($pythonRuntime.Error); Metrics = @() }
} else {
    $pythonPrefix = @($pythonRuntime.Prefix)
    $coverageVersion = @(& $pythonRuntime.Command @pythonPrefix -m coverage --version 2>&1) -join ' '
    if ($LASTEXITCODE -ne 0 -or $coverageVersion -notmatch '(?i)coverage(?:\.py)?, version 7\.18\.0(?:\s|$)') {
        $pythonCoverageValidation = [pscustomobject]@{ IsValid = $false; Errors = @('coverage.py 7.18.0 is required in the selected Python environment.'); Metrics = @() }
    } else {
        & $pythonRuntime.Command @pythonPrefix -m coverage erase
        if ($LASTEXITCODE -eq 0) {
            & $pythonRuntime.Command @pythonPrefix -m coverage run --branch --source=ParseFormats (Join-Path $repositoryRoot 'tests/python/run_tests.py') --report $pythonTestReportPath
            $pythonProcessPassed = $LASTEXITCODE -eq 0
            $requiredPythonTests = @(Get-Content -LiteralPath (Join-Path $repositoryRoot 'docs/verification/requiredPythonTests.txt') | Where-Object { $_ -and -not $_.StartsWith('#') })
            $pythonTestValidation = Get-PythonTestReportValidation -ReportPath $pythonTestReportPath -RequiredTests $requiredPythonTests -ExpectedCommit (git -C $repositoryRoot rev-parse HEAD).Trim()
            $pythonTestsPassed = $pythonProcessPassed -and $pythonTestValidation.IsValid
            if ($pythonTestsPassed) {
                & $pythonRuntime.Command @pythonPrefix -m coverage json --pretty-print -o $pythonReportPath
                if ($LASTEXITCODE -eq 0) {
                    $pythonCoverageValidation = Get-PythonCoverageReportValidation -ReportPath $pythonReportPath -ExpectedFiles $pythonPaths -RepositoryRoot $repositoryRoot -RequiredVersion '7.18.0'
                }
            }
        }
    }
}
$gateFailed = $result.FailedCount -gt 0 -or -not $testValidation.IsValid -or -not $coverageValidation.IsValid -or -not $codeInventory.IsValid -or -not $templateInventory.IsValid -or -not $templateEvidence.IsValid -or -not $pythonTestValidation.IsValid -or -not $pythonCoverageValidation.IsValid -or -not $pythonTestsPassed
if (-not $testValidation.IsValid) { $testValidation.Errors | ForEach-Object { [Console]::Error.WriteLine($_) } }
if (-not $pythonTestValidation.IsValid) { $pythonTestValidation.Errors | ForEach-Object { [Console]::Error.WriteLine($_) } }
if (-not $coverageValidation.IsValid) { $coverageValidation.Errors | ForEach-Object { [Console]::Error.WriteLine($_) } }
$pythonCoverageValidation.Errors | ForEach-Object { if (-not $pythonCoverageValidation.IsValid) { [Console]::Error.WriteLine($_) } }
if (-not $pythonTestsPassed) { [Console]::Error.WriteLine('Required Python tests failed, were not run, or produced no passing result.') }
if (-not $codeInventory.IsValid) { $codeInventory.Errors | ForEach-Object { [Console]::Error.WriteLine($_) } }
if (-not $templateInventory.IsValid) { $templateInventory.Errors | ForEach-Object { [Console]::Error.WriteLine($_) } }
$templateEvidence.Errors | ForEach-Object { if (-not $templateEvidence.IsValid) { [Console]::Error.WriteLine($_) } }
$coverageValidation.Metrics | ForEach-Object { Write-Output ("Coverage {0} {1}: {2}/{3} ({4:N4}%)" -f $_.File, $_.Metric, $_.Covered, $_.Total, $_.Percent) }
$pythonCoverageValidation.Metrics | ForEach-Object { Write-Output ("Coverage {0} {1}: {2}/{3} ({4:N4}%)" -f $_.File, $_.Metric, $_.Covered, $_.Total, $_.Percent) }
if ($gateFailed) {
    exit 1
}
