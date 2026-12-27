Set-StrictMode -Version Latest

function Import-TemplateIgnoreArtifact {
    <#
    .SYNOPSIS
    Import verified Linux ignore evidence as canonical result rows.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)][string]$ArtifactDirectory,
        [Parameter(Mandatory)][string]$EvidenceDirectory,
        [Parameter(Mandatory)][string]$ExpectedCommit,
        [Parameter(Mandatory)][string]$RunId,
        [Parameter(Mandatory)][int]$RunAttempt,
        [Parameter(Mandatory)][string]$ContractPath
    )

    if ($ExpectedCommit -cnotmatch '^[0-9a-f]{40}$' -or $RunId -cnotmatch '^\d+$' -or $RunAttempt -lt 1) { throw 'Invalid workflow identity.' }
    $artifact = Get-Item -LiteralPath $ArtifactDirectory -Force -ErrorAction Stop
    if (-not $artifact.PSIsContainer -or ($artifact.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Artifact directory must be a plain directory.' }
    foreach ($name in @('run.json','ignore-evidence.json','results.tsv')) {
        $item = Get-Item -LiteralPath (Join-Path $artifact.FullName $name) -Force -ErrorAction Stop
        if ($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Artifact files must be plain files.' }
    }
    $metadata = Get-Content -LiteralPath (Join-Path $artifact.FullName 'run.json') -Raw | ConvertFrom-Json -AsHashtable -ErrorAction Stop
    foreach ($field in @('targetCommit','runId','job','result','validationStep')) { if ($metadata[$field] -isnot [string]) { throw 'Invalid artifact identity type.' } }
    if (($metadata['runAttempt'] -isnot [int] -and $metadata['runAttempt'] -isnot [long])) { throw 'Invalid artifact run attempt type.' }
    if ((($metadata.schemaVersion -isnot [int] -and $metadata.schemaVersion -isnot [long]) -or $metadata.schemaVersion -ne 1) -or $metadata.targetCommit -cne $ExpectedCommit -or $metadata.runId -cne $RunId -or $metadata.runAttempt -ne $RunAttempt -or $metadata.job -cne 'template-ignore-consumer' -or $metadata.result -cne 'success' -or $metadata.validationStep -cne 'success') { throw 'Ignore artifact run metadata does not match a successful workflow.' }
    $report = Get-Content -LiteralPath (Join-Path $artifact.FullName 'ignore-evidence.json') -Raw | ConvertFrom-Json -AsHashtable -ErrorAction Stop
    foreach ($field in @('status','commit','runId')) { if ($report[$field] -isnot [string]) { throw 'Invalid artifact identity type.' } }
    if (($report['runAttempt'] -isnot [int] -and $report['runAttempt'] -isnot [long])) { throw 'Invalid artifact run attempt type.' }
    if ((($report.schemaVersion -isnot [int] -and $report.schemaVersion -isnot [long]) -or $report.schemaVersion -ne 1) -or $report.status -cne 'complete' -or $report.commit -cne $ExpectedCommit -or $report.runId -cne $RunId -or $report.runAttempt -ne $RunAttempt) { throw 'Ignore report identity mismatch.' }
    $tsvPath = Join-Path $artifact.FullName 'results.tsv'
    $hash = (Get-FileHash -LiteralPath $tsvPath -Algorithm SHA256).Hash.ToLowerInvariant()
    $lines = @(Get-Content -LiteralPath $tsvPath -Encoding utf8)
    $contracts = @(Import-Csv -LiteralPath $ContractPath | Where-Object method_id -CEQ 'ignore-semantics')
    $expected = @($contracts | ForEach-Object path)
    $rows = @($report.results)
    if ($expected.Count -eq 0 -or $lines.Count -ne $expected.Count -or $rows.Count -ne $expected.Count -or @($rows | ForEach-Object path | Sort-Object -Unique).Count -ne $expected.Count) { throw 'Ignore artifact target count mismatch.' }
    $byPath = @{}
    foreach ($line in $lines) {
        $fields = $line -split '\|'
        if ($fields.Count -ne 7 -or $fields[0] -cnotin $expected -or $byPath.ContainsKey($fields[0]) -or $fields[1] -cnotin @('git-check-ignore','docker-context-copy') -or [string]::IsNullOrWhiteSpace($fields[2])) { throw 'Invalid ignore TSV record.' }
        foreach ($field in $fields[3..6]) { if ($field -notmatch '^\d+$') { throw 'Invalid ignore TSV counter.' } }
        if ([int]$fields[3] -le 0 -or $fields[3] -cne $fields[4] -or [int]$fields[5] -le 0 -or $fields[5] -cne $fields[6]) { throw 'Ignore TSV assertions failed.' }
        $byPath[$fields[0]] = $fields
    }
    foreach ($row in $rows) {
        foreach ($field in @('path','commit','runId','methodId','method','tool','toolVersion','result')) { if ($row[$field] -isnot [string]) { throw 'Invalid artifact identity type.' } }
        if (($row['runAttempt'] -isnot [int] -and $row['runAttempt'] -isnot [long])) { throw 'Invalid artifact run attempt type.' }
        if ($row.rawReport.path -isnot [string] -or $row.rawReport.sha256 -isnot [string]) { throw 'Invalid artifact identity type.' }
        if (-not $byPath.ContainsKey([string]$row.path) -or $row.path -cnotin $expected) { throw 'Unexpected ignore report target.' }
        $fields = $byPath[$row.path]
        $tool = if ($fields[1] -ceq 'git-check-ignore') { 'Git' } else { 'Docker Engine' }
        if ($row.commit -cne $ExpectedCommit -or $row.runId -cne $RunId -or $row.runAttempt -ne $RunAttempt -or $row.methodId -cne 'ignore-semantics' -or $row.method -cne $fields[1] -or $row.tool -cne $tool -or $row.toolVersion -cne $fields[2] -or $row.result -cne 'pass' -or $row.rawReport.path -cne 'results.tsv' -or $row.rawReport.sha256 -cne $hash) { throw 'Ignore report record does not match the raw TSV.' }
        $m = $row.metrics
        foreach ($counter in @('ignoredPathsExpected','ignoredPathsObserved','retainedPathsExpected','retainedPathsObserved','unexpectedTrackedPaths')) {
            if ($m[$counter] -isnot [int] -and $m[$counter] -isnot [long]) { throw 'Ignore report metrics do not match the raw TSV.' }
        }
        if ($m.ignoredPathsExpected -ne [int]$fields[3] -or $m.ignoredPathsObserved -ne [int]$fields[4] -or $m.retainedPathsExpected -ne [int]$fields[5] -or $m.retainedPathsObserved -ne [int]$fields[6] -or $m.unexpectedTrackedPaths -ne 0) { throw 'Ignore report metrics do not match the raw TSV.' }
    }

    $rawRoot = Join-Path $EvidenceDirectory 'raw'
    $null = New-Item -ItemType Directory -Path $rawRoot -Force
    $runKey = "$RunId-$RunAttempt"
    foreach ($row in $rows) {
        $digest = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes([string]$row.path))).ToLowerInvariant()
        $relative = "raw/ignore-$digest.json"
        $raw = [ordered]@{ path=$row.path; commit=$ExpectedCommit; runId=$runKey; methodId='ignore-semantics'; tool=$row.tool; toolVersion=$row.toolVersion; result='pass'; metrics=$row.metrics; sourceSha256=$hash; runAttempt=$RunAttempt }
        $rawPath = Join-Path $EvidenceDirectory $relative
        [IO.File]::WriteAllText($rawPath, ($raw | ConvertTo-Json -Depth 10), [Text.UTF8Encoding]::new($false))
        [pscustomobject]@{ path=$row.path; commit=$ExpectedCommit; runId=$runKey; methodId='ignore-semantics'; tool=$row.tool; toolVersion=$row.toolVersion; result='pass'; metrics=$row.metrics; rawReport=@{ path=$relative; sha256=(Get-FileHash -LiteralPath $rawPath -Algorithm SHA256).Hash.ToLowerInvariant() } }
    }
}



