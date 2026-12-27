BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '../scripts/InterpretedTemplateArtifact.psm1') -Force
    $script:contract = Join-Path $PSScriptRoot '../docs/verification/templateVerificationContracts.csv'
    function Get-FixtureTextHash([string]$Path) {
        $bytes = [IO.File]::ReadAllBytes($Path)
        $text = [Text.Encoding]::UTF8.GetString($bytes).Replace("`r`n", "`n")
        [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($text))).ToLowerInvariant()
    }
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
                $data.configurationChecks += @{ path=$path; sha256=Get-FixtureTextHash (Join-Path (Split-Path -Parent $PSScriptRoot) $path); commandIndex=$index; syntaxParsed=$true; assertionsPassed=1; invalidConfigProbe=@{ arguments=$data.commands[$index].arguments; exitCode=2; output="invalid configuration" } }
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
                $data.scriptCoverageChecks = @(@{ path=$path; sha256=Get-FixtureTextHash (Join-Path (Split-Path -Parent $PSScriptRoot) $path); commandIndex=$data.commands.Count-1 })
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
    It 'imports verified configuration and script contracts' {
        $result = Merge-InterpretedTemplateEvidence @parameters
        $result.results.Count | Should -Be 9
        @($result.results | Where-Object methodId -eq 'application-quality').Count | Should -Be 2
    }

    It 'rejects mismatched configuration evidence for <mutation>' -ForEach @(
        @{ mutation='hash' }, @{ mutation='index' }, @{ mutation='syntax' }, @{ mutation='duplicate' }, @{ mutation='command' }
    ) {
        $file = Join-Path $root 'interpreted-template-12345-2-lua/report.json'
        $data = Get-Content $file -Raw | ConvertFrom-Json -AsHashtable
        switch ($mutation) {
            hash { $data.configurationChecks[0].sha256 = '0' * 64 }
            index { $data.configurationChecks[0].commandIndex = -1 }
            syntax { $data.configurationChecks[0].syntaxParsed = $false }
            duplicate { $data.configurationChecks += $data.configurationChecks[0] }
            command { $data.configurationChecks[0].commandIndex = 2 }
        }
        $data | ConvertTo-Json -Depth 12 | Set-Content $file -Encoding utf8
        { Merge-InterpretedTemplateEvidence @parameters } | Should -Throw '*configuration check*'
    }
    It 'rejects malformed configuration source identity fields' {
        $file = Join-Path $root 'interpreted-template-12345-2-lua/report.json'
        $original = Get-Content $file -Raw
        foreach ($field in @('path','sha256')) {
            foreach ($case in @('missing','null','bool','emptyArray','oneArray','number')) {
                $data = $original | ConvertFrom-Json -AsHashtable
                $entry = $data.configurationChecks[0]
                switch ($case) {
                    missing { $entry.Remove($field) }
                    null { $entry[$field] = $null }
                    bool { $entry[$field] = $true }
                    emptyArray { $entry[$field] = @() }
                    oneArray { $entry[$field] = @($entry[$field]) }
                    number { $entry[$field] = 1 }
                }
                $data | ConvertTo-Json -Depth 12 | Set-Content $file -Encoding utf8
                { Merge-InterpretedTemplateEvidence @parameters } | Should -Throw '*Invalid interpreted source identity*'
            }
        }
    }

    It 'rejects a configuration probe that did not fail or used another command' {
        $file = Join-Path $root 'interpreted-template-12345-2-rust/report.json'
        $original = Get-Content $file -Raw
        foreach ($mutation in @('success','different-command','no-diagnostic','argvScalar','argvEmpty','argvMerged','argvNested','argvBool')) {
            $data = $original | ConvertFrom-Json -AsHashtable
            $probe = $data.configurationChecks[0].invalidConfigProbe
            switch ($mutation) {
                success { $probe.exitCode = 0 }
                different-command { $probe.arguments = @('other') }
                no-diagnostic { $probe.output = 'ok' }
                argvScalar { $probe.arguments = ($probe.arguments -join ' ') }
                argvEmpty { $probe.arguments = @() }
                argvMerged { $probe.arguments = @(($probe.arguments -join ' ')) }
                argvNested { $probe.arguments = @(,@('nested')) }
                argvBool { $probe.arguments = @($true) }
            }
            $data | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
            { Merge-InterpretedTemplateEvidence @parameters } | Should -Throw '*negative control failed*'
        }
    }

    It 'rejects malformed script evidence for <mutation>' -ForEach @(
        @{ mutation='missing-report'; expected='*Missing script coverage report*' }
        @{ mutation='command'; expected='*Script coverage command mismatch*' }
        @{ mutation='source'; expected='*Invalid script coverage source*' }
        @{ mutation='count'; expected='*Invalid script test count*' }
        @{ mutation='failed'; expected='*Failed script tests*' }
        @{ mutation='counter'; expected='*Missing script coverage counter*' }
        @{ mutation='contract'; expected='*Unsupported script coverage contract*' }
    ) {
        $dir = Join-Path $root 'interpreted-template-12345-2-go'
        $file = Join-Path $dir 'report.json'
        $data = Get-Content $file -Raw | ConvertFrom-Json -AsHashtable
        if ($mutation -eq 'missing-report') { $data.rawReports = @($data.rawReports | Where-Object path -ne 'coverage.xml') }
        if ($mutation -eq 'command') { $data.scriptCoverageChecks[0].commandIndex = -1 }
        if ($mutation -eq 'contract') {
            $contracts = @(Import-Csv $script:contract)
            ($contracts | Where-Object path -eq 'templates/languages/go/coverage.ps1').required_metrics = 'unsupported'
            $contractFile = Join-Path $root 'invalid-script-contract.csv'
            $contracts | Export-Csv $contractFile -Encoding utf8
            $script:parameters.ContractPath = $contractFile
        }
        if ($mutation -in @('source','count','failed','counter')) {
            $name = if ($mutation -in @('source','counter')) { 'coverage.xml' } else { 'results.xml' }
            $raw = Join-Path $dir $name
            $xml = switch ($mutation) {
                source { '<report><package><sourcefile name="other.ps1"/></package></report>' }
                counter { '<report><package><sourcefile name="coverage.ps1"/></package></report>' }
                count { '<test-results total="0"/>' }
                failed { '<test-results total="1" errors="1"/>' }
            }
            [IO.File]::WriteAllText($raw, $xml)
            ($data.rawReports | Where-Object path -eq $name).sha256 = (Get-FileHash $raw -Algorithm SHA256).Hash.ToLowerInvariant()
        }
        $data | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
        { Merge-InterpretedTemplateEvidence @parameters } | Should -Throw $expected
    }

    It 'removes replaced failures and retains unrelated failures' {
        $script:parameters.Report.failures = @(@{ Path='templates/languages/python/pyproject.toml' }, @{ Path='other' })
        $result = Merge-InterpretedTemplateEvidence @parameters
        @($result.failures | Where-Object Path -eq 'templates/languages/python/pyproject.toml').Count | Should -Be 0
        @($result.failures | Where-Object Path -eq 'other').Count | Should -Be 1
    }

    It 'leaves an unsupported verification method unverified' {
        $contracts = @(Import-Csv $script:contract)
        ($contracts | Where-Object path -eq 'templates/languages/python/pyproject.toml').method_id = 'unsupported'
        $contractFile = Join-Path $root 'unsupported-method.csv'
        $contracts | Export-Csv $contractFile -Encoding utf8
        $script:parameters.ContractPath = $contractFile
        $result = Merge-InterpretedTemplateEvidence @parameters
        @($result.results | Where-Object path -eq 'templates/languages/python/pyproject.toml').Count | Should -Be 0
    }

    It 'rejects mismatched script coverage source hashes' {
        $file = Join-Path $root 'interpreted-template-12345-2-go/report.json'
        $data = Get-Content $file -Raw | ConvertFrom-Json -AsHashtable
        $data.scriptCoverageChecks[0].sha256 = '0' * 64
        $data | ConvertTo-Json -Depth 12 | Set-Content $file -Encoding utf8
        { Merge-InterpretedTemplateEvidence @parameters } | Should -Throw '*Script coverage source mismatch*'
    }
    It 'accepts exact source-byte hashes as well as normalized text hashes' {
        $file = Join-Path $root 'interpreted-template-12345-2-lua/report.json'
        $data = Get-Content $file -Raw | ConvertFrom-Json -AsHashtable
        foreach ($check in $data.configurationChecks) {
            $source = Join-Path (Split-Path -Parent $PSScriptRoot) $check.path
            $check.sha256 = (Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash.ToLowerInvariant()
        }
        $data | ConvertTo-Json -Depth 12 | Set-Content $file -Encoding utf8
        $result = Merge-InterpretedTemplateEvidence @parameters
        @($result.results | Where-Object path -eq 'templates/languages/lua/.luacheckrc').Count | Should -Be 1
    }
    It 'requires the supported ShellCheck invocation for automatic configuration discovery' {
        $file = Join-Path $root 'interpreted-template-12345-2-shellScript/report.json'
        $data = Get-Content $file -Raw | ConvertFrom-Json -AsHashtable
        $result = Merge-InterpretedTemplateEvidence @parameters
        @($result.results | Where-Object path -eq 'templates/languages/shellScript/.shellcheckrc').Count | Should -Be 1
        $data.configurationChecks[0].commandIndex = 0
        $data | ConvertTo-Json -Depth 12 | Set-Content $file -Encoding utf8
        { Merge-InterpretedTemplateEvidence @parameters } | Should -Throw '*configuration check*'
        $data.configurationChecks[0].commandIndex = 2
        $data.commands[2].arguments = @('shellcheck','-x','other.sh')
        $data | ConvertTo-Json -Depth 12 | Set-Content $file -Encoding utf8
        { Merge-InterpretedTemplateEvidence @parameters } | Should -Throw '*Required interpreted command missing*'
    }
    It 'rejects incomplete script instructions with a matching raw hash' {
        $dir = Join-Path $root 'interpreted-template-12345-2-rust'
        $file = Join-Path $dir 'report.json'
        $data = Get-Content $file -Raw | ConvertFrom-Json -AsHashtable
        $coverage = Join-Path $dir 'coverage.xml'
        $xml = (Get-Content $coverage -Raw).Replace('type="INSTRUCTION" covered="2" missed="0"', 'type="INSTRUCTION" covered="1" missed="1"')
        [IO.File]::WriteAllText($coverage, $xml)
        ($data.rawReports | Where-Object path -eq 'coverage.xml').sha256 = (Get-FileHash $coverage -Algorithm SHA256).Hash.ToLowerInvariant()
        $data | ConvertTo-Json -Depth 12 | Set-Content $file -Encoding utf8
        { Merge-InterpretedTemplateEvidence @parameters } | Should -Throw '*Incomplete script coverage*'
    }
    It 'rejects a report from another run attempt' {
        $script:parameters.RunAttempt = 3
        { Merge-InterpretedTemplateEvidence @parameters } | Should -Throw
    }
    It 'rejects a missing consumer command' {
        $file = Join-Path $root 'interpreted-template-12345-2-lua/report.json'
        $data = Get-Content $file -Raw | ConvertFrom-Json -AsHashtable
        $data.commands = @($data.commands | Select-Object -Skip 1)
        $data | ConvertTo-Json -Depth 12 | Set-Content $file -Encoding utf8
        { Merge-InterpretedTemplateEvidence @parameters } | Should -Throw
    }

    It 'rejects malformed Python and Rust coverage counter types' {
        foreach ($language in @('python','rust')) {
            $dir = Join-Path $root "interpreted-template-12345-2-$language"
            $file = Join-Path $dir 'report.json'
            $raw = Join-Path $dir 'coverage.json'
            $originalRaw = Get-Content $raw -Raw
            $data = Get-Content $file -Raw | ConvertFrom-Json -AsHashtable
            foreach ($value in @($null,$true,'1',1.5)) {
                $coverage = $originalRaw | ConvertFrom-Json -AsHashtable
                if ($language -eq 'python') { $coverage.totals.num_statements = $value }
                else { $coverage.data[0].totals.lines.count = $value }
                $coverage | ConvertTo-Json -Depth 20 | Set-Content $raw -Encoding utf8
                ($data.rawReports | Where-Object path -CEQ 'coverage.json').sha256 = (Get-FileHash $raw -Algorithm SHA256).Hash.ToLowerInvariant()
                $data | ConvertTo-Json -Depth 20 | Set-Content $file -Encoding utf8
                { Merge-InterpretedTemplateEvidence @parameters } | Should -Throw
            }
            [IO.File]::WriteAllText($raw, $originalRaw)
            ($data.rawReports | Where-Object path -CEQ 'coverage.json').sha256 = (Get-FileHash $raw -Algorithm SHA256).Hash.ToLowerInvariant()
            $data | ConvertTo-Json -Depth 20 | Set-Content $file -Encoding utf8
        }
    }

    It 'rejects altered Python PowerShell and Flyway consumer commands' {
        $pythonFile = Join-Path $root 'interpreted-template-12345-2-python/report.json'
        $pythonOriginal = Get-Content $pythonFile -Raw
        $python = $pythonOriginal | ConvertFrom-Json -AsHashtable
        foreach ($command in $python.commands) { $command.arguments[0] = 'C:/Program Files/Python311/python.exe' }
        $python.configurationChecks[0].invalidConfigProbe.arguments[0] = 'C:/Program Files/Python311/python.exe'
        $python | ConvertTo-Json -Depth 15 | Set-Content $pythonFile -Encoding utf8
        { Merge-InterpretedTemplateEvidence @parameters } | Should -Not -Throw
        [IO.File]::WriteAllText($pythonFile, $pythonOriginal)
        $sqlFile = Join-Path $root 'interpreted-template-12345-2-sql/report.json'
        $sqlOriginal = Get-Content $sqlFile -Raw
        $sql = $sqlOriginal | ConvertFrom-Json -AsHashtable
        foreach ($command in $sql.commands) { $command.arguments[2] = '-url=jdbc:h2:file:/tmp/mycodexagent-consumer-alt_123/database' }
        $sql.configurationChecks[0].invalidConfigProbe.arguments[2] = $sql.commands[0].arguments[2]
        $sql | ConvertTo-Json -Depth 15 | Set-Content $sqlFile -Encoding utf8
        { Merge-InterpretedTemplateEvidence @parameters } | Should -Not -Throw
        [IO.File]::WriteAllText($sqlFile, $sqlOriginal)
        foreach ($scenario in @('pythonExe','pythonPrefix','pythonSuffix','pythonCollect','pythonCoverage','pythonRelative','powershellSettings','sqlUrl','sqlConfig','sqlUser','sqlPassword','sqlExtra','sqlDifferentDb','sqlUnsafe','sqlSecondInvalid','sqlEtc','sqlTraversal','sqlLink','sqlWindows')) {
            $language = if ($scenario.StartsWith('python')) { 'python' } elseif ($scenario.StartsWith('sql')) { 'sql' } else { 'powerShell' }
            $file = Join-Path $root "interpreted-template-12345-2-$language/report.json"
            $original = Get-Content $file -Raw
            $data = $original | ConvertFrom-Json -AsHashtable
            if ($language -eq 'python') {
                $command = $data.commands | Where-Object { $_.arguments -contains 'pytest' } | Select-Object -First 1
                switch ($scenario) {
                    pythonExe { $command.arguments[0] = '/usr/bin/evil' }
                    pythonPrefix { $command.arguments = @('evil') + $command.arguments }
                    pythonSuffix { $command.arguments += '--unexpected' }
                    pythonCollect { $command.arguments += '--collect-only' }
                    pythonCoverage { $command.arguments[7] = '--cov-report=none' }
                    pythonRelative { $command.arguments[0] = 'python' }
                }
            } elseif ($language -eq 'powerShell') { $data.commands[0].arguments[-1] = 'other.psd1' }
            else {
                $command = $data.commands[0]
                switch ($scenario) {
                    sqlUrl { $command.arguments[2] = '-url=jdbc:h2:mem:test' }
                    sqlConfig { $command.arguments[1] = '-configFiles=other.conf' }
                    sqlUser { $command.arguments[3] = '-user=other' }
                    sqlPassword { $command.arguments[4] = '-password=secret' }
                    sqlExtra { $command.arguments += '-x' }
                    sqlDifferentDb { $data.commands[1].arguments[2] = '-url=jdbc:h2:file:/tmp/mycodexagent-consumer-other/database' }
                    sqlUnsafe { $command.arguments[2] = '-url=jdbc:h2:file:/tmp/mycodexagent-consumer-a/database;INIT=evil' }
                    sqlSecondInvalid { $data.commands += @{exitCode=0; arguments=@('flyway','-configFiles=other.conf','migrate')} }
                    sqlEtc { $command.arguments[2] = '-url=jdbc:h2:file:/etc/mycodexagent-consumer-x/database' }
                    sqlTraversal { $command.arguments[2] = '-url=jdbc:h2:file:/tmp/../etc/mycodexagent-consumer-x/database' }
                    sqlLink { $command.arguments[2] = '-url=jdbc:h2:file:/tmp/link/mycodexagent-consumer-x/database' }
                    sqlWindows { $command.arguments[2] = '-url=jdbc:h2:file:C:/Temp/mycodexagent-consumer-x/database' }
                }
            }
            $data | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
            { Merge-InterpretedTemplateEvidence @parameters } | Should -Throw -Because $scenario
            [IO.File]::WriteAllText($file, $original)
        }
    }

    It 'binds each configuration to its actual verified consumer command' {
        $workflow = Get-Content (Join-Path $PSScriptRoot '../.github/workflows/quality.yml') -Raw
        $stepStart = $workflow.IndexOf('      - name: Run interpreted template consumer', [StringComparison]::Ordinal)
        $stepEnd = $workflow.IndexOf('      - name: Upload consumer evidence', $stepStart, [StringComparison]::Ordinal)
        $stepStart | Should -BeGreaterOrEqual 0
        $stepEnd | Should -BeGreaterThan $stepStart
        $step = $workflow.Substring($stepStart, $stepEnd - $stepStart)
        $setting = $step.IndexOf('if ($env:LANGUAGE -ceq ''sql'') { $env:TMPDIR = ''/tmp'' }', [StringComparison]::Ordinal)
        $setting | Should -BeGreaterOrEqual 0
        $step.IndexOf('python scripts/interpreted_template_smoke.py', [StringComparison]::Ordinal) | Should -BeGreaterThan $setting
        foreach ($target in @(
            @{ language='python'; name='pyproject.toml' }, @{ language='rust'; name='rustfmt.toml' },
            @{ language='lua'; name='stylua.toml' }, @{ language='lua'; name='.luacheckrc' },
            @{ language='shellScript'; name='.shellcheckrc' }, @{ language='sql'; name='flyway.conf' },
            @{ language='powerShell'; name='PSScriptAnalyzerSettings.psd1' }
        )) {
            $file = Join-Path $root "interpreted-template-12345-2-$($target.language)/report.json"
            $original = Get-Content $file -Raw
            $data = $original | ConvertFrom-Json -AsHashtable
            $check = $data.configurationChecks | Where-Object { $_.path.EndsWith('/' + $target.name) }
            $fake = @('other-tool', $target.name)
            $data.commands += @{ exitCode=0; arguments=$fake }
            $check.commandIndex = $data.commands.Count - 1
            $check.invalidConfigProbe.arguments = $fake
            $data | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
            { Merge-InterpretedTemplateEvidence @parameters } | Should -Throw '*configuration check does not match*'
            [IO.File]::WriteAllText($file, $original)
        }
    }

    It 'rejects tampered coverage reports' {
        $file = Join-Path $root 'interpreted-template-12345-2-python/report.json'
        $original = Get-Content $file -Raw
        $data = $original | ConvertFrom-Json -AsHashtable
        $data.rawReports[0].sha256 = @($data.rawReports[0].sha256)
        $data | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
        { Merge-InterpretedTemplateEvidence @parameters } | Should -Throw '*Invalid interpreted raw report reference*'
        [IO.File]::WriteAllText($file, $original)
        Add-Content (Join-Path $root 'interpreted-template-12345-2-python/coverage.json') 'tamper'
        { Merge-InterpretedTemplateEvidence @parameters } | Should -Throw
    }
    It 'rejects identity, applied path and command mutations' {
        $file = Join-Path $root 'interpreted-template-12345-2-lua/report.json'
        $original = Get-Content $file -Raw
        foreach ($mutation in @('identity','path','failed','nullExit','boolExit','stringExit','floatExit','missingExit','duplicateRaw','unsafeRaw','missingRaw','numericAttempt','booleanAttempt','nullAttempt','missingAttempt','invalidVersion','invalidAppliedType','argvScalar','argvEmpty','argvNested','argvBool','argvMerged','argvExtra')) {
            $data = $original | ConvertFrom-Json -AsHashtable
            switch ($mutation) {
                identity { $data.status = 'failed' }
                numericAttempt { $data.runAttempt = 2 }
                booleanAttempt { $data.runAttempt = $true }
                nullAttempt { $data.runAttempt = $null }
                missingAttempt { $data.Remove('runAttempt') }
                invalidVersion { $data.toolVersion = 1 }
                invalidAppliedType { $data.appliedTemplates[0] = @($data.appliedTemplates[0]) }
                argvScalar { $data.commands[0].arguments = ($data.commands[0].arguments -join ' ') }
                argvEmpty { $data.commands[0].arguments = @() }
                argvNested { $data.commands[0].arguments = @(,@('invalid')) }
                argvBool { $data.commands[0].arguments = @($true) }
                argvMerged { $data.commands[0].arguments = @(($data.commands[0].arguments -join ' ')) }
                argvExtra { $data.commands[0].arguments += '--unexpected' }
                path { $data.appliedTemplates[0] = 'templates/languages/lua/other' }
                failed { $data.commands[0].exitCode = 1 }
                nullExit { $data.commands[0].exitCode = $null }
                boolExit { $data.commands[0].exitCode = $false }
                stringExit { $data.commands[0].exitCode = '0' }
                floatExit { $data.commands[0].exitCode = 0.5 }
                missingExit { $data.commands[0].Remove('exitCode') }
                duplicateRaw { $data.rawReports = @(@{path='coverage.json';sha256=('a'*64)},@{path='coverage.json';sha256=('a'*64)}) }
                unsafeRaw { $data.rawReports = @(@{path='../outside.xml';sha256=('a'*64)}) }
                missingRaw { $data.commands = @() }
            }
            $data | ConvertTo-Json -Depth 12 | Set-Content $file -Encoding utf8
            { Merge-InterpretedTemplateEvidence @parameters } | Should -Throw
        }
    }

    It 'rejects incomplete measured coverage even when the raw hash matches' {
        foreach ($language in @('python','go','rust','powerShell')) {
            $dir = Join-Path $root "interpreted-template-12345-2-$language"
            $file = Join-Path $dir 'report.json'
            $data = Get-Content $file -Raw | ConvertFrom-Json -AsHashtable
            $name = switch ($language) { go { 'coverage.out' }; powerShell { 'coverage.xml' }; default { 'coverage.json' } }
            $raw = Join-Path $dir $name
            $bad = switch ($language) {
                python { '{"totals":{"num_statements":1,"missing_lines":1,"missing_branches":0}}' }
                go { "mode: set`nexample.go:1.1,1.10 1 0" }
                rust { '{"data":[{"totals":{"lines":{"count":1,"covered":0}}}]}' }
                powerShell { '<report><counter type="INSTRUCTION" covered="0" missed="1"/></report>' }
            }
            [IO.File]::WriteAllText($raw, $bad)
            foreach ($item in $data.rawReports) {
                if ($item.path -eq $name) { $item.sha256 = (Get-FileHash $raw -Algorithm SHA256).Hash.ToLowerInvariant() }
            }
            $data | ConvertTo-Json -Depth 12 | Set-Content $file -Encoding utf8
            { Merge-InterpretedTemplateEvidence @parameters } | Should -Throw
            # Restore the fixture so the next language is reached.
            switch ($language) {
                python { $good = '{"totals":{"num_statements":1,"missing_lines":0,"missing_branches":0}}' }
                go { $good = "mode: set`nexample.go:1.1,1.10 1 1" }
                rust { $good = '{"data":[{"totals":{"lines":{"count":1,"covered":1},"regions":{"count":1,"covered":1},"functions":{"count":1,"covered":1}}}]}' }
                powerShell { $good = '<report><counter type="INSTRUCTION" covered="1" missed="0"/></report>' }
            }
            [IO.File]::WriteAllText($raw, $good)
            foreach ($item in $data.rawReports) {
                if ($item.path -eq $name) { $item.sha256 = (Get-FileHash $raw -Algorithm SHA256).Hash.ToLowerInvariant() }
            }
            $data | ConvertTo-Json -Depth 12 | Set-Content $file -Encoding utf8
        }
    }

    It 'rejects reordered Flyway operations and a trailing LF in the database URL' {
        $file = Join-Path $root 'interpreted-template-12345-2-sql/report.json'
        $original = Get-Content $file -Raw
        foreach ($order in @(@(0,2,1), @(1,0,2), @(1,2,0), @(2,0,1), @(2,1,0))) {
            $data = $original | ConvertFrom-Json -AsHashtable
            $commands = $data.commands
            $data.commands = @($commands[$order[0]], $commands[$order[1]], $commands[$order[2]])
            $data | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
            { Merge-InterpretedTemplateEvidence @parameters } | Should -Throw '*Invalid Flyway operation order*'
        }
        $data = $original | ConvertFrom-Json -AsHashtable
        foreach ($command in $data.commands) { $command.arguments[2] += "`n" }
        $data | ConvertTo-Json -Depth 15 | Set-Content $file -Encoding utf8
        { Merge-InterpretedTemplateEvidence @parameters } | Should -Throw '*Invalid Flyway database identity*'
    }

    It 'rejects a missing Flyway validation and duplicate contracts' {
        $file = Join-Path $root 'interpreted-template-12345-2-sql/report.json'
        $data = Get-Content $file -Raw | ConvertFrom-Json -AsHashtable
        $data.commands = @($data.commands | Where-Object { $_.arguments[-1] -ne 'validate' })
        $data | ConvertTo-Json -Depth 12 | Set-Content $file -Encoding utf8
        { Merge-InterpretedTemplateEvidence @parameters } | Should -Throw
        $contracts = @(Import-Csv $script:contract)
        $duplicate = Join-Path $root 'duplicate.csv'
        @($contracts) + @($contracts[0]) | Export-Csv $duplicate -Encoding utf8
        $script:parameters.ContractPath = $duplicate
        { Merge-InterpretedTemplateEvidence @parameters } | Should -Throw '*Duplicate template contract*'
    }

    It 'handles object reports and unsupported contracts without claiming success' {
        $contracts = @(Import-Csv $script:contract)
        ($contracts | Where-Object path -eq 'templates/languages/python/pyproject.toml').required_metrics = 'unsupported'
        $duplicate = Join-Path $root 'changed.csv'
        $contracts | Export-Csv $duplicate -Encoding utf8
        $script:parameters.ContractPath = $duplicate
        $script:parameters.Report = [pscustomobject]@{ commit=$commit; runId='12345-2'; results=@(); failures=@(); status='partial' }
        $merged = Merge-InterpretedTemplateEvidence @parameters
        $merged.status | Should -Be 'partial'
        @($merged.failures | Where-Object Path -eq 'templates/languages/python/pyproject.toml').Count | Should -Be 1
    }
    It 'marks the report complete only when all selected contracts are present' {
        $first = Merge-InterpretedTemplateEvidence @parameters
        $selected = Join-Path $root 'selected.csv'
        $localPaths = @('templates/languages/go/coverage.ps1','templates/languages/rust/coverage.ps1')
        $selectedPaths = @($first.results.path) + $localPaths
        @(Import-Csv $script:contract | Where-Object { $_.path -in $selectedPaths }) | Export-Csv $selected -Encoding utf8
        $script:parameters.Report.results = @($localPaths | ForEach-Object { @{ path=$_ } })
        $script:parameters.ContractPath = $selected
        $merged = Merge-InterpretedTemplateEvidence @parameters
        $merged.status | Should -Be 'complete'
        $merged.failures.Count | Should -Be 0
    }

    It 'rejects non-directory roots and non-file reports' {
        $file = Join-Path $root 'plain-file'
        [IO.File]::WriteAllText($file, 'file')
        $script:parameters.ArtifactRoot = $file
        { Merge-InterpretedTemplateEvidence @parameters } | Should -Throw '*artifact root*'
        $script:parameters.ArtifactRoot = $root
        $reportFile = Join-Path $root 'interpreted-template-12345-2-lua/report.json'
        Move-Item $reportFile "$reportFile.backup"
        $null = New-Item -ItemType Directory -Path $reportFile
        { Merge-InterpretedTemplateEvidence @parameters } | Should -Throw '*Invalid interpreted report*'
    }

    It 'rejects missing raw reports, invalid test XML and missing contracts' {
        $dir = Join-Path $root 'interpreted-template-12345-2-python'
        $file = Join-Path $dir 'report.json'
        $original = Get-Content $file -Raw
        $data = $original | ConvertFrom-Json -AsHashtable
        $data.rawReports = @()
        $data | ConvertTo-Json -Depth 12 | Set-Content $file -Encoding utf8
        { Merge-InterpretedTemplateEvidence @parameters } | Should -Throw '*Missing interpreted raw report*'
        $data = $original | ConvertFrom-Json -AsHashtable
        $xml = Join-Path $dir 'results.xml'
        [IO.File]::WriteAllText($xml, '<testsuite><testcase><failure/></testcase></testsuite>')
        foreach ($item in $data.rawReports) {
            if ($item.path -eq 'results.xml') { $item.sha256 = (Get-FileHash $xml -Algorithm SHA256).Hash.ToLowerInvariant() }
        }
        $data | ConvertTo-Json -Depth 12 | Set-Content $file -Encoding utf8
        { Merge-InterpretedTemplateEvidence @parameters } | Should -Throw '*Python test results*'
        [IO.File]::WriteAllText($file, $original)
        [IO.File]::WriteAllText($xml, '<testsuite><testcase name="test"/></testsuite>')
        @(Import-Csv $script:contract | Where-Object path -ne 'templates/languages/python/pyproject.toml') | Export-Csv (Join-Path $root 'missing.csv') -Encoding utf8
        $script:parameters.ContractPath = Join-Path $root 'missing.csv'
        { Merge-InterpretedTemplateEvidence @parameters } | Should -Throw '*Missing interpreted template contract*'
    }

    It 'rejects failed PowerShell test reports even with matching hashes' {
        $dir = Join-Path $root 'interpreted-template-12345-2-powerShell'
        $file = Join-Path $dir 'report.json'
        $data = Get-Content $file -Raw | ConvertFrom-Json -AsHashtable
        $xml = Join-Path $dir 'results.xml'
        [IO.File]::WriteAllText($xml, '<test-results total="1"><test-case success="False"/></test-results>')
        foreach ($item in $data.rawReports) {
            if ($item.path -eq 'results.xml') { $item.sha256 = (Get-FileHash $xml -Algorithm SHA256).Hash.ToLowerInvariant() }
        }
        $data | ConvertTo-Json -Depth 12 | Set-Content $file -Encoding utf8
        { Merge-InterpretedTemplateEvidence @parameters } | Should -Throw '*PowerShell test results*'
    }
    It 'rejects a linked artifact root and linked artifact directory' -Skip:(-not $IsWindows) {
        $link = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Junction -Path $link -Target $root
        try {
            $script:parameters.ArtifactRoot = $link
            { Merge-InterpretedTemplateEvidence @parameters } | Should -Throw '*artifact root*'
        }
        finally { Remove-Item -LiteralPath $link -Force }
        $script:parameters.ArtifactRoot = $root
        $dir = Join-Path $root 'interpreted-template-12345-2-lua'
        $target = Join-Path $root 'real-lua'
        Move-Item $dir $target
        $null = New-Item -ItemType Junction -Path $dir -Target $target
        try { { Merge-InterpretedTemplateEvidence @parameters } | Should -Throw '*artifact directory*' }
        finally { Remove-Item -LiteralPath $dir -Force }
    }}
