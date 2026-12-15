BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '../scripts/TemplateIgnoreArtifact.psm1') -Force
    $script:contract = Join-Path $PSScriptRoot '../docs/verification/templateVerificationContracts.csv'
}

Describe 'Linux ignore artifact import' {
    BeforeEach {
        $root = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $artifact = Join-Path $root 'artifact'
        $evidence = Join-Path $root 'evidence'
        $null = New-Item -ItemType Directory -Path $artifact -Force
        $commit = 'a' * 40
        $run = '12345'
        $attempt = 2
        $rows = @()
        $lines = @()
        foreach ($entry in @(Import-Csv $script:contract | Where-Object method_id -eq 'ignore-semantics')) {
            $docker = $entry.path.EndsWith('.dockerignore')
            $method = if ($docker) { 'docker-context-copy' } else { 'git-check-ignore' }
            $tool = if ($docker) { 'Docker Engine' } else { 'Git' }
            $lines += "$($entry.path)|$method|1.0|2|2|1|1"
            $rows += @{ path=$entry.path; commit=$commit; runId=$run; runAttempt=$attempt; methodId='ignore-semantics'; method=$method; tool=$tool; toolVersion='1.0'; result='pass'; metrics=@{ ignoredPathsExpected=2; ignoredPathsObserved=2; retainedPathsExpected=1; retainedPathsObserved=1; unexpectedTrackedPaths=0 } }
        }
        [IO.File]::WriteAllLines((Join-Path $artifact 'results.tsv'), $lines, [Text.UTF8Encoding]::new($false))
        $hash = (Get-FileHash (Join-Path $artifact 'results.tsv') -Algorithm SHA256).Hash.ToLowerInvariant()
        foreach ($row in $rows) { $row.rawReport = @{ path='results.tsv'; sha256=$hash } }
        $report = @{ schemaVersion=1; status='complete'; commit=$commit; runId=$run; runAttempt=$attempt; results=$rows }
        $meta = @{ schemaVersion=1; targetCommit=$commit; runId=$run; runAttempt=$attempt; job='template-ignore-consumer'; result='success'; validationStep='success' }
        $report | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $artifact 'ignore-evidence.json') -Encoding utf8
        $meta | ConvertTo-Json | Set-Content (Join-Path $artifact 'run.json') -Encoding utf8
        $script:parameters = @{ ArtifactDirectory=$artifact; EvidenceDirectory=$evidence; ExpectedCommit=$commit; RunId=$run; RunAttempt=$attempt; ContractPath=$script:contract }
    }

    It 'imports every contract as a hashed canonical result' {
        $results = @(Import-TemplateIgnoreArtifact @parameters)
        $results.Count | Should -Be $rows.Count
        foreach ($result in $results) {
            $result.runId | Should -Be '12345-2'
            (Get-FileHash (Join-Path $evidence $result.rawReport.path) -Algorithm SHA256).Hash.ToLowerInvariant() | Should -Be $result.rawReport.sha256
        }
    }
    It 'rejects modified raw data' {
        Add-Content (Join-Path $artifact 'results.tsv') 'tampered'
        { Import-TemplateIgnoreArtifact @parameters } | Should -Throw
    }
    It 'rejects a different workflow attempt' {
        $script:parameters.RunAttempt = 3
        { Import-TemplateIgnoreArtifact @parameters } | Should -Throw
    }
    It 'rejects report metrics inconsistent with the TSV' {
        $report.results[0].metrics.ignoredPathsObserved = 0
        $report | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $artifact 'ignore-evidence.json') -Encoding utf8
        { Import-TemplateIgnoreArtifact @parameters } | Should -Throw
    }
    It 'rejects invalid workflow identifiers and non-directory artifacts' {
        $script:parameters.ExpectedCommit = 'invalid'
        { Import-TemplateIgnoreArtifact @parameters } | Should -Throw '*Invalid workflow identity*'
        $script:parameters.ExpectedCommit = $commit
        $script:parameters.RunId = 'invalid'
        { Import-TemplateIgnoreArtifact @parameters } | Should -Throw '*Invalid workflow identity*'
        $script:parameters.RunId = $run
        $script:parameters.RunAttempt = 0
        { Import-TemplateIgnoreArtifact @parameters } | Should -Throw '*Invalid workflow identity*'
        $script:parameters.RunAttempt = $attempt
        $script:parameters.ArtifactDirectory = Join-Path $artifact 'run.json'
        { Import-TemplateIgnoreArtifact @parameters } | Should -Throw '*plain directory*'
    }
    It 'rejects a directory in place of an artifact file' {
        $path = Join-Path $artifact 'run.json'
        Remove-Item -LiteralPath $path
        $null = New-Item -ItemType Directory -Path $path
        { Import-TemplateIgnoreArtifact @parameters } | Should -Throw '*plain files*'
    }
    It 'rejects a report bound to a different commit' {
        $report.commit = 'b' * 40
        $report | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $artifact 'ignore-evidence.json') -Encoding utf8
        { Import-TemplateIgnoreArtifact @parameters } | Should -Throw '*report identity mismatch*'
    }
    It 'rejects malformed TSV records, counters and failed assertions' {
        $tsv = Join-Path $artifact 'results.tsv'
        $original = @(Get-Content -LiteralPath $tsv)
        $invalid = @(
            @{ value='invalid'; error='Invalid ignore TSV record' }
            @{ value=($original[0] -replace '\|2\|2\|1\|1$', '|bad|2|1|1'); error='Invalid ignore TSV counter' }
            @{ value=($original[0] -replace '\|2\|2\|1\|1$', '|2|1|1|1'); error='Ignore TSV assertions failed' }
        )
        foreach ($case in $invalid) {
            $changed = @($original)
            $changed[0] = $case.value
            [IO.File]::WriteAllLines($tsv, [string[]]$changed)
            { Import-TemplateIgnoreArtifact @parameters } | Should -Throw "*$($case.error)*"
        }
    }
    It 'rejects unexpected targets and mismatched report records' {
        $originalPath = $report.results[0].path
        $report.results[0].path = 'unexpected/path'
        $report | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $artifact 'ignore-evidence.json') -Encoding utf8
        { Import-TemplateIgnoreArtifact @parameters } | Should -Throw '*Unexpected ignore report target*'
        $report.results[0].path = $originalPath
        $report.results[0].toolVersion = 'incorrect'
        $report | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $artifact 'ignore-evidence.json') -Encoding utf8
        { Import-TemplateIgnoreArtifact @parameters } | Should -Throw '*record does not match*'
    }
    It 'rejects a mismatched local identity and supports object reports' {
        $all = @(Import-Csv $script:contract)
        $other = @($all | Where-Object method_id -ne 'ignore-semantics' | ForEach-Object { [pscustomobject]@{ path=$_.path } })
        $local = [pscustomobject]@{ schemaVersion=1; commit='wrong'; runId='12345-2'; results=$other; failures=@() }
        $mergeParameters = @{ Report=$local; ArtifactDirectory=$artifact; EvidenceDirectory=$evidence; ExpectedCommit=$commit; RunId=$run; RunAttempt=$attempt; ContractPath=$script:contract }
        { Merge-TemplateIgnoreEvidence @mergeParameters } | Should -Throw '*Local evidence identity mismatch*'
        $local.commit = $commit
        (Merge-TemplateIgnoreEvidence @mergeParameters).status | Should -Be 'complete'
    }
    It 'replaces ignore failures and completes only for exact contract coverage' {
        $all = @(Import-Csv $script:contract)
        $other = @($all | Where-Object method_id -ne 'ignore-semantics' | ForEach-Object { @{ path=$_.path } })
        $report = @{ schemaVersion=1; status='partial'; commit=$commit; runId='12345-2'; results=$other; failures=@(@{ Path=$rows[0].path; Reason='Windows lacks Docker' }) }
        $mergeParameters = @{ Report=$report; ArtifactDirectory=$artifact; EvidenceDirectory=$evidence; ExpectedCommit=$commit; RunId=$run; RunAttempt=$attempt; ContractPath=$script:contract }
        $merged = Merge-TemplateIgnoreEvidence @mergeParameters
        $merged.status | Should -Be 'complete'
        $merged.results.Count | Should -Be $all.Count
        $merged.failures.Count | Should -Be 0
        $report.results = @($other | Select-Object -Skip 1)
        (Merge-TemplateIgnoreEvidence @mergeParameters).status | Should -Be 'partial'
    }
}
