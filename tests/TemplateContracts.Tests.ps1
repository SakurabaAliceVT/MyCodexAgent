Describe 'Template verification contracts' {
    BeforeAll {
        $script:InventoryPath = Join-Path $PSScriptRoot '../docs/verification/templateInventory.csv'
        $script:ContractPath = Join-Path $PSScriptRoot '../docs/verification/templateVerificationContracts.csv'
        Import-Module (Join-Path $PSScriptRoot '../scripts/TemplateConsumerEvidence.psm1') -Force
        Import-Module (Join-Path $PSScriptRoot '../scripts/QualityGate.psm1') -Force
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
                Metrics = @('markdownParsed','markdownHeadingsFound','localLinksChecked','localLinksBroken')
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
        $script:ExecutableMethods = @{
            'docs/verification/samples/frameworks/docker/Dockerfile' = 'consumer-configuration'
            'docs/verification/samples/frameworks/playwright/playwright.config.ts' = 'consumer-configuration'
            'templates/frameworks/playwright/playwright.config.ts' = 'consumer-configuration'
            'templates/languages/java/build.gradle.kts' = 'consumer-configuration'
            'templates/languages/kotlin/build.gradle.kts' = 'consumer-configuration'
            'docs/verification/samples/languages/cSharp/Program.cs' = 'fixture-consumer'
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
            $expectedMethod = $expected.Method
            if ($contract.classification -ceq 'executable-code' -and $script:ExecutableMethods.ContainsKey($contract.path)) {
                $expectedMethod = $script:ExecutableMethods[$contract.path]
            }
            $contract.method_id | Should -Be $expectedMethod -Because "Uncontrolled method for $($contract.path)"
            $actualMetrics = @($contract.required_metrics -split ';')
            $expectedMetrics = $expected.Metrics
            if ($expectedMethod -eq 'consumer-configuration') { $expectedMetrics = $script:Expected.configuration.Metrics }
            elseif ($expectedMethod -eq 'fixture-consumer') { $expectedMetrics = $script:Expected['fixture-data'].Metrics }
            elseif ($contract.path -in @('docs/verification/samples/frameworks/pester/src/Greeting.psm1','docs/verification/samples/languages/powerShell/src/Get-NonEmptyLineCount.ps1','docs/verification/samples/frameworks/Test-IgnoreFragments.ps1')) {
                $expectedMetrics = @('testsDiscovered','testsRun','testsPassed','testsFailed','instructionsCovered','instructionsTotal','linesCovered','linesTotal','methodsCovered','methodsTotal')
            }
            elseif ($contract.path -in @('docs/verification/samples/frameworks/pester/tests/Greeting.Tests.ps1','docs/verification/samples/languages/powerShell/tests/Get-NonEmptyLineCount.Tests.ps1','docs/verification/samples/frameworks/playwright/tests/e2e/template.spec.ts','docs/verification/samples/languages/java/src/test/java/org/mycodexagent/verification/VerificationSampleTest.java','docs/verification/samples/languages/kotlin/src/test/kotlin/org/mycodexagent/verification/VerificationSampleTest.kt')) {
                $expectedMetrics = @('testsDiscovered','testsRun','testsPassed','testsFailed')
            }
            elseif ($contract.path -in @('templates/languages/go/coverage.ps1','templates/languages/rust/coverage.ps1')) {
                $expectedMetrics = @('testsDiscovered','testsRun','testsPassed','testsFailed','coverageInstructionsCovered','coverageInstructionsTotal','coverageLinesCovered','coverageLinesTotal','coverageMethodsCovered','coverageMethodsTotal')
            }
            elseif ($contract.path -match '^docs/verification/samples/languages/(java|kotlin)/src/main/.*/VerificationSample\.(java|kt)$') {
                $expectedMetrics = @('testsDiscovered','testsRun','testsPassed','testsFailed','coverageInstructionsCovered','coverageInstructionsTotal','coverageLinesCovered','coverageLinesTotal','coverageBranchesCovered','coverageBranchesTotal','coverageMethodsCovered','coverageMethodsTotal')
            }
            elseif ($contract.path -in @('templates/languages/javaScript/jest.config.cjs','templates/languages/typeScript/jest.config.cjs')) {
                $expectedMetrics = @('testsDiscovered','testsRun','testsPassed','testsFailed','coverageStatementsCovered','coverageStatementsTotal')
            }
            elseif ($contract.path -in @('templates/languages/c/CMakeLists.txt','templates/languages/cpp/CMakeLists.txt')) {
                $expectedMetrics = @('testsDiscovered','testsRun','testsPassed','testsFailed','coverageStatementsCovered','coverageStatementsTotal')
            }
            elseif ($contract.path -in @('docs/verification/samples/languages/c/tests/test.c','docs/verification/samples/languages/cpp/tests/test.cpp')) {
                $expectedMetrics = @('testsDiscovered','testsRun','testsPassed','testsFailed','coverageLinesCovered','coverageLinesTotal','coverageMethodsCovered','coverageMethodsTotal')
            }
            @($actualMetrics | Sort-Object -Unique).Count | Should -Be $actualMetrics.Count
            @(Compare-Object @($expectedMetrics | Sort-Object) @($actualMetrics | Sort-Object)).Count | Should -Be 0 -Because "Metric contract mismatch for $($contract.path)"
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
        $pathMethods = @{
            'docs/verification/samples/frameworks/docker/Dockerfile' = 'Docker Engine builds the exact sample and checks exported retained and excluded files'
            'docs/verification/samples/frameworks/playwright/playwright.config.ts' = 'Playwright loads and tests the configuration and rejects a deliberately invalid configuration'
            'templates/frameworks/playwright/playwright.config.ts' = 'Playwright loads and tests the configuration and rejects a deliberately invalid configuration'
            'templates/languages/java/build.gradle.kts' = 'Gradle loads the applied build configuration and rejects a deliberately invalid configuration'
            'templates/languages/kotlin/build.gradle.kts' = 'Gradle loads the applied build configuration and rejects a deliberately invalid configuration'
            'docs/verification/samples/languages/cSharp/Program.cs' = 'The .NET consumer builds and runs the exact verification-only program and rejects an invalid assertion'
            'docs/verification/samples/frameworks/Test-IgnoreFragments.ps1' = 'Pester measures the executed PowerShell script while Unity and Minecraft Git ignore assertions run'
            'docs/verification/samples/frameworks/playwright/tests/e2e/template.spec.ts' = 'The configured test runner executes the exact verification-only test source and reports its results'
            'docs/verification/samples/languages/java/src/test/java/org/mycodexagent/verification/VerificationSampleTest.java' = 'The configured test runner executes the exact verification-only test source and reports its results'
            'docs/verification/samples/languages/kotlin/src/test/kotlin/org/mycodexagent/verification/VerificationSampleTest.kt' = 'The configured test runner executes the exact verification-only test source and reports its results'
        }
        foreach ($contract in $script:Contracts) {
            $inventoryRow = @($script:Inventory | Where-Object path -CEQ $contract.path)
            $inventoryRow.Count | Should -Be 1
            $inventoryRow[0].classification | Should -Be $contract.classification
            $methods.ContainsKey($contract.method_id) | Should -BeTrue
            $expectedMethod = $methods[$contract.method_id]
            if ($pathMethods.ContainsKey($contract.path)) {
                $expectedMethod = $pathMethods[$contract.path]
            }
            elseif ($contract.path -in @('templates/languages/javaScript/eslint.config.mjs','templates/languages/typeScript/eslint.config.mjs')) {
                $expectedMethod = 'ESLint loads the declarative configuration and lints the isolated fixture'
            }
            elseif ($contract.path -in @('templates/languages/javaScript/jest.config.cjs','templates/languages/typeScript/jest.config.cjs')) {
                $expectedMethod = 'Jest executes tests using an Istanbul-instrumented configuration; the configuration has no branches or functions'
            }
            elseif ($contract.path -in @('docs/verification/samples/languages/c/tests/test.c','docs/verification/samples/languages/cpp/tests/test.cpp')) {
                $expectedMethod = 'MSVC /PROFILE with Microsoft.CodeCoverage.Console source-specific line and method coverage; branch counters unavailable'
            }
            elseif ($contract.path -in @('templates/languages/c/CMakeLists.txt','templates/languages/cpp/CMakeLists.txt')) {
                $expectedMethod = 'CMake JSON trace against the source command inventory and CTest; current source has no conditional or function commands'
            }
            $inventoryRow[0].verification_method | Should -Be $expectedMethod
        }
    }

    It 'requires measured coverage ratios only for executable code and consumer metrics for other classes' {
        $executable = @($script:Contracts | Where-Object classification -CEQ 'executable-code')
        $executable.Count | Should -BeGreaterThan 0
        foreach ($contract in $executable) {
            if ($script:ExecutableMethods.ContainsKey($contract.path)) {
                $method = $script:ExecutableMethods[$contract.path]
                $expectedMetrics = if ($method -eq 'consumer-configuration') { $script:Expected.configuration.Metrics } else { $script:Expected['fixture-data'].Metrics }
                $contract.required_metrics | Should -Be ($expectedMetrics -join ';')
                continue
            }
            if ($contract.path -in @('templates/languages/c/CMakeLists.txt','templates/languages/cpp/CMakeLists.txt')) {
                $contract.required_metrics | Should -Match 'coverageStatementsCovered;coverageStatementsTotal'
                $contract.required_metrics | Should -Not -Match 'coverageBranches|coverageFunctions'
                continue
            }
            if ($contract.path -in @('docs/verification/samples/languages/c/tests/test.c','docs/verification/samples/languages/cpp/tests/test.cpp')) {
                $contract.required_metrics | Should -Match 'coverageLinesCovered;coverageLinesTotal'
                $contract.required_metrics | Should -Match 'coverageMethodsCovered;coverageMethodsTotal'
                continue
            }
            if ($contract.path -in @('templates/languages/javaScript/jest.config.cjs','templates/languages/typeScript/jest.config.cjs')) {
                $contract.required_metrics | Should -Match 'coverageStatementsCovered;coverageStatementsTotal'
                $contract.required_metrics | Should -Not -Match 'coverageBranches|coverageFunctions'
                continue
            }
            if ($contract.path -in @('docs/verification/samples/frameworks/pester/tests/Greeting.Tests.ps1','docs/verification/samples/languages/powerShell/tests/Get-NonEmptyLineCount.Tests.ps1','docs/verification/samples/frameworks/playwright/tests/e2e/template.spec.ts','docs/verification/samples/languages/java/src/test/java/org/mycodexagent/verification/VerificationSampleTest.java','docs/verification/samples/languages/kotlin/src/test/kotlin/org/mycodexagent/verification/VerificationSampleTest.kt')) {
                $contract.required_metrics | Should -Be 'testsDiscovered;testsRun;testsPassed;testsFailed'
                continue
            }
            if ($contract.path -in @('docs/verification/samples/frameworks/pester/src/Greeting.psm1','docs/verification/samples/languages/powerShell/src/Get-NonEmptyLineCount.ps1','docs/verification/samples/frameworks/Test-IgnoreFragments.ps1','templates/languages/go/coverage.ps1','templates/languages/rust/coverage.ps1')) {
                foreach ($metric in @('instructions','lines','methods')) {
                    $prefix = if ($contract.path -like 'templates/*') { 'coverage' + $metric.Substring(0,1).ToUpperInvariant() + $metric.Substring(1) } else { $metric }
                    $contract.required_metrics | Should -Match "${prefix}Covered;${prefix}Total"
                }
                continue
            }
            if ($contract.path -match '^docs/verification/samples/languages/(java|kotlin)/src/main/.*/VerificationSample\.(java|kt)$') {
                foreach ($metric in @('Instructions','Lines','Branches','Methods')) { $contract.required_metrics | Should -Match "coverage${metric}Covered;coverage${metric}Total" }
                continue
            }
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

    It 'executes Markdown, Git ignore, and text fixture consumers and binds raw reports to one run and commit' {
        $repositoryRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
        $commit = (& git -C $repositoryRoot rev-parse HEAD).Trim()
        $runId = 'template-consumer-' + [guid]::NewGuid().ToString('N')
        $evidenceDirectory = Join-Path $TestDrive 'consumer-evidence'
        $expectedPaths = @($script:Contracts | Where-Object method_id -in @('markdown-reference','ignore-semantics','fixture-consumer') | ForEach-Object path)
        $cleanState = { param($Root) [pscustomobject]@{ IsClean=$true; Commit=(& git -C $Root rev-parse HEAD).Trim(); ChangedPaths=@() } }.GetNewClosure()

        $evidence = Invoke-TemplateConsumerEvidence -RepositoryRoot $repositoryRoot -EvidenceDirectory $evidenceDirectory -ExpectedCommit $commit -ExpectedRunId $runId -ExpectedPaths $expectedPaths -RepositoryStateProvider $cleanState

        $evidence.ExpectedCount | Should -Be $expectedPaths.Count
        ($evidence.VerifiedCount + $evidence.Failures.Count) | Should -Be $expectedPaths.Count
        $evidence.ReportPath | Should -Exist
        $evidence.Report.status | Should -Be $(if ($evidence.Failures.Count -eq 0) { 'complete' } else { 'partial' })
        $evidence.Report.commit | Should -Be $commit
        $evidence.Report.runId | Should -Be $runId
        $evidence.Report.worktreeHead | Should -Be $commit
        $evidence.Report.worktreeClean | Should -BeTrue
        [DateTimeOffset]::Parse($evidence.Report.startedAtUtc).UtcDateTime.Kind | Should -Be ([DateTimeKind]::Utc)
        [DateTimeOffset]::Parse($evidence.Report.completedAtUtc).UtcDateTime.Kind | Should -Be ([DateTimeKind]::Utc)
        ($evidence.VerifiedCount + $evidence.Failures.Count) | Should -Be $expectedPaths.Count
        foreach ($row in $evidence.Results) {
            $row.commit | Should -Be $commit
            $row.runId | Should -Be $runId
            [DateTimeOffset]::Parse($row.generatedAtUtc).UtcDateTime.Kind | Should -Be ([DateTimeKind]::Utc)
            $row.result | Should -Be 'pass'
            $rawPath = Join-Path $evidenceDirectory $row.rawReport.path
            $rawPath | Should -Exist
            (Get-FileHash -LiteralPath $rawPath -Algorithm SHA256).Hash.ToLowerInvariant() | Should -Be $row.rawReport.sha256
            $raw = Get-Content -LiteralPath $rawPath -Raw | ConvertFrom-Json -AsHashtable
            $raw.path | Should -Be $row.path
            $raw.commit | Should -Be $commit
            $raw.runId | Should -Be $runId
            ([DateTime]$raw.generatedAtUtc).ToUniversalTime().Ticks | Should -Be ([DateTimeOffset]::Parse($row.generatedAtUtc).UtcTicks)
            $raw.methodId | Should -Be $row.methodId
            $raw.metrics | ConvertTo-Json -Compress | Should -Be ($row.metrics | ConvertTo-Json -Compress)
        }
        $markdownRows = @($evidence.Results | Where-Object methodId -eq 'markdown-reference')
        $ignoreRows = @($evidence.Results | Where-Object methodId -eq 'ignore-semantics')
        $fixtureRows = @($evidence.Results | Where-Object methodId -eq 'fixture-consumer')
        $markdownRows.Count | Should -BeGreaterThan 0
        $ignoreRows.Count | Should -BeGreaterThan 0
        $fixtureRows.Count | Should -BeGreaterThan 0
        $evidence.Results | Where-Object methodId -eq 'markdown-reference' | ForEach-Object { $_.metrics.markdownParsed | Should -Be 1; $_.metrics.markdownHeadingsFound | Should -BeGreaterThan 0; $_.metrics.localLinksChecked | Should -BeGreaterOrEqual 0; $_.metrics.localLinksBroken | Should -Be 0 }
        $evidence.Results | Where-Object methodId -eq 'ignore-semantics' | ForEach-Object { $_.metrics.ignoredPathsObserved | Should -Be $_.metrics.ignoredPathsExpected; $_.metrics.retainedPathsObserved | Should -Be $_.metrics.retainedPathsExpected; $_.metrics.unexpectedTrackedPaths | Should -Be 0 }
        $dotenvRow = $fixtureRows | Where-Object path -eq 'docs/verification/samples/frameworks/docker/.env'
        if ($dotenvRow) {
            $dotenvRow.tool | Should -Be 'Docker Compose dotenv consumer'
            $dotenvRow.metrics.consumerLoaded | Should -Be 1
            (Get-Content -LiteralPath (Join-Path $evidenceDirectory $dotenvRow.rawReport.path) -Raw) | Should -Not -Match 'SAMPLE_SECRET=not-a-secret-fixture'
        }
        else { @($evidence.Failures | Where-Object Path -eq 'docs/verification/samples/frameworks/docker/.env').Count | Should -Be 1 }
        $passingPaths = @($evidence.Results | ForEach-Object path)
        $passingContracts = @($script:Contracts | Where-Object path -in $passingPaths)
        $passingContractPath = Join-Path $evidenceDirectory 'passing-contracts.csv'
        $passingContracts | Export-Csv -LiteralPath $passingContractPath
        $completeReport = @{ schemaVersion=1; status='complete'; commit=$commit; runId=$runId; results=@($evidence.Results) }
        $completeReportPath = Join-Path $evidenceDirectory 'combined-evidence.json'
        $completeReport | ConvertTo-Json -Depth 14 | Set-Content -LiteralPath $completeReportPath -Encoding utf8
        $qualityGate = Get-TemplateEvidenceValidation -ReportPath $completeReportPath -ExpectedPaths $passingPaths -ExpectedCommit $commit -ContractPath $passingContractPath -EvidenceRoot $evidenceDirectory -ExpectedRunId $runId
        $qualityGate.IsValid | Should -BeTrue -Because ($qualityGate.Errors -join '; ')
        $qualityGate.VerifiedCount | Should -Be $evidence.VerifiedCount

        $selectedPath = 'templates/common/.gitignore'
        $selectedEvidenceDirectory = Join-Path $TestDrive 'selected-consumer-evidence'
        $null = New-Item -ItemType Directory -Path $selectedEvidenceDirectory -Force
        $selectedContractPath = Join-Path $selectedEvidenceDirectory 'selected-contracts.csv'
        $selectedContracts = @($script:Contracts | Where-Object path -CEQ $selectedPath)
        $selectedContracts | Export-Csv -LiteralPath $selectedContractPath -NoTypeInformation
        $selectedEvidence = Invoke-TemplateConsumerEvidence -RepositoryRoot $repositoryRoot -EvidenceDirectory $selectedEvidenceDirectory -ExpectedCommit $commit -ExpectedRunId $runId -ExpectedPaths @($selectedPath) -RepositoryStateProvider $cleanState
        $selectedEvidence.Report.status | Should -Be 'complete'
        $selectedGate = Get-TemplateEvidenceValidation -ReportPath $selectedEvidence.ReportPath -ExpectedPaths @($selectedPath) -ExpectedCommit $commit -ContractPath $selectedContractPath -EvidenceRoot $selectedEvidenceDirectory -ExpectedRunId $runId
        $selectedGate.IsValid | Should -BeTrue -Because ($selectedGate.Errors -join '; ')
        $incompleteGlobalGate = Get-TemplateEvidenceValidation -ReportPath $selectedEvidence.ReportPath -ExpectedPaths @($script:Contracts | ForEach-Object path) -ExpectedCommit $commit -ContractPath (Join-Path $repositoryRoot 'docs/verification/templateVerificationContracts.csv') -EvidenceRoot $selectedEvidenceDirectory -ExpectedRunId $runId
        $incompleteGlobalGate.IsValid | Should -BeFalse

        $dirtyState = { param($Root) [pscustomobject]@{ IsClean=$false; Commit=(& git -C $Root rev-parse HEAD).Trim(); ChangedPaths=@(' M tests/TemplateContracts.Tests.ps1') } }.GetNewClosure()
        { Invoke-TemplateConsumerEvidence -RepositoryRoot $repositoryRoot -EvidenceDirectory (Join-Path $TestDrive 'dirty-evidence') -ExpectedCommit $commit -ExpectedRunId $runId -ExpectedPaths $expectedPaths -RepositoryStateProvider $dirtyState } | Should -Throw '*clean worktree*'
    }

    It 'tests Markdown boundary links and Docker build-context consumer outcomes in isolation' {
        $repositoryRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
        $fixtureRoot = Join-Path $TestDrive 'markdown-boundary'
        $null = New-Item -ItemType Directory -Path (Join-Path $fixtureRoot 'docs') -Force
        [IO.File]::WriteAllText((Join-Path $fixtureRoot 'docs/index.md'), '[valid](ok.md) [rooted](/docs/ok.md) [missing](missing.md) [escape](../../outside.md) [external](https://example.com) [anchor](#section) [empty]() [query](?view=1)')
        [IO.File]::WriteAllText((Join-Path $fixtureRoot 'docs/ok.md'), '# target')
        $trackedPaths = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        $null = $trackedPaths.Add('docs/index.md'); $null = $trackedPaths.Add('docs/ok.md')
        InModuleScope TemplateConsumerEvidence -Parameters @{ FixtureRoot=$fixtureRoot; TrackedPaths=$trackedPaths; RepositoryRoot=$repositoryRoot } {
            $links = Get-TemplateMarkdownMeasurement -RepositoryRoot $FixtureRoot -RelativePath 'docs/index.md' -TrackedPaths $TrackedPaths
            $links.MarkdownParsed | Should -Be 1
            $links.LocalLinksChecked | Should -Be 4
            $links.LocalLinksBroken | Should -Be 2
            $links.BrokenTargets | Should -Contain 'missing.md'
            (Get-IgnorePatternProbePath -Pattern '/[Bb]uilds/').ToLowerInvariant() | Should -Be 'builds/__consumer_probe__.tmp'
            (Get-IgnorePatternProbePath -Pattern '*.tsbuildinfo') | Should -Be 'sample.tsbuildinfo'
            (Get-IgnorePatternProbePath -Pattern '!/.env.example') | Should -BeNullOrEmpty
            (Get-IgnorePatternProbePath -Pattern '# comment') | Should -BeNullOrEmpty
            (Get-IgnorePatternProbePath -Pattern '/') | Should -BeNullOrEmpty
            { Get-TemplateMarkdownMeasurement -RepositoryRoot $FixtureRoot -RelativePath 'docs/missing.md' -TrackedPaths $TrackedPaths } | Should -Throw '*source is missing*'
            { Get-TextFixtureMeasurement -Path (Join-Path $FixtureRoot 'docs/index.md') } | Should -Throw '*does not satisfy*'
        }

        InModuleScope TemplateConsumerEvidence {
            $probeName = 'MYCODEXAGENT_TEMPLATE_CONSUMER_PROCESS_PROBE'
            $childScript = 'Write-Output $env:' + $probeName
            $pwshPath = (Get-Process -Id $PID).Path
            $processResult = Invoke-TemplateConsumerProcess -Command $pwshPath -Arguments @('-NoProfile','-Command',$childScript) -Environment @{ $probeName='isolated-value' }
            $processResult.ExitCode | Should -Be 0
            $processResult.Output.Trim() | Should -Be 'isolated-value'
        }

        $scratchRoot = Join-Path $TestDrive 'docker-consumer-fixture'
        InModuleScope TemplateConsumerEvidence -Parameters @{ RepositoryRoot=$repositoryRoot; ScratchRoot=$scratchRoot } {
            Mock Invoke-TemplateConsumerProcess {
                param($Command, $Arguments)
                if ($Command -cne 'docker') { throw 'Unexpected external consumer command.' }
                if ($Arguments[0] -eq 'version') { return [pscustomobject]@{ ExitCode=0; Output='27.0.0'; Error='' } }
                if ($Arguments[0] -eq 'build') { return [pscustomobject]@{ ExitCode=0; Output='built'; Error='' } }
                if ($Arguments[0] -eq 'create') { return [pscustomobject]@{ ExitCode=0; Output='fixture-container'; Error='' } }
                if ($Arguments[0] -eq 'cp' -and $Arguments[1] -match 'visible\.txt') { [IO.File]::WriteAllText($Arguments[2], 'public fixture retained'); return [pscustomobject]@{ ExitCode=0; Output=''; Error='' } }
                if ($Arguments[0] -eq 'cp') { return [pscustomobject]@{ ExitCode=1; Output=''; Error='not found' } }
                return [pscustomobject]@{ ExitCode=0; Output=''; Error='' }
            }
            $docker = Get-DockerIgnoreMeasurement -RepositoryRoot $RepositoryRoot -RelativePath 'docs/verification/samples/frameworks/docker/.dockerignore' -ScratchRoot $ScratchRoot
            $docker.ClientVersion | Should -Be '27.0.0'
            $docker.IgnoredPathsObserved | Should -Be $docker.IgnoredPathsExpected
            $docker.RetainedPathsObserved | Should -Be $docker.RetainedPathsExpected
            $docker.UnexpectedTrackedPaths | Should -Be 0
        }

        InModuleScope TemplateConsumerEvidence -Parameters @{ GoFixturePath=(Join-Path $repositoryRoot 'templates/languages/go/go.env.example') } {
            Mock Get-Command { [pscustomobject]@{ Source='go' } } -ParameterFilter { $Name -eq 'go' }
            Mock Invoke-TemplateConsumerProcess {
                param($Command, $Arguments, $Environment)
                if ([IO.Path]::GetFileNameWithoutExtension($Command) -cne 'go') { throw "Unexpected external consumer command: $Command" }
                if ($Arguments[0] -eq 'env') {
                    if ($Environment.GOTOOLCHAIN -cne 'local') { throw 'GOTOOLCHAIN was not passed to the consumer process.' }
                    return [pscustomobject]@{ ExitCode=0; Output='local'; Error='' }
                }
                if ($Arguments[0] -eq 'version') { return [pscustomobject]@{ ExitCode=0; Output='go version go1.24.0 windows/amd64'; Error='' } }
                throw 'Unexpected Go consumer arguments.'
            }
            $go = Get-GoEnvironmentFixtureMeasurement -Path $GoFixturePath
            $go.ToolVersion | Should -Be 'go1.24.0'
            $go.ConsumerLoaded | Should -Be 1
            $go.ConsumerAssertionsPassed | Should -Be 1
            $go.ConsumerAssertionsFailed | Should -Be 0
        }
    }

    It 'fails closed when external template consumers are missing or reject their fixtures' {
        $repositoryRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
        $dockerFixture = 'docs/verification/samples/frameworks/docker/.dockerignore'
        $dotenvFixture = 'docs/verification/samples/frameworks/docker/.env'
        $goFixture = Join-Path $repositoryRoot 'templates/languages/go/go.env.example'
        $scratchRoot = Join-Path $TestDrive 'consumer-failure-cases'
        InModuleScope TemplateConsumerEvidence -Parameters @{ RepositoryRoot=$repositoryRoot; DockerFixture=$dockerFixture; DotenvFixture=$dotenvFixture; GoFixture=$goFixture; ScratchRoot=$scratchRoot } {
            $script:FailureStage = 'build'
            Mock Invoke-TemplateConsumerProcess {
                param($Command, $Arguments)
                if ($Command -ceq 'git') {
                    if ($Arguments -contains 'init' -and $script:FailureStage -eq 'git-init') { return [pscustomobject]@{ ExitCode=1; Output=''; Error='init rejected' } }
                    if ($Arguments -contains 'check-ignore') {
                        if ($Arguments[-1] -eq '__mycodexagent_consumer_retained__.txt') { return [pscustomobject]@{ ExitCode=1; Output=''; Error='' } }
                        return [pscustomobject]@{ ExitCode=0; Output=''; Error='' }
                    }
                    if ($Arguments -contains 'ls-files' -and $script:FailureStage -eq 'git-ls') { return [pscustomobject]@{ ExitCode=1; Output=''; Error='index unavailable' } }
                    return [pscustomobject]@{ ExitCode=0; Output=''; Error='' }
                }
                if ($Command -ceq 'docker' -and $Arguments[0] -eq 'compose' -and $Arguments[1] -eq 'version') {
                    $exitCode = if ($script:FailureStage -eq 'compose-version') { 1 } else { 0 }
                    return [pscustomobject]@{ ExitCode=$exitCode; Output='2.31.0'; Error='version unavailable' }
                }
                if ($Command -ceq 'docker' -and $Arguments[0] -eq 'compose' -and $Arguments[3] -eq 'config') {
                    if ($script:FailureStage -eq 'compose-config') { return [pscustomobject]@{ ExitCode=1; Output=''; Error='compose config failed' } }
                    if ($script:FailureStage -eq 'compose-json') { return [pscustomobject]@{ ExitCode=0; Output='{invalid'; Error='' } }
                    $value = if ($script:FailureStage -eq 'compose-mismatch') { 'wrong' } else { 'not-a-secret-fixture' }
                    $json = @{ services=@{ probe=@{ environment=@{ SAMPLE_SECRET=$value } } } } | ConvertTo-Json -Compress -Depth 5
                    return [pscustomobject]@{ ExitCode=0; Output=$json; Error='' }
                }
                if ([IO.Path]::GetFileNameWithoutExtension($Command) -ceq 'go') {
                    if ($Arguments[0] -eq 'env') {
                        $exitCode = if ($script:FailureStage -eq 'go-exit') { 1 } else { 0 }
                        $output = if ($script:FailureStage -eq 'go-mismatch') { 'auto' } else { 'local' }
                        return [pscustomobject]@{ ExitCode=$exitCode; Output=$output; Error='go env failed' }
                    }
                    if ($Arguments[0] -eq 'version') {
                        $exitCode = if ($script:FailureStage -eq 'go-version') { 1 } else { 0 }
                        return [pscustomobject]@{ ExitCode=$exitCode; Output='go version go1.24.0 windows/amd64'; Error='go version failed' }
                    }
                }
                if ($Arguments[0] -eq 'version') { return [pscustomobject]@{ ExitCode=0; Output='27.0.0'; Error='' } }
                if ($Arguments[0] -eq 'build' -and $script:FailureStage -eq 'build') { return [pscustomobject]@{ ExitCode=1; Output=''; Error='engine unavailable' } }
                if ($Arguments[0] -eq 'build') { return [pscustomobject]@{ ExitCode=0; Output='built'; Error='' } }
                if ($Arguments[0] -eq 'create' -and $script:FailureStage -eq 'create') { return [pscustomobject]@{ ExitCode=1; Output=''; Error='create rejected' } }
                if ($Arguments[0] -eq 'create') { return [pscustomobject]@{ ExitCode=0; Output='fixture-container'; Error='' } }
                if ($Arguments[0] -eq 'cp' -and $Arguments[1] -match 'visible\.txt' -and $script:FailureStage -eq 'visible') { return [pscustomobject]@{ ExitCode=1; Output=''; Error='copy failed' } }
                if ($Arguments[0] -eq 'cp' -and $Arguments[1] -match 'visible\.txt') { [IO.File]::WriteAllText($Arguments[2], 'public fixture'); return [pscustomobject]@{ ExitCode=0; Output=''; Error='' } }
                if ($Arguments[0] -eq 'cp' -and $script:FailureStage -eq 'dotenv-leaked') { [IO.File]::WriteAllText($Arguments[2], 'unexpected'); return [pscustomobject]@{ ExitCode=0; Output=''; Error='' } }
                if ($Arguments[0] -eq 'cp') { return [pscustomobject]@{ ExitCode=1; Output=''; Error='not found' } }
                return [pscustomobject]@{ ExitCode=0; Output=''; Error='' }
            }
            { Get-DockerIgnoreMeasurement -RepositoryRoot $RepositoryRoot -RelativePath $DockerFixture -ScratchRoot (Join-Path $ScratchRoot 'build') } | Should -Throw '*could not consume*'
            $script:FailureStage = 'create'
            { Get-DockerIgnoreMeasurement -RepositoryRoot $RepositoryRoot -RelativePath $DockerFixture -ScratchRoot (Join-Path $ScratchRoot 'create') } | Should -Throw '*could not create*'
            $script:FailureStage = 'visible'
            { Get-DockerIgnoreMeasurement -RepositoryRoot $RepositoryRoot -RelativePath $DockerFixture -ScratchRoot (Join-Path $ScratchRoot 'visible') } | Should -Throw '*did not retain*'
            $script:FailureStage = 'dotenv-leaked'
            { Get-DockerIgnoreMeasurement -RepositoryRoot $RepositoryRoot -RelativePath $DockerFixture -ScratchRoot (Join-Path $ScratchRoot 'leak') } | Should -Throw '*unexpectedly retained*'

            $fragmentPath = Join-Path $RepositoryRoot 'templates/languages/cSharp/gitignore.fragment'
            $emptyFragment = Join-Path $ScratchRoot 'empty-ignore.fragment'
            $null = New-Item -ItemType Directory -Path $ScratchRoot -Force
            [IO.File]::WriteAllText($emptyFragment, '# no active ignore patterns')
            $script:FailureStage = 'none'
            { Get-GitIgnoreMeasurement -FragmentPath $emptyFragment -ScratchRoot (Join-Path $ScratchRoot 'empty-git') } | Should -Throw '*no positive pattern*'
            $script:FailureStage = 'git-init'
            { Get-GitIgnoreMeasurement -FragmentPath $fragmentPath -ScratchRoot (Join-Path $ScratchRoot 'git-init') } | Should -Throw '*initialize disposable repository*'
            $script:FailureStage = 'git-ls'
            { Get-GitIgnoreMeasurement -FragmentPath $fragmentPath -ScratchRoot (Join-Path $ScratchRoot 'git-ls') } | Should -Throw '*enumerate tracked ignored probes*'

            Mock Get-Command { [pscustomobject]@{ Source='docker' } } -ParameterFilter { $Name -eq 'docker' }
            $script:FailureStage = 'compose-version'
            { Get-ComposeDotEnvMeasurement -RepositoryRoot $RepositoryRoot -RelativePath $DotenvFixture -ScratchRoot (Join-Path $ScratchRoot 'compose-version') } | Should -Throw '*Compose version is unavailable*'
            $script:FailureStage = 'compose-config'
            { Get-ComposeDotEnvMeasurement -RepositoryRoot $RepositoryRoot -RelativePath $DotenvFixture -ScratchRoot (Join-Path $ScratchRoot 'compose-config') } | Should -Throw '*could not consume the dotenv*'
            $script:FailureStage = 'compose-json'
            { Get-ComposeDotEnvMeasurement -RepositoryRoot $RepositoryRoot -RelativePath $DotenvFixture -ScratchRoot (Join-Path $ScratchRoot 'compose-json') } | Should -Throw
            $script:FailureStage = 'compose-mismatch'
            { Get-ComposeDotEnvMeasurement -RepositoryRoot $RepositoryRoot -RelativePath $DotenvFixture -ScratchRoot (Join-Path $ScratchRoot 'compose-mismatch') } | Should -Throw '*did not load the expected fixture*'

            Mock Get-Command { return $null } -ParameterFilter { $Name -eq 'docker' }
            { Get-ComposeDotEnvMeasurement -RepositoryRoot $RepositoryRoot -RelativePath $DotenvFixture -ScratchRoot (Join-Path $ScratchRoot 'compose-missing') } | Should -Throw '*consumer is unavailable*'

            Mock Get-Command { [pscustomobject]@{ Source='go' } } -ParameterFilter { $Name -eq 'go' }
            $invalidGoFixture = Join-Path $ScratchRoot 'missing-go-variable.env'
            [IO.File]::WriteAllText($invalidGoFixture, 'OTHER=value')
            { Get-GoEnvironmentFixtureMeasurement -Path $invalidGoFixture } | Should -Throw '*no GOTOOLCHAIN*'
            $script:FailureStage = 'go-exit'
            { Get-GoEnvironmentFixtureMeasurement -Path $goFixture } | Should -Throw '*Go rejected*'
            $script:FailureStage = 'go-mismatch'
            { Get-GoEnvironmentFixtureMeasurement -Path $goFixture } | Should -Throw '*Go rejected*'
            $script:FailureStage = 'go-version'
            { Get-GoEnvironmentFixtureMeasurement -Path $goFixture } | Should -Throw '*Go version could not be determined*'
        }
    }

    It 'fails closed when Docker or Go consumers are unavailable' {
        $repositoryRoot = Split-Path -Parent $PSScriptRoot
        $dockerScratch = Join-Path $TestDrive 'missing-docker-client'
        $goFixture = Join-Path $repositoryRoot 'templates/languages/go/go.env.example'
        InModuleScope TemplateConsumerEvidence -Parameters @{ RepositoryRoot=$repositoryRoot; DockerScratch=$dockerScratch; GoFixture=$goFixture } {
            Mock Invoke-TemplateConsumerProcess {
                [pscustomobject]@{ ExitCode = 127; Output = ''; Error = 'consumer not found' }
            } -ParameterFilter { $Command -eq 'docker' -and $Arguments[0] -eq 'version' }
            {
                Get-DockerIgnoreMeasurement -RepositoryRoot $RepositoryRoot -RelativePath 'templates/frameworks/docker/.dockerignore' -ScratchRoot $DockerScratch
            } | Should -Throw '*Docker client version is unavailable*'

            Mock Get-Command { $null } -ParameterFilter { $Name -eq 'go' }
            { Get-GoEnvironmentFixtureMeasurement -Path $GoFixture } | Should -Throw '*Go consumer is unavailable*'
        }
    }

    It 'binds partial consumer evidence to a clean committed fixture and refuses stale or dirty worktrees' {
        $fixtureRoot = Join-Path $TestDrive 'consumer-clean-repository'
        $null = New-Item -ItemType Directory -Path (Join-Path $fixtureRoot 'docs/verification') -Force
        $null = New-Item -ItemType Directory -Path (Join-Path $fixtureRoot 'templates') -Force
        [IO.File]::WriteAllText((Join-Path $fixtureRoot 'templates/index.md'), '# consumer index')
        [IO.File]::WriteAllText((Join-Path $fixtureRoot 'templates/target.md'), '# consumer target')
        $contracts = @(
            [pscustomobject]@{ path='templates/index.md'; classification='documentation'; method_id='markdown-reference'; required_metrics='markdownParsed;markdownHeadingsFound;localLinksChecked;localLinksBroken' },
            [pscustomobject]@{ path='templates/untracked.md'; classification='documentation'; method_id='markdown-reference'; required_metrics='markdownParsed;markdownHeadingsFound;localLinksChecked;localLinksBroken' }
        )
        $contracts | Export-Csv -LiteralPath (Join-Path $fixtureRoot 'docs/verification/templateVerificationContracts.csv')
        & git -C $fixtureRoot init --quiet
        & git -C $fixtureRoot config user.name 'Template Evidence Test'
        & git -C $fixtureRoot config user.email 'template-evidence-test@example.invalid'
        & git -C $fixtureRoot add --all -- .
        & git -C $fixtureRoot commit --quiet -m 'Create isolated template consumer fixture'
        $commit = (& git -C $fixtureRoot rev-parse HEAD).Trim()
        $evidenceDirectory = Join-Path $TestDrive 'clean-evidence-output'
        $runId = 'clean-run-' + [guid]::NewGuid().ToString('N')

        $evidence = Invoke-TemplateConsumerEvidence -RepositoryRoot $fixtureRoot -EvidenceDirectory $evidenceDirectory -ExpectedCommit $commit -ExpectedRunId $runId -ExpectedPaths @('templates/index.md','templates/untracked.md')

        $evidence.Report.worktreeClean | Should -BeTrue
        $evidence.Report.worktreeHead | Should -Be $commit
        $evidence.VerifiedCount | Should -Be 1
        $evidence.Results[0].metrics.markdownHeadingsFound | Should -BeGreaterThan 0
        $evidence.Results[0].metrics.localLinksChecked | Should -Be 0
        $evidence.Failures.Count | Should -Be 1
        $evidence.Failures[0].Path | Should -Be 'templates/untracked.md'
        $completeReportPath = Join-Path $TestDrive 'zero-link-markdown-complete.json'
        @{ schemaVersion=1; status='complete'; commit=$commit; runId=$runId; results=@($evidence.Results) } | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $completeReportPath -Encoding utf8
        $passingContractPath = Join-Path $TestDrive 'zero-link-markdown-contract.csv'
        @($contracts[0]) | Export-Csv -LiteralPath $passingContractPath
        $gate = Get-TemplateEvidenceValidation -ReportPath $completeReportPath -ExpectedPaths @('templates/index.md') -ExpectedCommit $commit -ContractPath $passingContractPath -EvidenceRoot $evidenceDirectory -ExpectedRunId $runId
        $gate.IsValid | Should -BeTrue -Because ($gate.Errors -join '; ')
        { Invoke-TemplateConsumerEvidence -RepositoryRoot $fixtureRoot -EvidenceDirectory (Join-Path $TestDrive 'stale-evidence') -ExpectedCommit ('0' * 40) -ExpectedRunId $runId -ExpectedPaths @('templates/index.md') } | Should -Throw '*does not match*'
        { Invoke-TemplateConsumerEvidence -RepositoryRoot $fixtureRoot -EvidenceDirectory (Join-Path $TestDrive 'bad-run-evidence') -ExpectedCommit $commit -ExpectedRunId ' ' -ExpectedPaths @('templates/index.md') } | Should -Throw '*full lowercase commit and nonempty run*'
        [IO.File]::WriteAllText((Join-Path $fixtureRoot 'untracked.txt'), 'dirty')
        { Invoke-TemplateConsumerEvidence -RepositoryRoot $fixtureRoot -EvidenceDirectory (Join-Path $TestDrive 'dirty-evidence') -ExpectedCommit $commit -ExpectedRunId $runId -ExpectedPaths @('templates/index.md') } | Should -Throw '*clean worktree*'
    }

    It 'records passing and failing Docker and Go consumer outcomes without fabricating pass rows' {
        $fixtureRoot = Join-Path $TestDrive 'consumer-engine-fixtures'
        $null = New-Item -ItemType Directory -Path (Join-Path $fixtureRoot 'docs/verification') -Force
        $null = New-Item -ItemType Directory -Path (Join-Path $fixtureRoot 'templates') -Force
        $null = New-Item -ItemType Directory -Path (Join-Path $fixtureRoot 'templates/docker') -Force
        [IO.File]::WriteAllText((Join-Path $fixtureRoot 'templates/docker/.dockerignore'), '.env')
        [IO.File]::WriteAllText((Join-Path $fixtureRoot 'templates/go.env.example'), 'GOTOOLCHAIN=local')
        $contracts = @(
            [pscustomobject]@{ path='templates/docker/.dockerignore'; classification='ignore-fragment'; method_id='ignore-semantics'; required_metrics='ignoredPathsExpected;ignoredPathsObserved;retainedPathsExpected;retainedPathsObserved;unexpectedTrackedPaths' },
            [pscustomobject]@{ path='templates/go.env.example'; classification='fixture-data'; method_id='fixture-consumer'; required_metrics='consumerLoaded;consumerAssertionsPassed;consumerAssertionsFailed' }
        )
        $contracts | Export-Csv -LiteralPath (Join-Path $fixtureRoot 'docs/verification/templateVerificationContracts.csv')
        & git -C $fixtureRoot init --quiet
        & git -C $fixtureRoot config user.name 'Template Evidence Test'
        & git -C $fixtureRoot config user.email 'template-evidence-test@example.invalid'
        & git -C $fixtureRoot add --all -- .
        & git -C $fixtureRoot commit --quiet -m 'Create consumer evidence engine fixture'
        $commit = (& git -C $fixtureRoot rev-parse HEAD).Trim()
        $runId = 'engine-run-' + [guid]::NewGuid().ToString('N')
        InModuleScope TemplateConsumerEvidence -Parameters @{ FixtureRoot=$fixtureRoot; Commit=$commit; RunId=$runId; ExpectedPaths=@('templates/docker/.dockerignore','templates/go.env.example'); EvidenceBase=(Join-Path $TestDrive 'engine-evidence') } {
            Mock Get-DockerIgnoreMeasurement {
                return [pscustomobject]@{ IgnoredPathsExpected=1; IgnoredPathsObserved=1; RetainedPathsExpected=1; RetainedPathsObserved=1; UnexpectedTrackedPaths=0; ClientVersion='27.0.0' }
            }
            Mock Get-GoEnvironmentFixtureMeasurement {
                return [pscustomobject]@{ ToolVersion='go1.24.0'; ConsumerLoaded=1; ConsumerAssertionsPassed=1; ConsumerAssertionsFailed=0; VariableNames=@('GOTOOLCHAIN') }
            }
            $cleanProvider = { param($Root) [pscustomobject]@{ IsClean=$true; Commit=(& git -C $Root rev-parse HEAD).Trim(); ChangedPaths=@() } }.GetNewClosure()
            $good = Invoke-TemplateConsumerEvidence -RepositoryRoot $FixtureRoot -EvidenceDirectory (Join-Path $EvidenceBase 'good') -ExpectedCommit $Commit -ExpectedRunId $RunId -ExpectedPaths $ExpectedPaths -RepositoryStateProvider $cleanProvider
            $good.VerifiedCount | Should -Be 2
            @($good.Results | Where-Object methodId -eq 'ignore-semantics').Count | Should -Be 1
            @($good.Results | Where-Object methodId -eq 'fixture-consumer').Count | Should -Be 1
        }
    }

    It 'does not emit passing evidence rows when Docker and Go consumers report failures' {
        $fixtureRoot = Join-Path $TestDrive 'consumer-failing-engine-fixtures'
        $null = New-Item -ItemType Directory -Path (Join-Path $fixtureRoot 'docs/verification') -Force
        $null = New-Item -ItemType Directory -Path (Join-Path $fixtureRoot 'templates') -Force
        $null = New-Item -ItemType Directory -Path (Join-Path $fixtureRoot 'templates/docker') -Force
        [IO.File]::WriteAllText((Join-Path $fixtureRoot 'templates/docker/.dockerignore'), '.env')
        [IO.File]::WriteAllText((Join-Path $fixtureRoot 'templates/go.env.example'), 'GOTOOLCHAIN=local')
        @(
            [pscustomobject]@{ path='templates/docker/.dockerignore'; classification='ignore-fragment'; method_id='ignore-semantics'; required_metrics='ignoredPathsExpected;ignoredPathsObserved;retainedPathsExpected;retainedPathsObserved;unexpectedTrackedPaths' },
            [pscustomobject]@{ path='templates/go.env.example'; classification='fixture-data'; method_id='fixture-consumer'; required_metrics='consumerLoaded;consumerAssertionsPassed;consumerAssertionsFailed' }
        ) | Export-Csv -LiteralPath (Join-Path $fixtureRoot 'docs/verification/templateVerificationContracts.csv')
        & git -C $fixtureRoot init --quiet
        & git -C $fixtureRoot config user.name 'Template Evidence Test'
        & git -C $fixtureRoot config user.email 'template-evidence-test@example.invalid'
        & git -C $fixtureRoot add --all -- .
        & git -C $fixtureRoot commit --quiet -m 'Create failing consumer evidence fixture'
        $commit = (& git -C $fixtureRoot rev-parse HEAD).Trim()
        InModuleScope TemplateConsumerEvidence -Parameters @{ FixtureRoot=$fixtureRoot; Commit=$commit; Paths=@('templates/docker/.dockerignore','templates/go.env.example'); EvidenceDirectory=(Join-Path $TestDrive 'failing-consumer-output') } {
            Mock Get-DockerIgnoreMeasurement { return [pscustomobject]@{ IgnoredPathsExpected=1; IgnoredPathsObserved=0; RetainedPathsExpected=1; RetainedPathsObserved=1; UnexpectedTrackedPaths=1; ClientVersion='27.0.0' } }
            Mock Get-GoEnvironmentFixtureMeasurement { return [pscustomobject]@{ ToolVersion='go1.24.0'; ConsumerLoaded=1; ConsumerAssertionsPassed=0; ConsumerAssertionsFailed=1; VariableNames=@('GOTOOLCHAIN') } }
            $cleanProvider = { param($Root) [pscustomobject]@{ IsClean=$true; Commit=(& git -C $Root rev-parse HEAD).Trim(); ChangedPaths=@() } }.GetNewClosure()

            $evidence = Invoke-TemplateConsumerEvidence -RepositoryRoot $FixtureRoot -EvidenceDirectory $EvidenceDirectory -ExpectedCommit $Commit -ExpectedRunId 'failed-consumers' -ExpectedPaths $Paths -RepositoryStateProvider $cleanProvider

            $evidence.VerifiedCount | Should -Be 0
            $evidence.Results.Count | Should -Be 0
            $evidence.Failures.Count | Should -Be 2
            $evidence.Report.results.Count | Should -Be 0

            Mock Invoke-TemplateConsumerProcess {
                param($Command, $Arguments)
                if ($Command -ceq 'git' -and $Arguments -contains 'ls-files') { return [pscustomobject]@{ ExitCode=1; Output=''; Error='index probe failed' } }
                return [pscustomobject]@{ ExitCode=0; Output=''; Error='' }
            }
            { Invoke-TemplateConsumerEvidence -RepositoryRoot $FixtureRoot -EvidenceDirectory (Join-Path $EvidenceDirectory 'index-failure') -ExpectedCommit $Commit -ExpectedRunId 'index-failure' -ExpectedPaths $Paths -RepositoryStateProvider $cleanProvider } | Should -Throw '*enumerate paths*'
        }
    }
}
