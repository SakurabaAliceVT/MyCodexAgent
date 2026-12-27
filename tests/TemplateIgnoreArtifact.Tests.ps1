BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '../scripts/TemplateIgnoreArtifact.psm1') -Force
    $script:contract = Join-Path $PSScriptRoot '../docs/verification/templateVerificationContracts.csv'
}

Describe 'Dockerfile consumer artifact' {
    BeforeEach {
        $repo = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $source = 'docs/verification/samples/frameworks/docker/Dockerfile'
        $null = New-Item -ItemType Directory -Path (Split-Path (Join-Path $repo $source)) -Force
        [IO.File]::WriteAllText((Join-Path $repo $source), "FROM scratch`r`nCOPY . /context/`r`n")
        $contract = Join-Path $repo 'docs/verification/contracts.csv'
        "path,method_id`n$source,consumer-configuration" | Set-Content $contract
        $artifact = Join-Path $repo 'artifact'
        $null = New-Item -ItemType Directory -Path $artifact
        $commit = 'a' * 40
        $hash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes("FROM scratch`nCOPY . /context/`n"))).ToLowerInvariant()
        $data = @{ schemaVersion=1; path=$source; commit=$commit; runId='123'; runAttempt=1; toolVersion='27'; sourceSha256=$hash; buildExitCode=0; assertions=@{'context/visible.txt'=$true; 'context/Dockerfile'=$true} }
        $resultFile = Join-Path $artifact 'dockerfile-results.json'
        $data | ConvertTo-Json -Depth 5 | Set-Content $resultFile
        $script:dockerImport = @{ ArtifactDirectory=$artifact; EvidenceDirectory=(Join-Path $repo 'evidence'); ExpectedCommit=$commit; RunId='123'; RunAttempt=1; ContractPath=$contract }
    }

    It 'imports a successful build bound to normalized source bytes' {
        $argsForImport = $script:dockerImport
        $result = Import-DockerfileArtifact @argsForImport
        $result.methodId | Should -Be 'consumer-configuration'
        $result.metrics.consumerAssertionsPassed | Should -Be 2
        (Get-FileHash (Join-Path $argsForImport.EvidenceDirectory $result.rawReport.path) -Algorithm SHA256).Hash.ToLowerInvariant() | Should -Be $result.rawReport.sha256
    }

    It 'rejects changed source identity or failed builds' {
        $argsForImport = $script:dockerImport
        foreach ($value in @($null, $true, '1', 1.5)) {
            $data.schemaVersion = $value
            $data | ConvertTo-Json -Depth 5 | Set-Content $resultFile
            { Import-DockerfileArtifact @argsForImport } | Should -Throw
        }
        $data.Remove('schemaVersion')
        $data | ConvertTo-Json -Depth 5 | Set-Content $resultFile
        { Import-DockerfileArtifact @argsForImport } | Should -Throw
        $data.schemaVersion = 1
        foreach ($field in @('path','commit','runId','sourceSha256','toolVersion','runAttempt')) {
            $original = $data[$field]
            $data[$field] = if ($field -eq 'runAttempt') { '1' } else { $true }
            $data | ConvertTo-Json -Depth 5 | Set-Content $resultFile
            { Import-DockerfileArtifact @argsForImport } | Should -Throw
            $data[$field] = $original
        }
        $data.sourceSha256 = 'b' * 64
        $data | ConvertTo-Json -Depth 5 | Set-Content $resultFile
        { Import-DockerfileArtifact @argsForImport } | Should -Throw '*identity or build mismatch*'
        $data.sourceSha256 = $hash
        foreach ($value in @($null, $false, '0', 0.5, 1)) {
            $data.buildExitCode = $value
            $data | ConvertTo-Json -Depth 5 | Set-Content $resultFile
            { Import-DockerfileArtifact @argsForImport } | Should -Throw '*identity or build mismatch*'
        }
        $data.Remove('buildExitCode')
        $data | ConvertTo-Json -Depth 5 | Set-Content $resultFile
        { Import-DockerfileArtifact @argsForImport } | Should -Throw
    }

    It 'rejects failed or non-boolean context assertions' {
        $argsForImport = $script:dockerImport
        $data.assertions['context/visible.txt'] = $false
        $data | ConvertTo-Json -Depth 5 | Set-Content $resultFile
        { Import-DockerfileArtifact @argsForImport } | Should -Throw '*assertions failed*'
        $data.assertions['context/visible.txt'] = 'true'
        $data | ConvertTo-Json -Depth 5 | Set-Content $resultFile
        { Import-DockerfileArtifact @argsForImport } | Should -Throw '*assertions failed*'
    }

    It 'rejects duplicate Dockerfile contracts and directory evidence' {
        $argsForImport = $script:dockerImport
        Add-Content -LiteralPath $argsForImport.ContractPath -Value "$source,consumer-configuration"
        { Import-DockerfileArtifact @argsForImport } | Should -Throw '*Unexpected Dockerfile contract*'
        "path,method_id`n$source,consumer-configuration" | Set-Content $argsForImport.ContractPath
        Remove-Item -LiteralPath $resultFile
        $null = New-Item -ItemType Directory -Path $resultFile
        { Import-DockerfileArtifact @argsForImport } | Should -Throw '*plain file*'
    }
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
        $dockerPath = 'docs/verification/samples/frameworks/docker/Dockerfile'
        $dockerText = [IO.File]::ReadAllText((Join-Path (Split-Path (Split-Path (Split-Path $script:contract -Parent) -Parent) -Parent) $dockerPath)).Replace("`r`n", "`n")
        $dockerHash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($dockerText))).ToLowerInvariant()
        @{ schemaVersion=1; path=$dockerPath; commit=$commit; runId=$run; runAttempt=$attempt; toolVersion='27'; sourceSha256=$dockerHash; buildExitCode=0; assertions=@{'context/visible.txt'=$true; 'context/Dockerfile'=$true} } | ConvertTo-Json -Depth 5 | Set-Content (Join-Path $artifact 'dockerfile-results.json')
        $samplePath = 'docs/verification/samples/frameworks/Test-IgnoreFragments.ps1'
        $sampleText = [IO.File]::ReadAllText((Join-Path (Split-Path (Split-Path (Split-Path $script:contract -Parent) -Parent) -Parent) $samplePath)).Replace("`r`n", "`n")
        $sampleHash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($sampleText))).ToLowerInvariant()
        $repository = Split-Path (Split-Path (Split-Path $script:contract -Parent) -Parent) -Parent
        $dependencies = @{}
        foreach ($dependency in @('templates/frameworks/unity/gitignore.fragment','templates/frameworks/minecraftMod/gitignore.fragment')) {
            $content = [IO.File]::ReadAllText((Join-Path $repository $dependency)).Replace("`r`n", "`n")
            $dependencies[$dependency] = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($content))).ToLowerInvariant()
        }
        @{ schemaVersion=1; path=$samplePath; commit=$commit; runId=$run; runAttempt=$attempt; toolVersion='6.3.0'; sourceSha256=$sampleHash; dependencySha256=$dependencies } | ConvertTo-Json -Depth 5 | Set-Content (Join-Path $artifact 'ignore-sample.json')
        '<test-results total="1" errors="0" failures="0" not-run="0" inconclusive="0" ignored="0" skipped="0" invalid="0"><test-case name="sample" executed="True" success="True" result="Success" /></test-results>' | Set-Content (Join-Path $artifact 'ignore-sample-tests.xml')
        $counters = '<counter type="INSTRUCTION" covered="4" missed="0"/><counter type="LINE" covered="3" missed="0"/><counter type="METHOD" covered="1" missed="0"/>'
        "<report><package name=`"docs/verification/samples/frameworks`"><sourcefile name=`"Test-IgnoreFragments.ps1`">$counters</sourcefile></package>$counters</report>" | Set-Content (Join-Path $artifact 'ignore-sample-coverage.xml')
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

    It 'imports measured ignore sample counters and rejects incomplete coverage' {
        $sample = Import-IgnoreSampleArtifact @parameters
        $sample.metrics.instructionsCovered | Should -Be 4
        $sample.metrics.testsPassed | Should -Be 1
        $coverageFile = Join-Path $artifact 'ignore-sample-coverage.xml'
        (Get-Content $coverageFile -Raw).Replace('missed="0"', 'missed="1"') | Set-Content $coverageFile
        { Import-IgnoreSampleArtifact @parameters } | Should -Throw '*coverage is incomplete*'
    }

    It 'rejects ignore sample identity and failed test results' {
        $identityFile = Join-Path $artifact 'ignore-sample.json'
        $original = Get-Content $identityFile -Raw
        foreach ($field in @('path','commit','runId','sourceSha256','toolVersion','runAttempt')) {
            $item = $original | ConvertFrom-Json -AsHashtable
            $item[$field] = if ($field -eq 'runAttempt') { '2' } else { $true }
            $item | ConvertTo-Json -Depth 10 | Set-Content $identityFile
            { Import-IgnoreSampleArtifact @parameters } | Should -Throw
        }
        $original.Replace($commit, 'b' * 40) | Set-Content $identityFile
        { Import-IgnoreSampleArtifact @parameters } | Should -Throw '*identity mismatch*'
        $original | Set-Content $identityFile
        $testFile = Join-Path $artifact 'ignore-sample-tests.xml'
        (Get-Content $testFile -Raw).Replace('success="True"', 'success="False"') | Set-Content $testFile
        { Import-IgnoreSampleArtifact @parameters } | Should -Throw '*tests did not pass*'
    }

    It 'rejects changed or missing ignore fragment identities' {
        $identityFile = Join-Path $artifact 'ignore-sample.json'
        $data = Get-Content $identityFile -Raw | ConvertFrom-Json -AsHashtable
        $dependency = 'templates/frameworks/unity/gitignore.fragment'
        $original = $data.dependencySha256[$dependency]
        $data.dependencySha256[$dependency] = @($original)
        $data | ConvertTo-Json -Depth 5 | Set-Content $identityFile
        { Import-IgnoreSampleArtifact @parameters } | Should -Throw '*dependency identity mismatch*'
        $data.dependencySha256[$dependency] = 'b' * 64
        $data | ConvertTo-Json -Depth 5 | Set-Content $identityFile
        { Import-IgnoreSampleArtifact @parameters } | Should -Throw '*dependency identity mismatch*'
        $data.dependencySha256.Remove('templates/frameworks/unity/gitignore.fragment')
        $data | ConvertTo-Json -Depth 5 | Set-Content $identityFile
        { Import-IgnoreSampleArtifact @parameters } | Should -Throw '*dependency identity mismatch*'
    }

    It 'rejects malformed sample contracts and non-file reports' {
        $contractFile = Join-Path $TestDrive 'sample-contract.csv'
        $samplePath = 'docs/verification/samples/frameworks/Test-IgnoreFragments.ps1'
        "path,method_id`nother,application-quality" | Set-Content $contractFile
        $p = $parameters.Clone()
        $p.ContractPath = $contractFile
        @(Import-IgnoreSampleArtifact @p).Count | Should -Be 0
        "path,method_id`n$samplePath,application-quality`n$samplePath,application-quality" | Set-Content $contractFile
        { Import-IgnoreSampleArtifact @p } | Should -Throw '*Unexpected ignore sample contract*'
        $reportFile = Join-Path $artifact 'ignore-sample-tests.xml'
        Remove-Item $reportFile
        $null = New-Item -ItemType Directory -Path $reportFile
        { Import-IgnoreSampleArtifact @parameters } | Should -Throw '*plain files*'
    }

    It 'rejects inconsistent sample counts and coverage counters' {
        $testFile = Join-Path $artifact 'ignore-sample-tests.xml'
        $testOriginal = Get-Content $testFile -Raw
        $testOriginal.Replace('total="1"', 'total="2"') | Set-Content $testFile
        { Import-IgnoreSampleArtifact @parameters } | Should -Throw '*test counts*'
        $testOriginal.Replace('failures="0"', 'failures="1"') | Set-Content $testFile
        { Import-IgnoreSampleArtifact @parameters } | Should -Throw '*tests did not pass*'
        $testOriginal.Replace('result="Success"', 'result="Failure"') | Set-Content $testFile
        { Import-IgnoreSampleArtifact @parameters } | Should -Throw '*tests did not pass*'
        $testOriginal | Set-Content $testFile
        $coverageFile = Join-Path $artifact 'ignore-sample-coverage.xml'
        $original = Get-Content $coverageFile -Raw
        $original.Replace('Test-IgnoreFragments.ps1', 'Other.ps1') | Set-Content $coverageFile
        { Import-IgnoreSampleArtifact @parameters } | Should -Throw '*coverage source*'
        $original.Replace('type="METHOD"', 'type="OTHER"') | Set-Content $coverageFile
        { Import-IgnoreSampleArtifact @parameters } | Should -Throw '*coverage counter*'
        $original.Replace('covered="4"', 'covered="invalid"') | Set-Content $coverageFile
        { Import-IgnoreSampleArtifact @parameters } | Should -Throw '*Invalid ignore sample coverage counter*'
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
        foreach ($name in @('ignoredPathsExpected','ignoredPathsObserved','retainedPathsExpected','retainedPathsObserved','unexpectedTrackedPaths')) {
            $original = $report.results[0].metrics[$name]
            foreach ($value in @($null, $false, '0', 0.5)) {
                $report.results[0].metrics[$name] = $value
                $report | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $artifact 'ignore-evidence.json') -Encoding utf8
                { Import-TemplateIgnoreArtifact @parameters } | Should -Throw
            }
            $report.results[0].metrics.Remove($name)
            $report | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $artifact 'ignore-evidence.json') -Encoding utf8
            { Import-TemplateIgnoreArtifact @parameters } | Should -Throw
            $report.results[0].metrics[$name] = $original
        }
        foreach ($which in @('metadata','report')) {
            foreach ($value in @($null, $true, '1', 1.5)) {
                if ($which -eq 'metadata') { $meta.schemaVersion = $value; $meta | ConvertTo-Json | Set-Content (Join-Path $artifact 'run.json') -Encoding utf8 }
                else { $report.schemaVersion = $value; $report | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $artifact 'ignore-evidence.json') -Encoding utf8 }
                { Import-TemplateIgnoreArtifact @parameters } | Should -Throw
            }
            if ($which -eq 'metadata') { $meta.Remove('schemaVersion'); $meta | ConvertTo-Json | Set-Content (Join-Path $artifact 'run.json') -Encoding utf8 }
            else { $report.Remove('schemaVersion'); $report | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $artifact 'ignore-evidence.json') -Encoding utf8 }
            { Import-TemplateIgnoreArtifact @parameters } | Should -Throw
            if ($which -eq 'metadata') { $meta.schemaVersion=1; $meta | ConvertTo-Json | Set-Content (Join-Path $artifact 'run.json') -Encoding utf8 }
            else { $report.schemaVersion=1; $report | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $artifact 'ignore-evidence.json') -Encoding utf8 }
        }
        foreach ($which in @('metadata','report','row')) {
            foreach ($value in @($null, $true, '2', 2.5)) {
                switch ($which) {
                    metadata { $meta.runAttempt=$value; $meta | ConvertTo-Json | Set-Content (Join-Path $artifact 'run.json') -Encoding utf8 }
                    report { $report.runAttempt=$value; $report | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $artifact 'ignore-evidence.json') -Encoding utf8 }
                    row { $report.results[0].runAttempt=$value; $report | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $artifact 'ignore-evidence.json') -Encoding utf8 }
                }
                { Import-TemplateIgnoreArtifact @parameters } | Should -Throw
            }
            $meta.runAttempt=2; $report.runAttempt=2; $report.results[0].runAttempt=2
            $meta | ConvertTo-Json | Set-Content (Join-Path $artifact 'run.json') -Encoding utf8
            $report | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $artifact 'ignore-evidence.json') -Encoding utf8
        }
        foreach ($which in @('metadata','report','row','raw')) {
            $m = $meta | ConvertTo-Json -Depth 10 | ConvertFrom-Json -AsHashtable
            $r = $report | ConvertTo-Json -Depth 10 | ConvertFrom-Json -AsHashtable
            switch ($which) {
                metadata { $m.job = $true }
                report { $r.status = $true }
                row { $r.results[0].toolVersion = $true }
                raw { $r.results[0].rawReport.sha256 = $true }
            }
            $m | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $artifact 'run.json') -Encoding utf8
            $r | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $artifact 'ignore-evidence.json') -Encoding utf8
            { Import-TemplateIgnoreArtifact @parameters } | Should -Throw
        }
        $meta | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $artifact 'run.json') -Encoding utf8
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
        $other = @($all | Where-Object { $_.method_id -ne 'ignore-semantics' -and $_.path -notin @('docs/verification/samples/frameworks/docker/Dockerfile','docs/verification/samples/frameworks/Test-IgnoreFragments.ps1') } | ForEach-Object { [pscustomobject]@{ path=$_.path } })
        $local = [pscustomobject]@{ schemaVersion=1; commit='wrong'; runId='12345-2'; results=$other; failures=@() }
        $mergeParameters = @{ Report=$local; ArtifactDirectory=$artifact; EvidenceDirectory=$evidence; ExpectedCommit=$commit; RunId=$run; RunAttempt=$attempt; ContractPath=$script:contract }
        { Merge-TemplateIgnoreEvidence @mergeParameters } | Should -Throw '*Local evidence identity mismatch*'
        $local.commit = $commit
        (Merge-TemplateIgnoreEvidence @mergeParameters).status | Should -Be 'complete'
    }
    It 'replaces ignore failures and completes only for exact contract coverage' {
        $all = @(Import-Csv $script:contract)
        $other = @($all | Where-Object { $_.method_id -ne 'ignore-semantics' -and $_.path -notin @('docs/verification/samples/frameworks/docker/Dockerfile','docs/verification/samples/frameworks/Test-IgnoreFragments.ps1') } | ForEach-Object { @{ path=$_.path } })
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