function Import-DockerfileArtifact {
    <# .SYNOPSIS
    Validate the Dockerfile build and exported context evidence.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ArtifactDirectory,
        [Parameter(Mandatory)][string]$EvidenceDirectory,
        [Parameter(Mandatory)][string]$ExpectedCommit,
        [Parameter(Mandatory)][string]$RunId,
        [Parameter(Mandatory)][int]$RunAttempt,
        [Parameter(Mandatory)][string]$ContractPath
    )
    $sourcePath = 'docs/verification/samples/frameworks/docker/Dockerfile'
    $contracts = @(Import-Csv -LiteralPath $ContractPath | Where-Object path -CEQ $sourcePath)
    if ($contracts.Count -eq 0 -or $contracts[0].method_id -cne 'consumer-configuration') { return }
    if ($contracts.Count -ne 1) { throw 'Unexpected Dockerfile contract.' }
    $file = Get-Item -LiteralPath (Join-Path $ArtifactDirectory 'dockerfile-results.json') -Force -ErrorAction Stop
    if ($file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Dockerfile evidence must be a plain file.' }
    $data = Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json -AsHashtable -ErrorAction Stop
    foreach ($field in @('path','commit','runId','sourceSha256','toolVersion')) { if ($data[$field] -isnot [string]) { throw 'Invalid artifact identity type.' } }
    if (($data['runAttempt'] -isnot [int] -and $data['runAttempt'] -isnot [long])) { throw 'Invalid artifact run attempt type.' }
    $repository = Split-Path (Split-Path (Split-Path $ContractPath -Parent) -Parent) -Parent
    $bytes = [IO.File]::ReadAllBytes((Join-Path $repository $sourcePath))
    # Normalize CRLF to LF for source identity across checkout platforms.
    $sourceText = [Text.Encoding]::UTF8.GetString($bytes).Replace("`r`n", "`n")
    $sourceHash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($sourceText))).ToLowerInvariant()
    if ((($data.schemaVersion -isnot [int] -and $data.schemaVersion -isnot [long]) -or $data.schemaVersion -ne 1) -or $data.path -cne $sourcePath -or $data.commit -cne $ExpectedCommit -or $data.runId -cne $RunId -or $data.runAttempt -ne $RunAttempt -or $data.sourceSha256 -cne $sourceHash -or (($data['buildExitCode'] -isnot [int] -and $data['buildExitCode'] -isnot [long]) -or $data['buildExitCode'] -ne 0) -or [string]::IsNullOrWhiteSpace($data.toolVersion)) { throw 'Dockerfile evidence identity or build mismatch.' }
    if ($data.assertions.Count -ne 2 -or $data.assertions['context/visible.txt'] -isnot [bool] -or -not $data.assertions['context/visible.txt'] -or $data.assertions['context/Dockerfile'] -isnot [bool] -or -not $data.assertions['context/Dockerfile']) { throw 'Dockerfile context assertions failed.' }
    $metrics = @{ syntaxParsePassed=1; consumerLoadPassed=1; consumerAssertionsPassed=2; consumerAssertionsFailed=0 }
    $relative = 'raw/dockerfile-consumer.json'
    $null = New-Item -ItemType Directory -Path (Join-Path $EvidenceDirectory 'raw') -Force
    $hash = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
    $raw = @{ path=$sourcePath; commit=$ExpectedCommit; runId="$RunId-$RunAttempt"; methodId='consumer-configuration'; tool='Docker Engine'; toolVersion=$data.toolVersion; result='pass'; metrics=$metrics; sourceSha256=$sourceHash; artifactSha256=$hash }
    $rawPath = Join-Path $EvidenceDirectory $relative
    [IO.File]::WriteAllText($rawPath, ($raw | ConvertTo-Json -Depth 10), [Text.UTF8Encoding]::new($false))
    [pscustomobject]@{ path=$sourcePath; commit=$ExpectedCommit; runId="$RunId-$RunAttempt"; methodId='consumer-configuration'; tool='Docker Engine'; toolVersion=$data.toolVersion; result='pass'; metrics=$metrics; rawReport=@{ path=$relative; sha256=(Get-FileHash -LiteralPath $rawPath -Algorithm SHA256).Hash.ToLowerInvariant() } }
}

