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
    if ($metadata.schemaVersion -ne 1 -or $metadata.targetCommit -cne $ExpectedCommit -or $metadata.runId -cne $RunId -or $metadata.runAttempt -ne $RunAttempt -or $metadata.job -cne 'template-ignore-consumer' -or $metadata.result -cne 'success' -or $metadata.validationStep -cne 'success') { throw 'Ignore artifact run metadata does not match a successful workflow.' }
    $report = Get-Content -LiteralPath (Join-Path $artifact.FullName 'ignore-evidence.json') -Raw | ConvertFrom-Json -AsHashtable -ErrorAction Stop
    if ($report.schemaVersion -ne 1 -or $report.status -cne 'complete' -or $report.commit -cne $ExpectedCommit -or $report.runId -cne $RunId -or $report.runAttempt -ne $RunAttempt) { throw 'Ignore report identity mismatch.' }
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
        if (-not $byPath.ContainsKey([string]$row.path) -or $row.path -cnotin $expected) { throw 'Unexpected ignore report target.' }
        $fields = $byPath[$row.path]
        $tool = if ($fields[1] -ceq 'git-check-ignore') { 'Git' } else { 'Docker Engine' }
        if ($row.commit -cne $ExpectedCommit -or $row.runId -cne $RunId -or $row.runAttempt -ne $RunAttempt -or $row.methodId -cne 'ignore-semantics' -or $row.method -cne $fields[1] -or $row.tool -cne $tool -or $row.toolVersion -cne $fields[2] -or $row.result -cne 'pass' -or $row.rawReport.path -cne 'results.tsv' -or $row.rawReport.sha256 -cne $hash) { throw 'Ignore report record does not match the raw TSV.' }
        $m = $row.metrics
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
    if ($Report.schemaVersion -ne 1 -or $Report.commit -cne $ExpectedCommit -or $Report.runId -cne $runKey) { throw 'Local evidence identity mismatch.' }
    $imported = @(Import-TemplateIgnoreArtifact -ArtifactDirectory $ArtifactDirectory -EvidenceDirectory $EvidenceDirectory -ExpectedCommit $ExpectedCommit -RunId $RunId -RunAttempt $RunAttempt -ContractPath $ContractPath)
    $contracts = @(Import-Csv -LiteralPath $ContractPath)
    $ignorePaths = @($contracts | Where-Object method_id -CEQ 'ignore-semantics' | ForEach-Object path)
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

Export-ModuleMember -Function Import-TemplateIgnoreArtifact, Merge-TemplateIgnoreEvidence
