# PowerShell template application sample

This isolated fixture applies `templates/languages/powerShell/PSScriptAnalyzerSettings.psd1` without modifying a user project. The fixture code and tests are verification-only; they are not distributed as a project generator or application template.

Run from the repository root with PowerShell 7 and the already installed Pester 6 / PSScriptAnalyzer modules:

```powershell
$Sample = 'docs/verification/samples/languages/powerShell'
$Configuration = New-PesterConfiguration
$Configuration.Run.Path = Join-Path $Sample 'tests'
$Configuration.Run.PassThru = $true
$Configuration.CodeCoverage.Enabled = $true
$Configuration.CodeCoverage.Path = Join-Path $Sample 'src/Get-NonEmptyLineCount.ps1'
$Result = Invoke-Pester -Configuration $Configuration
if ($Result.FailedCount -gt 0 -or $Result.PassedCount -ne 3 -or $Result.CodeCoverage.CoveragePercent -lt 100) {
    throw 'The PowerShell language-template sample did not pass its tests and coverage check.'
}
Invoke-ScriptAnalyzer -Path (Join-Path $Sample 'src/Get-NonEmptyLineCount.ps1') -Settings (Join-Path $Sample 'PSScriptAnalyzerSettings.psd1') -Severity Warning, Error
```

Expected result: three Pester tests pass, all measurable commands in the sample are covered, and PSScriptAnalyzer reports no warnings or errors. This verifies the sample against local PowerShell/Pester/PSScriptAnalyzer versions only; it does not establish Windows PowerShell 5.1 compatibility or validate every language template.
