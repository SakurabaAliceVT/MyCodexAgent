BeforeAll { Import-Module (Join-Path $PSScriptRoot '../scripts/QualityGate.psm1') -Force }

Describe 'Python test report strict validation' {
    It 'rejects missing attributes, noninteger and negative counters, duplicate or missing identifiers, invalid manifests, and commit mismatch' {
        $reportPath = Join-Path $TestDrive 'python-test-report.json'
        $commit = 'a' * 40
        $required = @('test_parser.ValidatesInput', 'test_parser.RejectsInvalidInput')
        $valid = @{
            schemaVersion = 1; commit = $commit; discovered = @($required); testsRun = 2
            failures = 0; errors = 0; skipped = 0; expectedFailures = 0; unexpectedSuccesses = 0; manifestErrors = @()
        }
        $qualityGatePath = Join-Path $PSScriptRoot '../scripts/QualityGate.psm1'
        $write = { param($Value) [IO.File]::WriteAllText($reportPath, ($Value | ConvertTo-Json -Depth 10)) }.GetNewClosure()
        $check = { param([AllowEmptyCollection()][string[]]$requiredTests = $required) Import-Module $qualityGatePath -Force; (Get-PythonTestReportValidation -ReportPath $reportPath -RequiredTests $requiredTests -ExpectedCommit $commit).IsValid }.GetNewClosure()

        & $write $valid
        & $check | Should -BeTrue
        foreach ($name in @('schemaVersion','commit','discovered','testsRun','failures','errors','skipped','expectedFailures','unexpectedSuccesses','manifestErrors')) {
            $copy = $valid.Clone(); $copy.Remove($name); & $write $copy; & $check | Should -BeFalse -Because "required field $name is missing"
        }
        foreach ($badValue in @('2', 2.5, -1, $true)) {
            $copy = $valid.Clone(); $copy.testsRun = $badValue; & $write $copy; & $check | Should -BeFalse
        }
        foreach ($badValue in @(-1, '0', $true)) {
            $copy = $valid.Clone(); $copy.failures = $badValue; & $write $copy; & $check | Should -BeFalse
        }
        $copy = $valid.Clone(); $copy.discovered = @($required[0], $required[0]); & $write $copy; & $check | Should -BeFalse
        $copy = $valid.Clone(); $copy.discovered = @($required[0]); $copy.testsRun = 1; & $write $copy; & $check | Should -BeFalse
        $copy = $valid.Clone(); $copy.commit = 'b' * 40; & $write $copy; & $check | Should -BeFalse
        $copy = $valid.Clone(); $copy.manifestErrors = @('unexpected'); & $write $copy; & $check | Should -BeFalse
        [IO.File]::WriteAllText($reportPath, '{broken'); & $check | Should -BeFalse
        (& $check -requiredTests @()) | Should -BeFalse
    }
}
