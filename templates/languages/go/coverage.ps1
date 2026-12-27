[CmdletBinding()]
param([Parameter()][string]$Packages = './...')

$ErrorActionPreference = 'Stop'
$coverageFile = Join-Path ([IO.Path]::GetTempPath()) ("MyCodexAgent-GoCoverage-" + [guid]::NewGuid().ToString('N') + '.out')
try {
    & go test "-coverprofile=$coverageFile" $Packages
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    $null = & go tool cover "-func=$coverageFile"
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    # The displayed percentage is rounded, so check each statement block directly.
    try {
        $lines = [IO.File]::ReadAllLines($coverageFile)
        if ($lines.Length -lt 2 -or $lines[0] -cnotmatch '^mode: (set|count|atomic)$') {
            throw 'Missing or invalid Go coverage mode or blocks.'
        }
        $locations = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        $hasStatements = $false
        $uncovered = $false
        $pattern = '^(?<location>.+:(?<startLine>[1-9][0-9]*)\.(?<startColumn>[1-9][0-9]*),' +
            '(?<endLine>[1-9][0-9]*)\.(?<endColumn>[1-9][0-9]*)) (?<statements>[0-9]+) (?<count>[0-9]+)$'
        foreach ($line in $lines[1..($lines.Length - 1)]) {
            if ($line -cnotmatch $pattern) {
                throw 'Invalid Go coverage block.'
            }
            $block = $Matches
            $startLine = [bigint]::Parse($block.startLine)
            $endLine = [bigint]::Parse($block.endLine)
            if ($endLine -lt $startLine -or ($endLine -eq $startLine -and
                [bigint]::Parse($block.endColumn) -lt [bigint]::Parse($block.startColumn))) {
                throw 'Invalid Go coverage block range.'
            }
            if (-not $locations.Add($block.location)) {
                throw 'Duplicate Go coverage block.'
            }
            if ($block.statements -match '[1-9]') {
                $hasStatements = $true
                if ($block.count -notmatch '[1-9]') {
                    $uncovered = $true
                }
            }
        }
        if (-not $hasStatements -or $uncovered) {
            throw 'Statement coverage did not reach 100 percent.'
        }
    } catch {
        [Console]::Error.WriteLine($_.Exception.Message)
        exit 1
    }
}
finally {
    if (Test-Path -LiteralPath $coverageFile -PathType Leaf) { Remove-Item -LiteralPath $coverageFile -Force }
}