function Import-IgnoreSampleArtifact {
    <# .SYNOPSIS
    Validate the Pester test and coverage reports for the actual ignore sample.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ArtifactDirectory,
        [Parameter(Mandatory)][string]$EvidenceDirectory,
        [Parameter(Mandatory)][string]$ExpectedCommit,
        [Parameter(Mandatory)][string]$RunId,
        [Parameter(Mandatory)][int]$RunAttempt,
        [Parameter(Mandatory)][string]$ContractPath
    )
    $sourcePath = 'docs/verification/samples/frameworks/Test-IgnoreFragments.ps1'
    $contracts = @(Import-Csv -LiteralPath $ContractPath | Where-Object path -CEQ $sourcePath)
    if ($contracts.Count -eq 0 -or $contracts[0].method_id -cne 'application-quality') { return }
    if ($contracts.Count -ne 1) { throw 'Unexpected ignore sample contract.' }
    foreach ($name in @('ignore-sample.json','ignore-sample-tests.xml','ignore-sample-coverage.xml')) {
        $item = Get-Item -LiteralPath (Join-Path $ArtifactDirectory $name) -Force -ErrorAction Stop
        if ($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Ignore sample evidence must be plain files.' }
    }
    $data = Get-Content -LiteralPath (Join-Path $ArtifactDirectory 'ignore-sample.json') -Raw | ConvertFrom-Json -AsHashtable -ErrorAction Stop
    foreach ($field in @('path','commit','runId','sourceSha256','toolVersion')) { if ($data[$field] -isnot [string]) { throw 'Invalid artifact identity type.' } }
    if (($data['runAttempt'] -isnot [int] -and $data['runAttempt'] -isnot [long])) { throw 'Invalid artifact run attempt type.' }
    $repository = Split-Path (Split-Path (Split-Path $ContractPath -Parent) -Parent) -Parent
    $text = [IO.File]::ReadAllText((Join-Path $repository $sourcePath)).Replace("`r`n", "`n")
    $hash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($text))).ToLowerInvariant()
    if ((($data.schemaVersion -isnot [int] -and $data.schemaVersion -isnot [long]) -or $data.schemaVersion -ne 1) -or $data.path -cne $sourcePath -or $data.commit -cne $ExpectedCommit -or $data.runId -cne $RunId -or $data.runAttempt -ne $RunAttempt -or $data.sourceSha256 -cne $hash -or [string]::IsNullOrWhiteSpace($data.toolVersion)) { throw 'Ignore sample identity mismatch.' }
    $dependencies = @('templates/frameworks/unity/gitignore.fragment','templates/frameworks/minecraftMod/gitignore.fragment')
    if ($data.dependencySha256 -isnot [System.Collections.IDictionary] -or $data.dependencySha256.Count -ne $dependencies.Count) { throw 'Ignore sample dependency identity mismatch.' }
    foreach ($dependency in $dependencies) {
        $content = [IO.File]::ReadAllText((Join-Path $repository $dependency)).Replace("`r`n", "`n")
        $dependencyHash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($content))).ToLowerInvariant()
        if ($data.dependencySha256[$dependency] -isnot [string] -or $data.dependencySha256[$dependency] -cne $dependencyHash) { throw 'Ignore sample dependency identity mismatch.' }
    }
    $settings = [Xml.XmlReaderSettings]::new()
    $settings.DtdProcessing = [Xml.DtdProcessing]::Ignore
    $settings.XmlResolver = $null
    $documents = @{}
    foreach ($name in @('tests','coverage')) {
        $reader = [Xml.XmlReader]::Create((Join-Path $ArtifactDirectory "ignore-sample-$name.xml"), $settings)
        try { $document = [Xml.XmlDocument]::new(); $document.XmlResolver = $null; $document.Load($reader); $documents[$name] = $document }
        finally { $reader.Dispose() }
    }
    $testRoot = $documents.tests.DocumentElement
    $cases = @($testRoot.SelectNodes('.//test-case'))
    if ($testRoot.LocalName -cne 'test-results' -or $testRoot.GetAttribute('total') -notmatch '^\d+$' -or [int]$testRoot.GetAttribute('total') -ne $cases.Count -or $cases.Count -eq 0) { throw 'Invalid ignore sample test counts.' }
    foreach ($attribute in @('errors','failures','not-run','inconclusive','ignored','skipped','invalid')) {
        if ($testRoot.GetAttribute($attribute) -cne '0') { throw 'Ignore sample tests did not pass.' }
    }
    $passed = @($cases | Where-Object { $_.GetAttribute('executed') -ceq 'True' -and $_.GetAttribute('success') -ceq 'True' -and $_.GetAttribute('result') -ceq 'Success' }).Count
    if ($passed -ne $cases.Count -or @($cases | ForEach-Object { $_.GetAttribute('name') } | Sort-Object -Unique).Count -ne $cases.Count) { throw 'Ignore sample tests did not pass.' }
    $coverage = $documents.coverage.DocumentElement
    $sources = @($coverage.SelectNodes('./package[@name="docs/verification/samples/frameworks"]/sourcefile[@name="Test-IgnoreFragments.ps1"]'))
    if ($coverage.LocalName -cne 'report' -or $sources.Count -ne 1 -or @($coverage.SelectNodes('.//sourcefile')).Count -ne 1) { throw 'Invalid ignore sample coverage source.' }
    $metrics = @{ testsDiscovered=$cases.Count; testsRun=$cases.Count; testsPassed=$passed; testsFailed=($cases.Count - $passed) }
    foreach ($type in @('INSTRUCTION','LINE','METHOD')) {
        $rootCounters = @($coverage.SelectNodes("./counter[@type='$type']"))
        $sourceCounters = @($sources[0].SelectNodes("./counter[@type='$type']"))
        if ($rootCounters.Count -ne 1 -or $sourceCounters.Count -ne 1) { throw 'Missing ignore sample coverage counter.' }
        $counter = $sourceCounters[0]
        if ($counter.GetAttribute('covered') -notmatch '^\d+$' -or $counter.GetAttribute('missed') -notmatch '^\d+$' -or $counter.GetAttribute('covered') -cne $rootCounters[0].GetAttribute('covered') -or $counter.GetAttribute('missed') -cne $rootCounters[0].GetAttribute('missed')) { throw 'Invalid ignore sample coverage counter.' }
        $covered = [long]$counter.GetAttribute('covered'); $missed = [long]$counter.GetAttribute('missed')
        if ($covered -le 0 -or $missed -ne 0) { throw 'Ignore sample coverage is incomplete.' }
        $prefix = switch ($type) { 'INSTRUCTION' { 'instructions' } 'LINE' { 'lines' } 'METHOD' { 'methods' } }
        $metrics["${prefix}Covered"] = $covered; $metrics["${prefix}Total"] = $covered + $missed
    }
    $relative = 'raw/ignore-sample-consumer.json'
    $null = New-Item -ItemType Directory -Path (Join-Path $EvidenceDirectory 'raw') -Force
    $hashes = @{}
    foreach ($name in @('ignore-sample.json','ignore-sample-tests.xml','ignore-sample-coverage.xml')) {
        $source = Join-Path $ArtifactDirectory $name
        $destination = Join-Path $EvidenceDirectory "raw/$name"
        Copy-Item -LiteralPath $source -Destination $destination -Force
        $hashes[$name] = (Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash.ToLowerInvariant()
    }
    $raw = @{ path=$sourcePath; commit=$ExpectedCommit; runId="$RunId-$RunAttempt"; methodId='application-quality'; tool='Pester'; toolVersion=$data.toolVersion; result='pass'; metrics=$metrics; sourceSha256=$hash; dependencySha256=$data.dependencySha256; reportHashes=$hashes }
    $rawPath = Join-Path $EvidenceDirectory $relative
    [IO.File]::WriteAllText($rawPath, ($raw | ConvertTo-Json -Depth 10), [Text.UTF8Encoding]::new($false))
    [pscustomobject]@{ path=$sourcePath; commit=$ExpectedCommit; runId="$RunId-$RunAttempt"; methodId='application-quality'; tool='Pester'; toolVersion=$data.toolVersion; result='pass'; metrics=$metrics; rawReport=@{ path=$relative; sha256=(Get-FileHash -LiteralPath $rawPath -Algorithm SHA256).Hash.ToLowerInvariant() } }
}

