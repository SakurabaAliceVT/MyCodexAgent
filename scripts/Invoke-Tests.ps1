[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$pester = Get-Module Pester -ListAvailable | Where-Object Version -ge ([version]'6.3.0') | Sort-Object Version -Descending | Select-Object -First 1
if (-not $pester) { throw 'Pester 6.3.0 or later is required. Install only in an approved isolated environment.' }
Import-Module Pester -MinimumVersion 6.3.0 -ErrorAction Stop
Import-Module (Join-Path $PSScriptRoot 'QualityGate.psm1') -Force

$repositoryRoot = Split-Path -Parent $PSScriptRoot
$codeInventory = Get-CodeInventoryValidation -RepositoryRoot $repositoryRoot
if (-not $codeInventory.IsValid) {
    $codeInventory.Errors | ForEach-Object { Write-Error $_ }
    exit 1
}
$inventory = @(Import-Csv -LiteralPath (Join-Path $repositoryRoot 'docs/verification/codeInventory.csv'))
$coverageTargets = @($inventory | Where-Object { $_.kind -eq 'product-code' -and $_.coverage_status -eq 'measured' } | ForEach-Object { Join-Path $repositoryRoot $_.path })
if ($coverageTargets.Count -eq 0) { throw 'Coverage inventory has no measured product-code targets.' }

$configuration = New-PesterConfiguration
$configuration.Run.Path = Join-Path $PSScriptRoot '..\tests'
$configuration.Run.Exit = $false
$configuration.Run.PassThru = $true
$configuration.Output.Verbosity = 'Detailed'
$configuration.CodeCoverage.Enabled = $true
$configuration.CodeCoverage.Path = $coverageTargets
$configuration.CodeCoverage.CoveragePercentTarget = 0
$coveragePath = Join-Path ([IO.Path]::GetTempPath()) ("MyCodexAgent-Coverage-" + [guid]::NewGuid().ToString('N') + '.xml')
$configuration.CodeCoverage.OutputPath = $coveragePath
$configuration.TestResult.Enabled = $true
$testResultPath = Join-Path ([IO.Path]::GetTempPath()) ("MyCodexAgent-Pester-" + [guid]::NewGuid().ToString('N') + '.xml')
$configuration.TestResult.OutputPath = $testResultPath
$configuration.TestResult.OutputFormat = 'NUnitXml'

$result = Invoke-Pester -Configuration $configuration
$requiredTestsPath = Join-Path $repositoryRoot 'docs/verification/requiredPesterTests.txt'
$testValidation = Get-PesterReportValidation -ReportPath $testResultPath -RequiredTestsPath $requiredTestsPath
$coverageValidation = Get-CoverageReportValidation -ReportPath $coveragePath -ExpectedFiles $coverageTargets
$gateFailed = $result.FailedCount -gt 0 -or -not $testValidation.IsValid -or -not $coverageValidation.IsValid -or -not $codeInventory.IsCoverageComplete
if (-not $testValidation.IsValid) { $testValidation.Errors | ForEach-Object { [Console]::Error.WriteLine($_) } }
if (-not $coverageValidation.IsValid) { $coverageValidation.Errors | ForEach-Object { [Console]::Error.WriteLine($_) } }
if (-not $codeInventory.IsCoverageComplete) { [Console]::Error.WriteLine("Coverage or template application remains pending: " + ($codeInventory.Pending -join ', ')) }
if ($coverageValidation.IsValid) {
    $coverageValidation.Metrics | ForEach-Object { Write-Output ("Coverage {0} {1}: {2}/{3} ({4:N4}%)" -f $_.File, $_.Metric, $_.Covered, $_.Total, $_.Percent) }
}
if ($gateFailed) {
    exit 1
}
