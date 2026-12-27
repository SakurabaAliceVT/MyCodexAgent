BeforeAll {
    function Get-RequiredChecksGate([string]$workflow) {
        $workflow = $workflow.Replace("`r`n", "`n")
        $marker = '      - name: Require successful jobs and matching evidence'
        $section = $workflow.Substring($workflow.IndexOf($marker, [StringComparison]::Ordinal))
        $run = $section.Substring($section.IndexOf("        run: |`n", [StringComparison]::Ordinal) + "        run: |`n".Length)
        $run = ($run -split "`n" | ForEach-Object { if ($_.StartsWith('          ')) { $_.Substring(10) } else { $_ } }) -join "`n"
        # Preserve the gate logic while replacing its process exit with a catchable failure.
        $end = 'if ($Failed.Count -gt 0) { $Failed | ForEach-Object { [Console]::Error.WriteLine($_) }; exit 1 }'
        if (-not $run.Contains($end)) { throw 'Required checks gate terminator was not found.' }
        return [scriptblock]::Create($run.Replace($end, 'if ($Failed.Count -gt 0) { throw ($Failed -join "; ") }'))
    }
    $workflow = Get-Content -LiteralPath (Join-Path $PSScriptRoot '../.github/workflows/quality.yml') -Raw
    $script:gate = Get-RequiredChecksGate $workflow
    $script:environmentNames = @('TARGET_SHA', 'RUN_ID', 'RUN_ATTEMPT', 'REPOSITORY_VALIDATION_RESULT', 'POWERSHELL_TESTS_RESULT', 'STATIC_ANALYSIS_RESULT', 'WEB_TEMPLATE_VERIFICATION_RESULT', 'INTERPRETED_TEMPLATE_SMOKE_RESULT', 'COMPILED_TEMPLATE_SMOKE_RESULT', 'TEMPLATE_IGNORE_CONSUMER_RESULT')
    $script:oldEnvironment = @{}
    foreach ($name in $script:environmentNames) { $script:oldEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process') }
    $env:TARGET_SHA = 'a' * 40
    $env:RUN_ID = '12345'
    $env:RUN_ATTEMPT = '2'
    foreach ($name in $script:environmentNames | Where-Object { $_ -like '*_RESULT' }) { [Environment]::SetEnvironmentVariable($name, 'success', 'Process') }

    function Write-GateJson($path, $value) { $value | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $path -Encoding utf8 }
    function Invoke-Gate { & $script:gate | Out-Null }
}

AfterAll {
    foreach ($name in $script:environmentNames) { [Environment]::SetEnvironmentVariable($name, $script:oldEnvironment[$name], 'Process') }
}

Describe 'Required checks inline artifact gate' {
    BeforeEach {
        $script:oldLocation = Get-Location
        $root = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        Set-Location $root
        foreach ($job in @('repository-validation', 'powershell-tests', 'static-analysis', 'template-ignore-consumer')) {
            $dir = Join-Path $root "quality-evidence-artifacts/quality-12345-2-$job"
            New-Item -ItemType Directory -Path $dir -Force | Out-Null
            'evidence' | Set-Content (Join-Path $dir 'evidence.txt')
            $metadata = @{ schemaVersion=1; targetCommit=$env:TARGET_SHA; runId='12345'; runAttempt=2; job=$job; result='success'; validationStep='success'; evidence=@('evidence.txt') }
            Write-GateJson (Join-Path $dir 'run.json') $metadata
        }
        $script:consumerDir = Join-Path $root 'quality-evidence-artifacts/quality-12345-2-template-ignore-consumer'
        'raw report' | Set-Content (Join-Path $script:consumerDir 'results.tsv')
        $hash = (Get-FileHash (Join-Path $script:consumerDir 'results.tsv')).Hash.ToLowerInvariant()
        $rows = @(1..20 | ForEach-Object { @{ path="path$_"; commit=$env:TARGET_SHA; runId='12345'; runAttempt=2; methodId='ignore-semantics'; result='pass'; metrics=@{ ignoredPathsExpected=2; ignoredPathsObserved=2; retainedPathsExpected=1; retainedPathsObserved=1; unexpectedTrackedPaths=0 }; rawReport=@{ path='results.tsv'; sha256=$hash } } })
        $script:report = @{ schemaVersion=1; status='complete'; commit=$env:TARGET_SHA; runId='12345'; runAttempt=2; results=$rows }
        $script:meta = @{ schemaVersion=1; targetCommit=$env:TARGET_SHA; runId='12345'; runAttempt=2; job='template-ignore-consumer'; result='success'; validationStep='success'; evidence=@('evidence.txt') }
        $script:reportPath = Join-Path $script:consumerDir 'ignore-evidence.json'
        $script:metaPath = Join-Path $script:consumerDir 'run.json'
        Write-GateJson $script:reportPath $script:report
    }
    AfterEach { Set-Location $script:oldLocation }

    It 'accepts a complete artifact with the producer JSON types' {
        { Invoke-Gate } | Should -Not -Throw
    }

    It 'extracts and executes the gate with LF and CRLF workflow input' {
        $source = (Get-Content -LiteralPath (Join-Path $PSScriptRoot '../.github/workflows/quality.yml') -Raw).Replace("`r`n", "`n")
        foreach ($inputText in @($source, $source.Replace("`n", "`r`n"))) {
            $extracted = Get-RequiredChecksGate $inputText
            { & $extracted | Out-Null } | Should -Not -Throw
        }
    }

    It 'rejects missing and non-integer numeric fields throughout the artifacts' {
        $cases = @(
            @{ scope='meta'; field='schemaVersion' }, @{ scope='meta'; field='runAttempt' },
            @{ scope='report'; field='schemaVersion' }, @{ scope='report'; field='runAttempt' },
            @{ scope='row'; field='runAttempt' },
            @{ scope='metrics'; field='ignoredPathsExpected' }, @{ scope='metrics'; field='ignoredPathsObserved' },
            @{ scope='metrics'; field='retainedPathsExpected' }, @{ scope='metrics'; field='retainedPathsObserved' },
            @{ scope='metrics'; field='unexpectedTrackedPaths' }
        )
        foreach ($case in $cases) {
            foreach ($kind in @('missing', 'null', 'boolean', 'array', 'string', 'float')) {
                $m = $script:meta | ConvertTo-Json -Depth 20 | ConvertFrom-Json -AsHashtable
                $r = $script:report | ConvertTo-Json -Depth 20 | ConvertFrom-Json -AsHashtable
                $target = switch ($case.scope) { 'meta' { $m } 'report' { $r } 'row' { $r.results[0] } 'metrics' { $r.results[0].metrics } }
                $original = $target[$case.field]
                switch ($kind) {
                    'missing' { $target.Remove($case.field) }
                    'null' { $target[$case.field] = $null }
                    'boolean' { $target[$case.field] = $true }
                    'array' { $target[$case.field] = @() }
                    'string' { $target[$case.field] = [string]$original }
                    'float' { $target[$case.field] = [double]$original + 0.5 }
                }
                Write-GateJson $script:metaPath $m
                Write-GateJson $script:reportPath $r
                try { Invoke-Gate; throw "Gate accepted $($case.scope).$($case.field) as $kind" } catch { if ($_.Exception.Message -like 'Gate accepted*') { throw } }
            }
        }
    }

    It 'rejects missing and non-string identity, status, path, and hash fields' {
        $cases = @(
            @{ scope='meta'; fields=@('targetCommit','runId','job','result','validationStep') },
            @{ scope='report'; fields=@('status','commit','runId') },
            @{ scope='row'; fields=@('path','commit','runId','methodId','result') },
            @{ scope='raw'; fields=@('path','sha256') }
        )
        foreach ($case in $cases) { foreach ($field in $case.fields) { foreach ($kind in @('missing', 'null', 'boolean', 'array', 'empty')) {
            $m = $script:meta | ConvertTo-Json -Depth 20 | ConvertFrom-Json -AsHashtable
            $r = $script:report | ConvertTo-Json -Depth 20 | ConvertFrom-Json -AsHashtable
            $target = switch ($case.scope) { 'meta' { $m } 'report' { $r } 'row' { $r.results[0] } 'raw' { $r.results[0].rawReport } }
            switch ($kind) { 'missing' { $target.Remove($field) } 'null' { $target[$field]=$null } 'boolean' { $target[$field]=$true } 'array' { $target[$field]=@() } 'empty' { $target[$field]='' } }
            Write-GateJson $script:metaPath $m
            Write-GateJson $script:reportPath $r
            try { Invoke-Gate; throw "Gate accepted $($case.scope).$field as $kind" } catch { if ($_.Exception.Message -like 'Gate accepted*') { throw } }
        } } }
    }

    It 'accepts unambiguous nested relative evidence paths' {
        $nested = Join-Path $script:consumerDir 'reports/nested'
        New-Item -ItemType Directory -Path $nested -Force | Out-Null
        'data' | Set-Content (Join-Path $nested 'result.txt')
        $script:meta.evidence = @('reports/nested/result.txt', 'reports/')
        Write-GateJson $script:metaPath $script:meta
        { Invoke-Gate } | Should -Not -Throw
    }

    It 'rejects traversal, absolute, and ambiguous evidence paths' {
        $invalid = @(
            '../evidence.txt', 'reports/../evidence.txt', './evidence.txt', 'reports/./file.txt',
            '/evidence.txt', 'C:/evidence.txt', 'C:evidence.txt', '//server/share/file.txt',
            '\\server\share\file.txt', 'reports\file.txt', 'reports//file.txt',
            'reports//', 'reports/ /file.txt', 'reports/file.txt.', 'reports/file.txt ', 'reports/file.txt:stream'
        )
        foreach ($path in $invalid) {
            $script:meta.evidence = @($path)
            Write-GateJson $script:metaPath $script:meta
            { Invoke-Gate } | Should -Throw '*Validation evidence path is invalid*' -Because "the path $path must be rejected before filesystem lookup"
        }
    }

    It 'rejects malformed evidence lists and paths' {
        foreach ($value in @($null, $true, 'evidence.txt', @(), @($true), @(''))) {
            $m = $script:meta | ConvertTo-Json -Depth 20 | ConvertFrom-Json -AsHashtable
            $m.evidence = $value
            Write-GateJson $script:metaPath $m
            { Invoke-Gate } | Should -Throw
        }
    }
}
