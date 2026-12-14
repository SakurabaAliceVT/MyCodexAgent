Describe 'Template verification contracts' {
    BeforeAll {
        $script:InventoryPath = Join-Path $PSScriptRoot '../docs/verification/templateInventory.csv'
        $script:ContractPath = Join-Path $PSScriptRoot '../docs/verification/templateVerificationContracts.csv'
        $script:Inventory = @(Import-Csv $script:InventoryPath)
        $script:Contracts = @(Import-Csv $script:ContractPath)
        $script:Expected = @{
            'executable-code' = @{
                Method = 'application-quality'
                Metrics = @('testsDiscovered','testsRun','testsPassed','testsFailed','coverageStatementsCovered','coverageStatementsTotal','coverageBranchesCovered','coverageBranchesTotal','coverageFunctionsCovered','coverageFunctionsTotal')
            }
            configuration = @{
                Method = 'consumer-configuration'
                Metrics = @('syntaxParsePassed','consumerLoadPassed','consumerAssertionsPassed','consumerAssertionsFailed')
            }
            documentation = @{
                Method = 'markdown-reference'
                Metrics = @('markdownParsed','localLinksChecked','localLinksBroken')
            }
            'ignore-fragment' = @{
                Method = 'ignore-semantics'
                Metrics = @('ignoredPathsExpected','ignoredPathsObserved','retainedPathsExpected','retainedPathsObserved','unexpectedTrackedPaths')
            }
            'fixture-data' = @{
                Method = 'fixture-consumer'
                Metrics = @('consumerLoaded','consumerAssertionsPassed','consumerAssertionsFailed')
            }
        }
    }

    It 'has exactly one controlled contract for every inventory path' {
        $contractPaths = @($script:Contracts.path)
        $contractPaths.Count | Should -Be $script:Inventory.Count
        @($contractPaths | Sort-Object -Unique).Count | Should -Be $contractPaths.Count
        @(Compare-Object @($script:Inventory.path | Sort-Object) @($contractPaths | Sort-Object)).Count | Should -Be 0
    }

    It 'uses a controlled method and a classification-specific metric contract for every entry' {
        foreach ($contract in $script:Contracts) {
            $expected = $script:Expected[$contract.classification]
            $null -eq $expected | Should -BeFalse -Because "Unknown classification for $($contract.path)"
            $contract.method_id | Should -Be $expected.Method -Because "Uncontrolled method for $($contract.path)"
            $actualMetrics = @($contract.required_metrics -split ';')
            @($actualMetrics | Sort-Object -Unique).Count | Should -Be $actualMetrics.Count
            @(Compare-Object @($expected.Metrics | Sort-Object) @($actualMetrics | Sort-Object)).Count | Should -Be 0 -Because "Metric contract mismatch for $($contract.path)"
        }
    }

    It 'binds each contract to the inventory classification and an approved verification procedure' {
        $methods = @{
            'application-quality' = 'Isolated application sample with the language build, test, lint, format, and coverage tools'
            'consumer-configuration' = 'Formal syntax parser followed by the documented consumer-specific configuration test'
            'markdown-reference' = 'Markdown local-reference validation'
            'ignore-semantics' = 'Disposable Git repository verifies ignored and retained paths'
            'fixture-consumer' = 'Sample fixture consumer check'
        }
        foreach ($contract in $script:Contracts) {
            $inventoryRow = @($script:Inventory | Where-Object path -CEQ $contract.path)
            $inventoryRow.Count | Should -Be 1
            $inventoryRow[0].classification | Should -Be $contract.classification
            $methods.ContainsKey($contract.method_id) | Should -BeTrue
            $inventoryRow[0].verification_method | Should -Be $methods[$contract.method_id]
        }
    }

    It 'requires measured coverage ratios only for executable code and consumer metrics for other classes' {
        $executable = @($script:Contracts | Where-Object classification -CEQ 'executable-code')
        $executable.Count | Should -BeGreaterThan 0
        foreach ($contract in $executable) {
            $contract.required_metrics | Should -Match 'coverageStatementsCovered;coverageStatementsTotal'
            $contract.required_metrics | Should -Match 'coverageBranchesCovered;coverageBranchesTotal'
            $contract.required_metrics | Should -Match 'coverageFunctionsCovered;coverageFunctionsTotal'
        }
        foreach ($class in @('configuration','documentation','ignore-fragment','fixture-data')) {
            foreach ($contract in @($script:Contracts | Where-Object classification -CEQ $class)) {
                $contract.required_metrics | Should -Not -Match 'coverage'
            }
        }
    }

    It 'loads the Pester framework sample configuration through the Pester consumer API' {
        $sampleConfigPath = Join-Path $PSScriptRoot '../docs/verification/samples/frameworks/pester/Pester.config.psd1'
        $sampleConfig = Import-PowerShellDataFile -LiteralPath $sampleConfigPath
        $consumerConfiguration = New-PesterConfiguration -Hashtable $sampleConfig

        $consumerConfiguration.Run.Path.Value | Should -Contain 'tests'
        $consumerConfiguration.Run.Exit.Value | Should -BeTrue
        $consumerConfiguration.CodeCoverage.Enabled.Value | Should -BeTrue
        $consumerConfiguration.CodeCoverage.Path.Value | Should -Contain 'src'
        $consumerConfiguration.CodeCoverage.CoveragePercentTarget.Value | Should -Be 100
        $consumerConfiguration.TestResult.OutputFormat.Value | Should -Be 'NUnitXml'
        $consumerConfiguration.TestResult.OutputPath.Value | Should -Be 'TestResults/pester.xml'
    }
}
