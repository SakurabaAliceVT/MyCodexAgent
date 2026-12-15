BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '../scripts/QualityGate.psm1') -Force
}

Describe 'Pester application coverage contract' {
    It 'accepts complete measured counters and rejects incomplete counters' {
        $root = Join-Path $TestDrive 'gate'
        $null = New-Item -ItemType Directory -Path (Join-Path $root 'raw') -Force
        $path = 'docs/verification/samples/frameworks/pester/src/Greeting.psm1'
        $commit = 'a' * 40
        $run = 'fixture'
        $contract = Join-Path $root 'contracts.csv'
        $metrics = [ordered]@{ testsDiscovered=1; testsRun=1; testsPassed=1; testsFailed=0; instructionsCovered=2; instructionsTotal=2; linesCovered=1; linesTotal=1; methodsCovered=1; methodsTotal=1 }
        $row = [ordered]@{ path=$path; commit=$commit; runId=$run; methodId='application-quality'; tool='Pester'; toolVersion='6.3.0'; result='pass'; metrics=$metrics }
        $metricNames = $metrics.Keys -join ';'
        [IO.File]::WriteAllText($contract, "path,classification,method_id,required_metrics`n`"$path`",executable-code,application-quality,`"$metricNames`"")
        $rawPath = Join-Path $root 'raw/app.json'
        [IO.File]::WriteAllText($rawPath, (ConvertTo-Json -InputObject $row -Depth 10))
        $row.rawReport = @{ path='raw/app.json'; sha256=(Get-FileHash -LiteralPath $rawPath -Algorithm SHA256).Hash.ToLowerInvariant() }
        $report = Join-Path $root 'report.json'
        [IO.File]::WriteAllText($report, (ConvertTo-Json -InputObject @{ schemaVersion=1; status='complete'; commit=$commit; runId=$run; results=@($row) } -Depth 12))
        $result = Get-TemplateEvidenceValidation -ReportPath $report -ExpectedPaths @($path) -ExpectedCommit $commit -ContractPath $contract -EvidenceRoot $root -ExpectedRunId $run
        $result.IsValid | Should -BeTrue
        $metrics.instructionsCovered = 1
        [IO.File]::WriteAllText($rawPath, (ConvertTo-Json -InputObject ([ordered]@{ path=$path; commit=$commit; runId=$run; methodId='application-quality'; tool='Pester'; toolVersion='6.3.0'; result='pass'; metrics=$metrics }) -Depth 10))
        $row.rawReport.sha256 = (Get-FileHash -LiteralPath $rawPath -Algorithm SHA256).Hash.ToLowerInvariant()
        [IO.File]::WriteAllText($report, (ConvertTo-Json -InputObject @{ schemaVersion=1; status='complete'; commit=$commit; runId=$run; results=@($row) } -Depth 12))
        $result = Get-TemplateEvidenceValidation -ReportPath $report -ExpectedPaths @($path) -ExpectedCommit $commit -ContractPath $contract -EvidenceRoot $root -ExpectedRunId $run
        $result.IsValid | Should -BeFalse
        $result.Errors -join ' ' | Should -Match 'coverage is not exactly 100 percent'
    }
}
