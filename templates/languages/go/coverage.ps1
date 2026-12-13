[CmdletBinding()]
param([Parameter()][string]$Packages = './...')

$ErrorActionPreference = 'Stop'
$coverageFile = Join-Path ([IO.Path]::GetTempPath()) ("MyCodexAgent-GoCoverage-" + [guid]::NewGuid().ToString('N') + '.out')
try {
    & go test -coverprofile=$coverageFile $Packages
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    $summary = & go tool cover -func=$coverageFile | Select-Object -Last 1
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    if ($summary -notmatch 'total:\s+\(statements\)\s+100\.0%\s*$') {
        [Console]::Error.WriteLine('Statement coverage did not reach 100 percent. Detailed coverage values are omitted from this summary; inspect go tool cover output locally.')
        exit 1
    }
}
finally {
    if (Test-Path -LiteralPath $coverageFile -PathType Leaf) { Remove-Item -LiteralPath $coverageFile -Force }
}
