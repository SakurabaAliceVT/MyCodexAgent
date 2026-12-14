BeforeAll { Import-Module (Join-Path $PSScriptRoot '../scripts/QualityGate.psm1') -Force }

Describe 'Template verification evidence gate' {
    It 'requires exact contracts, passing measured values, same-run raw reports, matching hashes, and every target' {
        $commit = 'a' * 40
        $runId = 'local-0123456789'
        $root = Join-Path $TestDrive 'evidence'
        $null = New-Item -Path $root -ItemType Directory -Force
        $contractPath = Join-Path $root 'contracts.csv'
        $reportPath = Join-Path $root 'evidence.json'
        $expected = @('templates/app.ps1', 'templates/config.json')
        $contracts = @(
            '"templates/app.ps1","executable-code","application-quality","testsDiscovered;testsRun;testsPassed;testsFailed;coverageStatementsCovered;coverageStatementsTotal;coverageBranchesCovered;coverageBranchesTotal;coverageFunctionsCovered;coverageFunctionsTotal"'
            '"templates/config.json","configuration","consumer-configuration","syntaxParsePassed;consumerLoadPassed;consumerAssertionsPassed;consumerAssertionsFailed"'
        )
        [IO.File]::WriteAllLines($contractPath, @('"path","classification","method_id","required_metrics"') + $contracts, [Text.UTF8Encoding]::new($false))
        $appMetrics = @{ testsDiscovered = 2; testsRun = 2; testsPassed = 2; testsFailed = 0; coverageStatementsCovered = 5; coverageStatementsTotal = 5; coverageBranchesCovered = 2; coverageBranchesTotal = 2; coverageFunctionsCovered = 1; coverageFunctionsTotal = 1 }
        $configMetrics = @{ syntaxParsePassed = 1; consumerLoadPassed = 1; consumerAssertionsPassed = 3; consumerAssertionsFailed = 0 }
        $rows = @(
            @{ path = $expected[0]; commit = $commit; runId = $runId; methodId = 'application-quality'; tool = 'Pester'; toolVersion = '6.3.0'; result = 'pass'; metrics = $appMetrics; rawReport = @{ path = 'raw/app.json'; sha256 = '' } }
            @{ path = $expected[1]; commit = $commit; runId = $runId; methodId = 'consumer-configuration'; tool = 'PowerShell'; toolVersion = '7.7.0'; result = 'pass'; metrics = $configMetrics; rawReport = @{ path = 'raw/config.json'; sha256 = '' } }
        )
        $rawRoot = Join-Path $root 'raw'; $null = New-Item -Path $rawRoot -ItemType Directory -Force
        foreach ($row in $rows) {
            $rawPath = Join-Path $root $row.rawReport.path
            $raw = @{}; foreach ($key in @('path','commit','runId','methodId','tool','toolVersion','result','metrics')) { $raw[$key] = $row[$key] }
            [IO.File]::WriteAllText($rawPath, ($raw | ConvertTo-Json -Depth 10), [Text.UTF8Encoding]::new($false))
            $row.rawReport.sha256 = (Get-FileHash -LiteralPath $rawPath -Algorithm SHA256).Hash.ToLowerInvariant()
        }
        $qualityGatePath = Join-Path $PSScriptRoot '../scripts/QualityGate.psm1'
        $write = { param($Rows, $TargetCommit = $commit, $TargetRun = $runId) [IO.File]::WriteAllText($reportPath, (@{ schemaVersion = 1; status = 'complete'; commit = $TargetCommit; runId = $TargetRun; results = @($Rows) } | ConvertTo-Json -Depth 15), [Text.UTF8Encoding]::new($false)) }.GetNewClosure()
        $check = { param($Paths = $expected, $TargetCommit = $commit, $TargetRun = $runId) Import-Module $qualityGatePath -Force; Get-TemplateEvidenceValidation -ReportPath $reportPath -ExpectedPaths $Paths -ExpectedCommit $TargetCommit -ContractPath $contractPath -EvidenceRoot $root -ExpectedRunId $TargetRun }.GetNewClosure()
        $null = & $write $rows
        (& $check).IsValid | Should -BeTrue

        $badRows = @($rows | ForEach-Object { $_.Clone() }); $badRows[0].methodId = 'arbitrary'; $null = & $write $badRows; (& $check).IsValid | Should -BeFalse
        $badRows = @($rows | ForEach-Object { $_.Clone() }); $badRows[0].metrics.coverageBranchesCovered = 1; $null = & $write $badRows; (& $check).IsValid | Should -BeFalse
        $badRows = @($rows | ForEach-Object { $_.Clone() }); $badRows[0].metrics.Remove('coverageFunctionsTotal'); $null = & $write $badRows; (& $check).IsValid | Should -BeFalse
        $badRows = @($rows | ForEach-Object { $_.Clone() }); $badRows[0].runId = 'other'; $null = & $write $badRows; (& $check).IsValid | Should -BeFalse
        $badRows = @($rows | ForEach-Object { $_.Clone() }); $badRows = @($badRows[0]); $null = & $write $badRows; (& $check).IsValid | Should -BeFalse
        $null = & $write $rows $commit 'other'; (& $check).IsValid | Should -BeFalse
        $rawBackup = Join-Path $root 'raw-original'
        Move-Item -LiteralPath $rawRoot -Destination $rawBackup
        $null = New-Item -ItemType Junction -Path $rawRoot -Target $rawBackup
        $null = & $write $rows; (& $check).IsValid | Should -BeFalse
        Remove-Item -LiteralPath $rawRoot -Force
        Move-Item -LiteralPath $rawBackup -Destination $rawRoot
        [IO.File]::AppendAllText((Join-Path $root 'raw/app.json'), 'tampered')
        $null = & $write $rows; (& $check).IsValid | Should -BeFalse
    }
}
