BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '../scripts/InterpretedTemplateArtifact.psm1') -Force
    $script:contract = Join-Path $PSScriptRoot '../docs/verification/templateVerificationContracts.csv'
}
Describe 'Interpreted template artifact import' {
    BeforeEach {
        $root = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $null = New-Item -Path $root -ItemType Directory -Force
        $commit = 'a' * 40
        $targets = @{
            python=@('pyproject.toml'); go=@('coverage.ps1'); rust=@('coverage.ps1','rustfmt.toml')
            lua=@('.luacheckrc','stylua.toml'); shellScript=@('.shellcheckrc')
            sql=@('flyway.conf'); powerShell=@('PSScriptAnalyzerSettings.psd1')
        }
        $commands = @{
            python=@('/usr/bin/python -m ruff check --config pyproject.toml src tests','/usr/bin/python -m ruff format --config pyproject.toml --check src tests','/usr/bin/python -m mypy --config-file pyproject.toml src tests','/usr/bin/python -m pytest -c pyproject.toml --cov-config=pyproject.toml --cov=src --cov-report=json:coverage.json --cov-report=term --junitxml=results.xml -o pythonpath=src')
            go=@('gofmt -l sample.go sample_test.go','go vet ./...','go test -coverprofile=coverage.out ./...','go tool cover -func=coverage.out','pwsh -NoProfile -File coverage.ps1')
            rust=@('cargo fmt --check -- --config-path rustfmt.toml','cargo clippy --all-targets --all-features -- -D warnings','pwsh -NoProfile -File coverage.ps1','cargo llvm-cov --json --output-path coverage.json')
            lua=@('stylua --config-path stylua.toml --check sample.lua test.lua','luacheck --config .luacheckrc sample.lua test.lua','lua test.lua')
            shellScript=@('bash -n sample.sh','bash -n test.sh','shellcheck -x sample.sh test.sh','bash test.sh')
            sql=@('flyway -configFiles=flyway.conf -url=jdbc:h2:file:/tmp/mycodexagent-consumer-fixture/database -user=sa -password= migrate','flyway -configFiles=flyway.conf -url=jdbc:h2:file:/tmp/mycodexagent-consumer-fixture/database -user=sa -password= validate','flyway -configFiles=flyway.conf -url=jdbc:h2:file:/tmp/mycodexagent-consumer-fixture/database -user=sa -password= info')
            powerShell=@('pwsh -NoProfile -File verify.ps1 -SettingsPath PSScriptAnalyzerSettings.psd1')
        }
        foreach ($language in $targets.Keys) {
            $dir = Join-Path $root "interpreted-template-12345-2-$language"
            $null = New-Item -ItemType Directory -Path $dir -Force
            $data = @{ commit=$commit; runId='12345'; runAttempt='2'; language=$language; tool=$language; status='passed'; toolVersion='test 1.0'
                appliedTemplates=@($targets[$language] | ForEach-Object { "templates/languages/$language/$_" })
                commands=@($commands[$language] | ForEach-Object { @{ exitCode=0; arguments=@($_ -split ' ') } }); rawReports=@() }
            $data.configurationChecks = @()
            foreach ($target in $targets[$language]) {
                if ($target -eq 'coverage.ps1') { continue }
                $path = "templates/languages/$language/$target"
                $index = [Array]::FindIndex([string[]]$commands[$language], [Predicate[string]]{ param($command) $command.Contains($target) })
                if ($language -eq 'shellScript') { $index = 2 }
                if ($index -lt 0) { $index = 0 }
                $data.configurationChecks += @{
                    path=$path; sha256=(Get-FileHash (Join-Path (Split-Path -Parent $PSScriptRoot) $path) -Algorithm SHA256).Hash.ToLowerInvariant()
                    commandIndex=$index; syntaxParsed=$true; assertionsPassed=1
                    invalidConfigProbe=@{ arguments=@($commands[$language][$index] -split ' '); exitCode=2; output='invalid configuration' }
                }
            }
            $rawFiles = switch ($language) {
                'python' { @{ 'coverage.json'='{"totals":{"num_statements":1,"missing_lines":0,"missing_branches":0}}'; 'results.xml'='<testsuite><testcase name="test"/></testsuite>' } }
                'go' { @{ 'coverage.out'="mode: set`nexample.go:1.1,1.10 1 1" } }
                'rust' { @{ 'coverage.json'='{"data":[{"totals":{"lines":{"count":1,"covered":1},"regions":{"count":1,"covered":1},"functions":{"count":1,"covered":1}}}]}' } }
                'powerShell' { @{ 'results.xml'='<test-results total="1"><test-case success="True"/></test-results>'; 'coverage.xml'='<report><counter type="INSTRUCTION" covered="1" missed="0"/></report>' } }
                default { @{} }
            }
            if ($language -in @('go','rust')) {
                $path = "templates/languages/$language/coverage.ps1"
                $data.commands += @{ exitCode=0; arguments=@('pwsh','-NoProfile','-File','verify-coverage.ps1','-Language',$language,'-TestPath','InterpretedCoverage.Tests.ps1') }
                $data.scriptCoverageChecks = @(@{ path=$path; sha256=(Get-FileHash (Join-Path (Split-Path -Parent $PSScriptRoot) $path) -Algorithm SHA256).Hash.ToLowerInvariant(); commandIndex=$data.commands.Count-1 })
                $rawFiles['coverage.xml'] = '<report><package><sourcefile name="coverage.ps1"/></package><counter type="INSTRUCTION" covered="2" missed="0"/><counter type="LINE" covered="2" missed="0"/><counter type="METHOD" covered="1" missed="0"/></report>'
                $rawFiles['results.xml'] = '<test-results total="2" errors="0" failures="0" skipped="0" not-run="0" invalid="0" inconclusive="0"/>'
            }
            $data.rawReports = @()
            foreach ($name in $rawFiles.Keys) {
                $file = Join-Path $dir $name
                [IO.File]::WriteAllText($file, $rawFiles[$name])
                $data.rawReports += @{ path=$name; sha256=(Get-FileHash $file -Algorithm SHA256).Hash.ToLowerInvariant() }
            }
            $data | ConvertTo-Json -Depth 12 | Set-Content (Join-Path $dir 'report.json') -Encoding utf8
        }
        $script:parameters = @{ Report=@{ schemaVersion=1; commit=$commit; runId='12345-2'; status='partial'; results=@(); failures=@() }; ArtifactRoot=$root; EvidenceDirectory=(Join-Path $root 'evidence'); ExpectedCommit=$commit; RunId='12345'; RunAttempt=2; ContractPath=$script:contract }
    }

    It 'rejects a script coverage command index that points to an unrelated successful command' {
        $file = Join-Path $root 'interpreted-template-12345-2-go/report.json'
        $data = Get-Content $file -Raw | ConvertFrom-Json -AsHashtable
        $data.scriptCoverageChecks[0].commandIndex = 0
        $data | ConvertTo-Json -Depth 12 | Set-Content $file -Encoding utf8
        { Merge-InterpretedTemplateEvidence @parameters } | Should -Throw '*Script coverage command mismatch*'
    }

    It 'rejects an unsupported script coverage contract' {
        $rows = @(Import-Csv -LiteralPath $script:contract)
        $row = $rows | Where-Object path -eq 'templates/languages/go/coverage.ps1'
        $row.required_metrics += ';unmeasuredMetric'
        $contractCopy = Join-Path $root 'modified-contract.csv'
        $rows | Export-Csv -LiteralPath $contractCopy
        $arguments = $parameters.Clone()
        $arguments.ContractPath = $contractCopy
        { Merge-InterpretedTemplateEvidence @arguments } | Should -Throw '*Unsupported script coverage contract*'
    }

    It 'leaves project coverage without a script measurement unverified' {
        $rows = @(Import-Csv -LiteralPath $script:contract)
        $row = $rows | Where-Object path -eq 'templates/languages/python/pyproject.toml'
        $row.method_id = 'application-quality'
        $contractCopy = Join-Path $root 'modified-contract.csv'
        $rows | Export-Csv -LiteralPath $contractCopy
        $arguments = $parameters.Clone()
        $arguments.ContractPath = $contractCopy
        $result = Merge-InterpretedTemplateEvidence @arguments
        @($result.results | Where-Object path -eq $row.path).Count | Should -Be 0
        $result.status | Should -Be 'partial'
    }

    It 'rejects missing or invalid script measurements for <mutation>' -ForEach @(
        @{ mutation='missingReport' }, @{ mutation='source' }, @{ mutation='count' },
        @{ mutation='failed' }, @{ mutation='counter' }
    ) {
        $dir = Join-Path $root 'interpreted-template-12345-2-go'
        $file = Join-Path $dir 'report.json'
        $data = Get-Content $file -Raw | ConvertFrom-Json -AsHashtable
        $coverage = Join-Path $dir 'coverage.xml'
        $results = Join-Path $dir 'results.xml'
        $expected = switch ($mutation) {
            missingReport {
                $data.rawReports = @($data.rawReports | Where-Object path -ne 'coverage.xml')
                '*Missing script coverage report*'
            }
            source {
                [IO.File]::WriteAllText($coverage, '<report><package><sourcefile name="other.ps1"/></package></report>')
                '*Invalid script coverage source*'
            }
            count {
                [IO.File]::WriteAllText($results, '<test-results total="0"/>')
                '*Invalid script test count*'
            }
            failed {
                [IO.File]::WriteAllText($results, '<test-results total="1" errors="1" failures="0" skipped="0" not-run="0" invalid="0" inconclusive="0"/>')
                '*Failed script tests*'
            }
            counter {
                [IO.File]::WriteAllText($coverage, '<report><package><sourcefile name="coverage.ps1"/></package><counter type="INSTRUCTION" covered="1" missed="0"/></report>')
                '*Missing script coverage counter*'
            }
        }
        foreach ($item in $data.rawReports) {
            $item.sha256 = (Get-FileHash (Join-Path $dir $item.path) -Algorithm SHA256).Hash.ToLowerInvariant()
        }
        $data | ConvertTo-Json -Depth 12 | Set-Content $file -Encoding utf8
        { Merge-InterpretedTemplateEvidence @parameters } | Should -Throw $expected
    }

    It 'replaces prior failures for verified paths while retaining unrelated failures' {
        $arguments = $parameters.Clone()
        $arguments.Report = [pscustomobject]@{
            schemaVersion=1; commit=$commit; runId='12345-2'; status='partial'; results=@()
            failures=@(
                [pscustomobject]@{ Path='templates/languages/python/pyproject.toml'; Reason='old failure' }
                [pscustomobject]@{ Path='unrelated'; Reason='retained failure' }
            )
        }
        $result = Merge-InterpretedTemplateEvidence @arguments
        $result.schemaVersion | Should -Be 1
        $result.failures.Count | Should -Be 1
        $result.failures[0].Path | Should -Be 'unrelated'
        $result.status | Should -Be 'partial'
    }

}
