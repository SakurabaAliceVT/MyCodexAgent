Set-StrictMode -Version Latest

$script:RequiredPythonVersion = [version]'3.11'
$script:RequiredYamlVersion = [version]'6.0.4'

function Test-ParserRuntime {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Command,
        [string[]]$Prefix = @(),
        [Parameter(Mandatory)][string]$RequiredYamlVersion
    )

    $VersionOutput = @(& $Command @Prefix --version 2>&1)
    $VersionExitCode = $LASTEXITCODE
    $VersionText = $VersionOutput -join [Environment]::NewLine
    if ($VersionExitCode -ne 0 -or $VersionText -notmatch 'Python (?<version>\d+\.\d+\.\d+)') {
        return [pscustomobject]@{ IsValid = $false; PythonVersion = $null; YamlVersion = $null; Error = 'Python version could not be determined.' }
    }

    $PythonVersion = [version]$Matches.version
    if ($PythonVersion -lt $script:RequiredPythonVersion) {
        return [pscustomobject]@{ IsValid = $false; PythonVersion = $PythonVersion.ToString(); YamlVersion = $null; Error = 'Python 3.11 or later is required.' }
    }

    $Probe = @(& $Command @Prefix -c 'import json, sys, yaml; print(json.dumps({"executable": sys.executable, "pythonVersion": ".".join(map(str, sys.version_info[:3])), "yamlVersion": yaml.__version__}))' 2>&1)
    $ProbeExitCode = $LASTEXITCODE
    if ($ProbeExitCode -ne 0) {
        return [pscustomobject]@{ IsValid = $false; PythonVersion = $PythonVersion.ToString(); YamlVersion = $null; Error = "PyYAML $RequiredYamlVersion is required in the selected Python environment." }
    }

    try {
        $Details = ($Probe -join [Environment]::NewLine) | ConvertFrom-Json -AsHashtable -ErrorAction Stop
        $YamlVersion = [version]$Details.yamlVersion
    }
    catch {
        return [pscustomobject]@{ IsValid = $false; PythonVersion = $PythonVersion.ToString(); YamlVersion = $null; Error = 'Python dependency probe returned invalid output.' }
    }
    if ($YamlVersion -lt [version]$RequiredYamlVersion) {
        return [pscustomobject]@{ IsValid = $false; PythonVersion = $PythonVersion.ToString(); YamlVersion = $YamlVersion.ToString(); Error = "PyYAML $RequiredYamlVersion or later is required in the selected Python environment." }
    }

    return [pscustomobject]@{ IsValid = $true; PythonVersion = $PythonVersion.ToString(); YamlVersion = $YamlVersion.ToString(); Error = $null }
}

function Resolve-ParserRuntime {
    [CmdletBinding()]
    param([string]$PythonExecutable, [string]$RequiredYamlVersion = $script:RequiredYamlVersion.ToString())

    $Candidates = [Collections.Generic.List[object]]::new()
    if (-not [string]::IsNullOrWhiteSpace($PythonExecutable)) {
        if (-not (Test-Path -LiteralPath $PythonExecutable -PathType Leaf)) {
            return [pscustomobject]@{ IsAvailable = $false; Command = $PythonExecutable; Prefix = @(); PythonVersion = $null; YamlVersion = $null; Error = 'Configured Python executable does not exist.' }
        }
        $Candidates.Add(@{ Command = $PythonExecutable; Prefix = @() })
    }
    else {
        if (Get-Command py -ErrorAction SilentlyContinue) {
            $Candidates.Add(@{ Command = 'py'; Prefix = @('-3.12') })
            $Candidates.Add(@{ Command = 'py'; Prefix = @('-3.11') })
        }
        if (Get-Command python -ErrorAction SilentlyContinue) {
            $Candidates.Add(@{ Command = 'python'; Prefix = @() })
        }
    }

    $Errors = [Collections.Generic.List[string]]::new()
    foreach ($Candidate in $Candidates) {
        $Runtime = Test-ParserRuntime -Command $Candidate.Command -Prefix $Candidate.Prefix -RequiredYamlVersion $RequiredYamlVersion
        if ($Runtime.IsValid) {
            return [pscustomobject]@{
                IsAvailable = $true
                Command = $Candidate.Command
                Prefix = $Candidate.Prefix
                PythonVersion = $Runtime.PythonVersion
                YamlVersion = $Runtime.YamlVersion
                Error = $null
            }
        }
        $Errors.Add($Runtime.Error)
    }

    $ErrorMessage = if ($Errors.Count -gt 0) { ($Errors | Select-Object -Unique) -join ' ' } else { "Python 3.11+ and PyYAML $RequiredYamlVersion are required for TOML/JSON/YAML/XML parsers." }
    return [pscustomobject]@{ IsAvailable = $false; Command = $null; Prefix = @(); PythonVersion = $null; YamlVersion = $null; Error = $ErrorMessage }
}

Export-ModuleMember -Function Resolve-ParserRuntime, Test-ParserRuntime