function Merge-TemplateIgnoreEvidence {
    <#
    .SYNOPSIS
    Merge verified Linux ignore results into the local evidence report.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)]$Report,
        [Parameter(Mandatory)][string]$ArtifactDirectory,
        [Parameter(Mandatory)][string]$EvidenceDirectory,
        [Parameter(Mandatory)][string]$ExpectedCommit,
        [Parameter(Mandatory)][string]$RunId,
        [Parameter(Mandatory)][int]$RunAttempt,
        [Parameter(Mandatory)][string]$ContractPath
    )

    $runKey = "$RunId-$RunAttempt"
    if ((($Report.schemaVersion -isnot [int] -and $Report.schemaVersion -isnot [long]) -or $Report.schemaVersion -ne 1) -or $Report.commit -cne $ExpectedCommit -or $Report.runId -cne $runKey) { throw 'Local evidence identity mismatch.' }
    $imported = @(Import-TemplateIgnoreArtifact -ArtifactDirectory $ArtifactDirectory -EvidenceDirectory $EvidenceDirectory -ExpectedCommit $ExpectedCommit -RunId $RunId -RunAttempt $RunAttempt -ContractPath $ContractPath)
    $imported += @(Import-DockerfileArtifact -ArtifactDirectory $ArtifactDirectory -EvidenceDirectory $EvidenceDirectory -ExpectedCommit $ExpectedCommit -RunId $RunId -RunAttempt $RunAttempt -ContractPath $ContractPath)
    $imported += @(Import-IgnoreSampleArtifact -ArtifactDirectory $ArtifactDirectory -EvidenceDirectory $EvidenceDirectory -ExpectedCommit $ExpectedCommit -RunId $RunId -RunAttempt $RunAttempt -ContractPath $ContractPath)
    $contracts = @(Import-Csv -LiteralPath $ContractPath)
    $ignorePaths = @($contracts | Where-Object { $_.method_id -ceq 'ignore-semantics' -or ($_.path -ceq 'docs/verification/samples/frameworks/docker/Dockerfile' -and $_.method_id -ceq 'consumer-configuration') -or ($_.path -ceq 'docs/verification/samples/frameworks/Test-IgnoreFragments.ps1' -and $_.method_id -ceq 'application-quality') } | ForEach-Object path)
    $results = @($Report.results | Where-Object { $_.path -cnotin $ignorePaths }) + $imported
    $failures = @($Report.failures | Where-Object { $_.Path -cnotin $ignorePaths })
    $expected = @($contracts | ForEach-Object path | Sort-Object -Unique)
    $actual = @($results | ForEach-Object path)
    $complete = $expected.Count -gt 0 -and $expected.Count -eq $contracts.Count -and $actual.Count -eq $expected.Count -and @($actual | Sort-Object -Unique).Count -eq $expected.Count -and @(Compare-Object $expected @($actual | Sort-Object -Unique) -CaseSensitive).Count -eq 0 -and $failures.Count -eq 0
    $merged = [ordered]@{}
    if ($Report -is [System.Collections.IDictionary]) {
        foreach ($key in $Report.Keys) { $merged[$key] = $Report[$key] }
    }
    else {
        foreach ($property in $Report.PSObject.Properties) { $merged[$property.Name] = $property.Value }
    }
    $merged.results = $results
    $merged.failures = $failures
    $merged.status = if ($complete) { 'complete' } else { 'partial' }
    return $merged
}

Export-ModuleMember -Function Import-TemplateIgnoreArtifact, Import-DockerfileArtifact, Import-IgnoreSampleArtifact, Merge-TemplateIgnoreEvidence
