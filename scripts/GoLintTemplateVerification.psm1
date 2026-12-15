Set-StrictMode -Version Latest

function Invoke-GoLintProcess {
    param([string]$Command, [string[]]$Arguments, [string]$Directory, [hashtable]$Environment)
    $start = [Diagnostics.ProcessStartInfo]::new()
    $start.FileName = $Command
    $start.WorkingDirectory = $Directory
    $start.UseShellExecute = $false
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    foreach ($argument in $Arguments) { $null = $start.ArgumentList.Add($argument) }
    foreach ($key in $Environment.Keys) { $start.Environment[$key] = $Environment[$key] }
    $process = [Diagnostics.Process]::Start($start)
    $stdout = $process.StandardOutput.ReadToEndAsync()
    $stderr = $process.StandardError.ReadToEndAsync()
    $process.WaitForExit()
    return [pscustomobject]@{ ExitCode=$process.ExitCode; Output=$stdout.GetAwaiter().GetResult(); Error=$stderr.GetAwaiter().GetResult() }
}

function Assert-GoLintPlatform {
    param([bool]$Windows, [Runtime.InteropServices.Architecture]$Architecture)
    if (-not $Windows -or $Architecture -ne [Runtime.InteropServices.Architecture]::X64) {
        throw 'golangci-lint verification requires Windows x64.'
    }
}

function Get-GoLintArchive {
    param([string]$Directory)
    Assert-GoLintPlatform -Windows $IsWindows -Architecture ([Runtime.InteropServices.RuntimeInformation]::ProcessArchitecture)
    $name = 'golangci-lint-2.16.0-windows-amd64'
    $archive = Join-Path $Directory "$name.zip"
    $local = $env:MYCODEXAGENT_GOLANGCI_ARCHIVE
    if ($local) { Copy-Item -LiteralPath $local -Destination $archive }
    else {
        $url = "https://github.com/golangci/golangci-lint/releases/download/v2.16.0/$name.zip"
        Invoke-WebRequest -Uri $url -OutFile $archive -TimeoutSec 120 -ErrorAction Stop
    }
    $sha256 = '56481aba18cd0c47d93598c85e369090375e83c0ee1da0b4e08f381d6cec8219'
    if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash.ToLowerInvariant() -cne $sha256) { throw 'golangci-lint archive checksum mismatch.' }
    Expand-Archive -LiteralPath $archive -DestinationPath $Directory
    $executable = Join-Path (Join-Path $Directory $name) 'golangci-lint.exe'
    if (-not (Test-Path -LiteralPath $executable -PathType Leaf)) { throw 'golangci-lint executable is missing.' }
    return $executable
}

function Get-GoLintTemplateVerification {
    <#
    .SYNOPSIS
    Verify the Go lint template with the pinned, isolated golangci-lint release.
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$RelativePath,
        [Parameter(Mandatory)][string]$ScratchRoot
    )
    if ($RelativePath.Replace('\','/') -cne 'templates/languages/go/.golangci.yml') { throw 'Unsupported golangci-lint template path.' }
    $source = Join-Path $RepositoryRoot $RelativePath
    if (-not (Test-Path -LiteralPath $source -PathType Leaf)) { throw 'golangci-lint template is missing.' }
    $null = New-Item -ItemType Directory -Path $ScratchRoot -Force
    $directory = Join-Path $ScratchRoot ('golangci-' + [guid]::NewGuid().ToString('N'))
    $null = New-Item -ItemType Directory -Path $directory
    try {
        $lint = Get-GoLintArchive -Directory $directory
        $go = Get-Command go -ErrorAction SilentlyContinue
        if (-not $go) { throw 'Go is unavailable for golangci-lint verification.' }
        $goPath = $go.Source
        $environment = @{
            PATH = (Split-Path -Parent $goPath) + [IO.Path]::PathSeparator + $env:PATH
            GOLANGCI_LINT_CACHE = (Join-Path $directory 'lint-cache')
            GOCACHE = (Join-Path $directory 'go-cache')
            GOTOOLCHAIN = 'local'
            GOENV = 'off'
            GOWORK = 'off'
            GOMODCACHE = (Join-Path $directory 'go-mod-cache')
        }
        $project = Join-Path $directory 'project'
        $null = New-Item -ItemType Directory -Path $project
        Copy-Item -LiteralPath $source -Destination (Join-Path $project '.golangci.yml')
        [IO.File]::WriteAllText((Join-Path $project 'go.mod'), "module example.com/fixture`n`ngo 1.22`n", [Text.UTF8Encoding]::new($false))
        $sample = Join-Path $project 'sample.go'
        [IO.File]::WriteAllText($sample, "package fixture`n`nfunc Value() int { return 42 }`n", [Text.UTF8Encoding]::new($false))
        $version = Invoke-GoLintProcess -Command $lint -Arguments @('version') -Directory $project -Environment $environment
        if ($version.ExitCode -ne 0 -or $version.Output -notmatch 'version 2\.16\.0\b') { throw 'Unexpected golangci-lint version.' }
        $format = Invoke-GoLintProcess -Command $lint -Arguments @('fmt','--config','.golangci.yml','--diff') -Directory $project -Environment $environment
        if ($format.ExitCode -ne 0 -or -not [string]::IsNullOrWhiteSpace($format.Output)) { throw "golangci-lint formatter rejected the clean fixture: $($format.Error) $($format.Output)" }
        $clean = Invoke-GoLintProcess -Command $lint -Arguments @('run','--show-stats=false','--config','.golangci.yml','--output.json.path','stdout','--output.text.path','') -Directory $project -Environment $environment
        if ($clean.ExitCode -ne 0 -or @((ConvertFrom-Json -InputObject $clean.Output -AsHashtable -ErrorAction Stop).Issues).Count -ne 0) { throw "golangci-lint rejected the clean fixture: $($clean.Error)" }
        [IO.File]::WriteAllText($sample, "package fixture`n`nfunc Same(x int) bool { return x == x }`n", [Text.UTF8Encoding]::new($false))
        $negative = Invoke-GoLintProcess -Command $lint -Arguments @('run','--show-stats=false','--config','.golangci.yml','--output.json.path','stdout','--output.text.path','') -Directory $project -Environment $environment
        $issues = (ConvertFrom-Json -InputObject $negative.Output -AsHashtable -ErrorAction Stop).Issues
        if ($negative.ExitCode -ne 1 -or @($issues | Where-Object { $_.FromLinter -ceq 'staticcheck' }).Count -lt 1) { throw 'golangci-lint did not report the expected staticcheck issue.' }
        return [ordered]@{
            tool='golangci-lint'; toolVersion='2.16.0'
            metrics=[ordered]@{ syntaxParsePassed=1; consumerLoadPassed=1; consumerAssertionsPassed=3; consumerAssertionsFailed=0 }
            observations=[ordered]@{ testedPath=$RelativePath; cleanLintPassed=$true; formatPassed=$true; staticcheckNegativeDetected=$true }
        }
    }
    finally { Remove-Item -LiteralPath $directory -Recurse -Force }
}

Export-ModuleMember -Function Get-GoLintTemplateVerification
