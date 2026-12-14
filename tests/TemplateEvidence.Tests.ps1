BeforeAll { Import-Module (Join-Path $PSScriptRoot '../scripts/QualityGate.psm1') -Force }

Describe 'Template verification evidence gate' {
    It 'rejects missing, malformed, empty, wrong-commit, incomplete, failed, duplicate, and extra evidence' {
        $commit = 'a' * 40
        $path = Join-Path $TestDrive 'template-evidence.json'
        $expected = @('templates/a.json', 'docs/verification/samples/a/test.ps1')
        (Get-TemplateEvidenceValidation -ReportPath $path -ExpectedPaths $expected -ExpectedCommit $commit).IsValid | Should -BeFalse
        [IO.File]::WriteAllText($path, '{broken')
        (Get-TemplateEvidenceValidation -ReportPath $path -ExpectedPaths $expected -ExpectedCommit $commit).IsValid | Should -BeFalse

        $results = @($expected | ForEach-Object { @{ path = $_; commit = $commit; method = 'consumer'; toolVersion = '1.0'; result = 'pass'; metrics = @{ tests = '1/1' } } })
        $report = @{ schemaVersion = 1; status = 'complete'; commit = $commit; results = $results }
        [IO.File]::WriteAllText($path, ($report | ConvertTo-Json -Depth 10))
        (Get-TemplateEvidenceValidation -ReportPath $path -ExpectedPaths $expected -ExpectedCommit $commit).IsValid | Should -BeTrue

        $report.commit = 'b' * 40
        [IO.File]::WriteAllText($path, ($report | ConvertTo-Json -Depth 10))
        (Get-TemplateEvidenceValidation -ReportPath $path -ExpectedPaths $expected -ExpectedCommit $commit).IsValid | Should -BeFalse
        $report.commit = $commit
        $report.results[0].result = 'notRun'
        [IO.File]::WriteAllText($path, ($report | ConvertTo-Json -Depth 10))
        (Get-TemplateEvidenceValidation -ReportPath $path -ExpectedPaths $expected -ExpectedCommit $commit).IsValid | Should -BeFalse
        $report.results[0].result = 'pass'
        $report.results = @($report.results[0], $report.results[0])
        [IO.File]::WriteAllText($path, ($report | ConvertTo-Json -Depth 10))
        (Get-TemplateEvidenceValidation -ReportPath $path -ExpectedPaths $expected -ExpectedCommit $commit).IsValid | Should -BeFalse
    }
}
