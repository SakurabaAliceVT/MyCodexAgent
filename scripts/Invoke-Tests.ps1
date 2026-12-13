[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$pester = Get-Module Pester -ListAvailable | Where-Object Version -ge ([version]'6.3.0') | Sort-Object Version -Descending | Select-Object -First 1
if (-not $pester) { throw 'Pester 6.3.0 or later is required. Install only in an approved isolated environment.' }
Import-Module Pester -MinimumVersion 6.3.0 -ErrorAction Stop

$configuration = New-PesterConfiguration
$configuration.Run.Path = Join-Path $PSScriptRoot '..\tests'
$configuration.Run.Exit = $false
$configuration.Run.PassThru = $true
$configuration.Output.Verbosity = 'Detailed'
$configuration.CodeCoverage.Enabled = $true
$configuration.CodeCoverage.Path = @(
    (Join-Path $PSScriptRoot 'StateStore.psm1'),
    (Join-Path $PSScriptRoot 'ParserRuntime.psm1'),
    (Join-Path $PSScriptRoot 'Test-Repository.ps1')
)
$configuration.CodeCoverage.CoveragePercentTarget = 100
$configuration.CodeCoverage.OutputPath = Join-Path ([IO.Path]::GetTempPath()) ("MyCodexAgent-Coverage-" + [guid]::NewGuid().ToString('N') + '.xml')
$configuration.TestResult.Enabled = $true
$configuration.TestResult.OutputPath = Join-Path ([IO.Path]::GetTempPath()) ("MyCodexAgent-Pester-" + [guid]::NewGuid().ToString('N') + '.xml')
$configuration.TestResult.OutputFormat = 'NUnitXml'

$result = Invoke-Pester -Configuration $configuration
if ($result.FailedCount -gt 0 -or $result.PassedCount -eq 0 -or $result.CodeCoverage.CoveragePercent -lt 100) {
    exit 1
}
