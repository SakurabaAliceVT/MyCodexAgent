Set-StrictMode -Version Latest

function Merge-InterpretedTemplateEvidence {
    <#
    .SYNOPSIS
    Validate interpreted template artifacts and merge measured configuration evidence.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)]$Report,
        [Parameter(Mandatory)][string]$ArtifactRoot,
        [Parameter(Mandatory)][string]$EvidenceDirectory,
        [Parameter(Mandatory)][string]$ExpectedCommit,
        [Parameter(Mandatory)][string]$RunId,
        [Parameter(Mandatory)][int]$RunAttempt,
        [Parameter(Mandatory)][string]$ContractPath
    )

    $runKey = "$RunId-$RunAttempt"
    if ($ExpectedCommit -cnotmatch '^[0-9a-f]{40}$' -or $RunId -cnotmatch '^\d+$' -or $RunAttempt -lt 1 -or $Report.commit -cne $ExpectedCommit -or $Report.runId -cne $runKey) { throw 'Interpreted evidence identity mismatch.' }
    $root = Get-Item -LiteralPath $ArtifactRoot -Force -ErrorAction Stop
    if (-not $root.PSIsContainer -or ($root.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Invalid interpreted artifact root.' }
    $contracts = @(Import-Csv -LiteralPath $ContractPath)
    $contractMap = @{}
    foreach ($contract in $contracts) {
        if ($contractMap.ContainsKey($contract.path)) { throw 'Duplicate template contract.' }
        $contractMap[$contract.path] = $contract
    }
    $targets = @{
        python=@('pyproject.toml'); go=@('coverage.ps1'); rust=@('coverage.ps1','rustfmt.toml')
        lua=@('.luacheckrc','stylua.toml'); shellScript=@('.shellcheckrc')
        sql=@('flyway.conf'); powerShell=@('PSScriptAnalyzerSettings.psd1')
    }
    $requiredCommands = @{
        python=@('-m ruff check --config pyproject.toml src tests','-m ruff format --config pyproject.toml --check src tests','-m mypy --config-file pyproject.toml src tests','-m pytest -c pyproject.toml --cov-config=pyproject.toml --cov=src --cov-report=json:coverage.json --cov-report=term --junitxml=results.xml -o pythonpath=src')
        go=@('gofmt -l sample.go sample_test.go','go vet ./...','go test -coverprofile=coverage.out ./...','go tool cover -func=coverage.out','pwsh -NoProfile -File coverage.ps1')
        rust=@('cargo fmt --check -- --config-path rustfmt.toml','cargo clippy --all-targets --all-features -- -D warnings','pwsh -NoProfile -File coverage.ps1','cargo llvm-cov --json --output-path coverage.json')
        lua=@('stylua --config-path stylua.toml --check sample.lua test.lua','luacheck --config .luacheckrc sample.lua test.lua','lua test.lua')
        shellScript=@('bash -n sample.sh','bash -n test.sh','shellcheck -x sample.sh test.sh','bash test.sh')
        sql=@('flyway -configFiles=flyway.conf')
        powerShell=@('pwsh -NoProfile -File verify.ps1 -SettingsPath PSScriptAnalyzerSettings.psd1')
    }
    $newRows = @()
    $unverified = @()
    foreach ($language in $targets.Keys) {
        $directory = Join-Path $root.FullName "interpreted-template-$RunId-$RunAttempt-$language"
        $dirItem = Get-Item -LiteralPath $directory -Force -ErrorAction Stop
        if (-not $dirItem.PSIsContainer -or ($dirItem.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Invalid interpreted artifact directory.' }
        $reportPath = Join-Path $directory 'report.json'
        $reportItem = Get-Item -LiteralPath $reportPath -Force -ErrorAction Stop
        if ($reportItem.PSIsContainer -or ($reportItem.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Invalid interpreted report.' }
        $consumer = Get-Content -LiteralPath $reportPath -Raw -Encoding utf8 | ConvertFrom-Json -AsHashtable -ErrorAction Stop
        foreach ($field in @('commit','runId','runAttempt','language','tool','status','toolVersion')) { if ($consumer[$field] -isnot [string]) { throw "Invalid consumer identity type: $field" } }
        if ($consumer.commit -cne $ExpectedCommit -or $consumer.runId -cne $RunId -or [string]$consumer.runAttempt -cne [string]$RunAttempt -or $consumer.language -cne $language -or $consumer.tool -cne $language -or $consumer.status -cne 'passed' -or [string]::IsNullOrWhiteSpace([string]$consumer.toolVersion)) { throw "Interpreted report identity or execution failed: $language" }
        $applied = @($consumer.appliedTemplates)
        if (@($applied | Where-Object { $_ -isnot [string] }).Count -gt 0) { throw 'Invalid applied template path type.' }
        $expected = @($targets[$language] | ForEach-Object { "templates/languages/$language/$_" })
        if ($applied.Count -ne $expected.Count -or @(Compare-Object $expected $applied -CaseSensitive).Count -ne 0) { throw "Interpreted applied template mismatch: $language" }
        $commands = @($consumer.commands)
        if ($commands.Count -eq 0 -or @($commands | Where-Object { ($_['exitCode'] -isnot [int] -and $_['exitCode'] -isnot [long]) -or $_['exitCode'] -ne 0 }).Count -gt 0) { throw "Failed interpreted command: $language" }
        foreach ($command in $commands) {
            if ($command.arguments -isnot [array] -or $command.arguments.Count -eq 0) { throw "Invalid interpreted command arguments: $language" }
            foreach ($argument in $command.arguments) { if ($argument -isnot [string] -or $argument.Contains([char]0)) { throw "Invalid interpreted command arguments: $language" } }
        }
        $commandStrings = @($commands | ForEach-Object { $_.arguments -join [char]0 })
        $verifiedConfiguration = @{}
        if ($language -eq 'python') {
            foreach ($required in $requiredCommands.python) {
                $tokens = @($required -split ' ')
                $matchingCommands = @($commands | Where-Object {
                    $argv = $_.arguments
                    $exe = $argv[0].Replace('\','/')
                    $validExe = $exe -match '^(?:/|[A-Za-z]:/)(?:[^/;:*?"<>|]+/)*python(?:3(?:\.[0-9]+)?)?(?:\.exe)?$' -and @($exe -split '/' | Where-Object { $_ -in @('.','..') }).Count -eq 0
                    $validExe -and $argv.Count -eq ($tokens.Count + 1) -and (($argv[1..($argv.Count-1)] -join [char]0) -ceq ($tokens -join [char]0))
                })
                if ($matchingCommands.Count -ne 1) { throw "Required interpreted command missing: $language/$required" }
                if ($required -ceq '-m ruff check --config pyproject.toml src tests') { $verifiedConfiguration['pyproject.toml'] = $matchingCommands[0].arguments -join [char]0 }
            }
        }
        elseif ($language -eq 'sql') {
            foreach ($command in $commands) {
                $argv = $command.arguments
                if ($argv[0] -ceq 'flyway' -and -not ($argv.Count -eq 2 -and $argv[1] -ceq '-v') -and
                    ($argv.Count -ne 6 -or $argv[-1] -cnotin @('migrate','validate','info') -or $argv[1] -cne '-configFiles=flyway.conf' -or $argv[3] -cne '-user=sa' -or $argv[4] -cne '-password=')) { throw 'Invalid Flyway command.' }
            }
            $operations = @($commands | Where-Object { $_.arguments.Count -eq 6 -and $_.arguments[0] -ceq 'flyway' } | ForEach-Object { $_.arguments[5] })
            if (($operations -join ',') -cne 'migrate,validate,info') { throw 'Invalid Flyway operation order.' }
            $dbUrl = $null
            foreach ($operation in @('migrate','validate','info')) {
                $matchingCommands = @($commands | Where-Object { $_.arguments.Count -eq 6 -and $_.arguments[0] -ceq 'flyway' -and $_.arguments[1] -ceq '-configFiles=flyway.conf' -and $_.arguments[3] -ceq '-user=sa' -and $_.arguments[4] -ceq '-password=' -and $_.arguments[5] -ceq $operation })
                if ($matchingCommands.Count -ne 1) { throw "Missing Flyway operation: $operation" }
                $url = $matchingCommands[0].arguments[2]
                if ($url -cnotmatch '^-url=jdbc:h2:file:/tmp/mycodexagent-consumer-[A-Za-z0-9_-]+/database\z' -or @($url -split '/' | Where-Object { $_ -in @('.','..') }).Count -gt 0 -or ($null -ne $dbUrl -and $url -cne $dbUrl)) { throw 'Invalid Flyway database identity.' }
                $dbUrl = $url
                if ($operation -ceq 'migrate') { $verifiedConfiguration['flyway.conf'] = $matchingCommands[0].arguments -join [char]0 }
            }
        }
        else {
            foreach ($required in $requiredCommands[$language]) {
                $requiredTokens = ($required -split ' ') -join [char]0
                if (@($commandStrings | Where-Object { $_ -ceq $requiredTokens }).Count -lt 1) { throw "Required interpreted command missing: $language/$required" }
            }
        }
        switch ($language) {
            'rust' { $verifiedConfiguration['rustfmt.toml'] = @('cargo','fmt','--check','--','--config-path','rustfmt.toml') -join [char]0 }
            'lua' {
                $verifiedConfiguration['stylua.toml'] = @('stylua','--config-path','stylua.toml','--check','sample.lua','test.lua') -join [char]0
                $verifiedConfiguration['.luacheckrc'] = @('luacheck','--config','.luacheckrc','sample.lua','test.lua') -join [char]0
            }
            'shellScript' { $verifiedConfiguration['.shellcheckrc'] = @('shellcheck','-x','sample.sh','test.sh') -join [char]0 }
            'powerShell' { $verifiedConfiguration['PSScriptAnalyzerSettings.psd1'] = @('pwsh','-NoProfile','-File','verify.ps1','-SettingsPath','PSScriptAnalyzerSettings.psd1') -join [char]0 }
        }
        $rawReports = @($consumer.rawReports)
        if (@($rawReports | ForEach-Object path | Sort-Object -Unique).Count -ne $rawReports.Count) { throw "Duplicate interpreted raw report: $language" }
        foreach ($raw in $rawReports) {
            if ($raw -isnot [System.Collections.IDictionary] -or $raw['path'] -isnot [string] -or $raw['sha256'] -isnot [string]) { throw 'Invalid interpreted raw report reference.' }
            if ($raw.path -cnotin @('coverage.json','coverage.out','results.xml','coverage.xml') -or $raw.sha256 -notmatch '^[0-9a-f]{64}$') { throw 'Invalid interpreted raw report reference.' }
            $rawPath = Join-Path $directory $raw.path
            $item = Get-Item -LiteralPath $rawPath -Force -ErrorAction Stop
            if ($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or (Get-FileHash -LiteralPath $rawPath -Algorithm SHA256).Hash.ToLowerInvariant() -cne $raw.sha256) { throw "Interpreted raw report hash mismatch: $language" }
        }
        $requiredRaw = switch ($language) {
            'python' { @('coverage.json','results.xml') }
            'go' { @('coverage.out') }
            'rust' { @('coverage.json') }
            'powerShell' { @('coverage.xml','results.xml') }
        }
        $rawNames = @($rawReports | ForEach-Object path)
        foreach ($name in @($requiredRaw)) {
            if ($name -notin $rawNames) { throw "Missing interpreted raw report: $language/$name" }
        }
        if ($language -eq 'python') {
            $totals = (Get-Content (Join-Path $directory 'coverage.json') -Raw | ConvertFrom-Json -AsHashtable).totals
            foreach ($field in @('num_statements','missing_lines','missing_branches')) { if ($totals[$field] -isnot [int] -and $totals[$field] -isnot [long]) { throw 'Invalid Python coverage counter.' } }
            if ($totals.num_statements -lt 1 -or $totals.missing_lines -ne 0 -or $totals.missing_branches -ne 0) { throw 'Incomplete Python coverage.' }
            $tests = [xml](Get-Content (Join-Path $directory 'results.xml') -Raw)
            if ($tests.SelectNodes('//testcase').Count -lt 1 -or $tests.SelectNodes('//failure|//error|//skipped').Count -gt 0) { throw 'Invalid Python test results.' }
        }
        elseif ($language -eq 'rust') {
            $totals = (Get-Content (Join-Path $directory 'coverage.json') -Raw | ConvertFrom-Json -AsHashtable).data[0].totals
            foreach ($metric in @('lines','regions','functions')) {
                foreach ($field in @('count','covered')) { if ($totals[$metric][$field] -isnot [int] -and $totals[$metric][$field] -isnot [long]) { throw "Invalid Rust coverage counter: $metric" } }
                if ($totals[$metric].count -lt 1 -or $totals[$metric].covered -ne $totals[$metric].count) { throw "Incomplete Rust coverage: $metric" }
            }
        }
        elseif ($language -eq 'go') {
            $coverageProfile = @(Get-Content (Join-Path $directory 'coverage.out'))
            if ($coverageProfile.Count -lt 2 -or $coverageProfile[0] -notmatch '^mode: (set|count|atomic)$' -or @($coverageProfile[1..($coverageProfile.Count-1)] | Where-Object { $_ -notmatch ' [1-9][0-9]*$' }).Count -gt 0) { throw 'Incomplete Go coverage.' }
        }
        elseif ($language -eq 'powerShell') {
            $tests = [xml](Get-Content (Join-Path $directory 'results.xml') -Raw)
            if ($tests.DocumentElement.GetAttribute('total') -notmatch '^[1-9][0-9]*$' -or $tests.SelectNodes('//test-case[@success="False"]').Count -gt 0) { throw 'Invalid PowerShell test results.' }
            $coverage = [xml](Get-Content (Join-Path $directory 'coverage.xml') -Raw)
            $instructions = $coverage.SelectSingleNode('/report/counter[@type="INSTRUCTION"]')
            if (-not $instructions -or [int]$instructions.GetAttribute('covered') -lt 1 -or [int]$instructions.GetAttribute('missed') -ne 0) { throw 'Incomplete PowerShell coverage.' }
        }
        foreach ($listName in @('configurationChecks','scriptCoverageChecks')) {
            foreach ($entry in @($consumer[$listName])) {
                if ($null -ne $entry -and ($entry -isnot [System.Collections.IDictionary] -or $entry['path'] -isnot [string] -or $entry['sha256'] -isnot [string])) { throw 'Invalid interpreted source identity.' }
            }
        }
        foreach ($path in $applied) {
            if (-not $contractMap.ContainsKey($path)) { throw "Missing interpreted template contract: $path" }
            $contract = $contractMap[$path]
            if ($language -in @('go','rust') -and $path -ceq "templates/languages/$language/coverage.ps1" -and $contract.method_id -ceq 'application-quality') {
                foreach ($name in @('coverage.xml','results.xml')) {
                    if ($name -notin $rawNames) { throw "Missing script coverage report: $language/$name" }
                }
                $checks = @($consumer.scriptCoverageChecks | Where-Object { $_.path -ceq $path })
                $sourceBytes = [IO.File]::ReadAllBytes((Join-Path ([IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))) $path))
                $normalizedBytes = [Text.Encoding]::UTF8.GetBytes([Text.Encoding]::UTF8.GetString($sourceBytes).Replace("`r`n", "`n"))
                $sourceHash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($normalizedBytes)).ToLowerInvariant()
                if ($checks.Count -ne 1 -or $checks[0].sha256 -cnotin @($sourceHash, (Get-FileHash -LiteralPath (Join-Path ([IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))) $path) -Algorithm SHA256).Hash.ToLowerInvariant())) { throw "Script coverage source mismatch: $path" }
                $index = $checks[0].commandIndex
                if (($index -isnot [int] -and $index -isnot [long]) -or $index -lt 0 -or $index -ge $commands.Count -or
                    (($commands[$index].arguments.Count -ne 8) -or (($commands[$index].arguments[0..6] -join [char]0) -cne (@('pwsh','-NoProfile','-File','verify-coverage.ps1','-Language',$language,'-TestPath') -join [char]0)) -or [IO.Path]::GetFileName($commands[$index].arguments[7]) -cne 'InterpretedCoverage.Tests.ps1')) {
                    throw "Script coverage command mismatch: $path"
                }
                $coverage = [xml](Get-Content (Join-Path $directory 'coverage.xml') -Raw)
                $sources = @($coverage.SelectNodes('/report/package/sourcefile'))
                if ($sources.Count -ne 1 -or $sources[0].GetAttribute('name') -cne 'coverage.ps1') { throw "Invalid script coverage source: $path" }
                $tests = [xml](Get-Content (Join-Path $directory 'results.xml') -Raw)
                $total = 0
                if (-not [int]::TryParse($tests.DocumentElement.GetAttribute('total'), [ref]$total) -or $total -lt 1) { throw "Invalid script test count: $path" }
                foreach ($attribute in @('errors','failures','skipped','not-run','invalid','inconclusive')) {
                    if ($tests.DocumentElement.GetAttribute($attribute) -ne '0') { throw "Failed script tests: $path" }
                }
                $metrics = [ordered]@{ testsDiscovered=$total; testsRun=$total; testsPassed=$total; testsFailed=0 }
                foreach ($pair in @(@('INSTRUCTION','Instructions'),@('LINE','Lines'),@('METHOD','Methods'))) {
                    $counter = $coverage.SelectSingleNode("/report/counter[@type='$($pair[0])']")
                    if (-not $counter) { throw "Missing script coverage counter: $path" }
                    $covered = [int]$counter.GetAttribute('covered')
                    $missed = [int]$counter.GetAttribute('missed')
                    if ($covered -lt 1 -or $missed -ne 0) { throw "Incomplete script coverage: $path/$($pair[0])" }
                    $metrics["coverage$($pair[1])Covered"] = $covered
                    $metrics["coverage$($pair[1])Total"] = $covered + $missed
                }
                $required = @($contract.required_metrics -split ';')
                if ($required.Count -ne $metrics.Count -or @(Compare-Object ($required | Sort-Object) @($metrics.Keys | Sort-Object)).Count -ne 0) {
                    throw "Unsupported script coverage contract: $path"
                }
                $digest = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($path))).ToLowerInvariant()
                $relative = "raw/interpreted-$digest.json"
                $null = New-Item -ItemType Directory -Path (Join-Path $EvidenceDirectory 'raw') -Force
                $rawPath = Join-Path $EvidenceDirectory $relative
                $record = [ordered]@{ path=$path; commit=$ExpectedCommit; runId=$runKey; methodId='application-quality'; tool=$language; toolVersion=$consumer.toolVersion; result='pass'; metrics=$metrics; sourceReportSha256=(Get-FileHash -LiteralPath $reportPath -Algorithm SHA256).Hash.ToLowerInvariant(); sourceRawReports=$rawReports }
                [IO.File]::WriteAllText($rawPath, ($record | ConvertTo-Json -Depth 15), [Text.UTF8Encoding]::new($false))
                $newRows += [pscustomobject]@{ path=$path; commit=$ExpectedCommit; runId=$runKey; methodId='application-quality'; tool=$language; toolVersion=$consumer.toolVersion; result='pass'; metrics=$metrics; rawReport=@{ path=$relative; sha256=(Get-FileHash -LiteralPath $rawPath -Algorithm SHA256).Hash.ToLowerInvariant() } }
                continue
            }
            if ($contract.method_id -cne 'consumer-configuration') {
                # Project coverage does not measure coverage of the PowerShell script itself.
                continue
            }
            $required = @($contract.required_metrics -split ';')
            $configMetrics = @('syntaxParsePassed','consumerLoadPassed','consumerAssertionsPassed','consumerAssertionsFailed')
            if ($required.Count -ne $configMetrics.Count -or @(Compare-Object ($required | Sort-Object) ($configMetrics | Sort-Object)).Count -ne 0) { $unverified += $path; continue }
            $checks = @($consumer.configurationChecks | Where-Object { $_.path -ceq $path })
            if ($checks.Count -ne 1) { throw "Missing or duplicate interpreted configuration check: $path" }
            $check = $checks[0]
            $index = $check.commandIndex
            $repositoryRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
            $sourceBytes = [IO.File]::ReadAllBytes((Join-Path $repositoryRoot $path))
            $normalizedBytes = [Text.Encoding]::UTF8.GetBytes([Text.Encoding]::UTF8.GetString($sourceBytes).Replace("`r`n", "`n"))
            $sourceHash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($normalizedBytes)).ToLowerInvariant()
            if ($check.sha256 -cnotin @($sourceHash, (Get-FileHash -LiteralPath (Join-Path $repositoryRoot $path) -Algorithm SHA256).Hash.ToLowerInvariant()) -or $check.syntaxParsed -isnot [bool] -or -not $check.syntaxParsed -or
                (($check['assertionsPassed'] -isnot [int] -and $check['assertionsPassed'] -isnot [long]) -or $check['assertionsPassed'] -ne 1) -or ($index -isnot [int] -and $index -isnot [long]) -or
                $index -lt 0 -or $index -ge $commands.Count -or $commands[$index].exitCode -ne 0 -or
                -not $verifiedConfiguration.ContainsKey([IO.Path]::GetFileName($path)) -or
                ($commands[$index].arguments -join [char]0) -cne $verifiedConfiguration[[IO.Path]::GetFileName($path)]) {
                throw "Interpreted configuration check does not match its source and consumer: $path"
            }
            $probe = $check.invalidConfigProbe
            if (-not $probe -or $probe.arguments -isnot [array] -or @($probe.arguments | Where-Object { $_ -isnot [string] -or $_.Contains([char]0) }).Count -gt 0 -or ($probe.exitCode -isnot [int] -and $probe.exitCode -isnot [long]) -or $probe.exitCode -le 0 -or
                (@($probe.arguments) -join [char]0) -cne (@($commands[$index].arguments) -join [char]0) -or
                [string]$probe.output -notmatch '(?i)error|invalid|failed|parse|unknown|unsupported') {
                throw "Interpreted configuration negative control failed: $path"
            }
            $metrics = [ordered]@{ syntaxParsePassed=[int]$check.syntaxParsed; consumerLoadPassed=1; consumerAssertionsPassed=[int]$check.assertionsPassed; consumerAssertionsFailed=0 }
            $digest = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($path))).ToLowerInvariant()
            $relative = "raw/interpreted-$digest.json"
            $null = New-Item -ItemType Directory -Path (Join-Path $EvidenceDirectory 'raw') -Force
            $rawPath = Join-Path $EvidenceDirectory $relative
            $record = [ordered]@{ path=$path; commit=$ExpectedCommit; runId=$runKey; methodId='consumer-configuration'; tool=$language; toolVersion=$consumer.toolVersion; result='pass'; metrics=$metrics; sourceReportSha256=(Get-FileHash -LiteralPath $reportPath -Algorithm SHA256).Hash.ToLowerInvariant(); sourceRawReports=$rawReports }
            [IO.File]::WriteAllText($rawPath, ($record | ConvertTo-Json -Depth 15), [Text.UTF8Encoding]::new($false))
            $newRows += [pscustomobject]@{ path=$path; commit=$ExpectedCommit; runId=$runKey; methodId='consumer-configuration'; tool=$language; toolVersion=$consumer.toolVersion; result='pass'; metrics=$metrics; rawReport=@{ path=$relative; sha256=(Get-FileHash -LiteralPath $rawPath -Algorithm SHA256).Hash.ToLowerInvariant() } }
        }
    }
    $merged = [ordered]@{}
    if ($Report -is [System.Collections.IDictionary]) { foreach ($key in $Report.Keys) { $merged[$key] = $Report[$key] } }
    else { foreach ($property in $Report.PSObject.Properties) { $merged[$property.Name] = $property.Value } }
    $paths = @($newRows | ForEach-Object path)
    $replaced = $paths + $unverified
    $merged.results = @($Report.results | Where-Object { $_.path -cnotin $replaced }) + $newRows
    $merged.failures = @($Report.failures | Where-Object { $_.Path -cnotin $replaced })
    foreach ($path in $unverified) { $merged.failures += [pscustomobject]@{ Path=$path; Reason='Unsupported interpreted configuration contract.' } }
    $expectedPaths = @($contracts | ForEach-Object path | Sort-Object -Unique)
    $actualPaths = @($merged.results | ForEach-Object path)
    $merged.status = if ($expectedPaths.Count -gt 0 -and $expectedPaths.Count -eq $contracts.Count -and $actualPaths.Count -eq $expectedPaths.Count -and @($actualPaths | Sort-Object -Unique).Count -eq $expectedPaths.Count -and @(Compare-Object $expectedPaths @($actualPaths | Sort-Object -Unique) -CaseSensitive).Count -eq 0 -and $merged.failures.Count -eq 0) { 'complete' } else { 'partial' }
    return $merged
}

Export-ModuleMember -Function Merge-InterpretedTemplateEvidence
