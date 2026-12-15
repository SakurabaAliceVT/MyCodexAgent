Set-StrictMode -Version Latest

function Invoke-CommonTemplateProcess {
    param(
        [Parameter(Mandatory)][string]$Command,
        [Parameter(Mandatory)][string[]]$Arguments,
        [Parameter(Mandatory)][string]$Directory,
        [hashtable]$Environment = @{}
    )
    $start = [Diagnostics.ProcessStartInfo]::new()
    $start.FileName = $Command
    $start.WorkingDirectory = $Directory
    $start.UseShellExecute = $false
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    foreach ($argument in $Arguments) { $null = $start.ArgumentList.Add($argument) }
    foreach ($key in $Environment.Keys) { $start.Environment[[string]$key] = [string]$Environment[$key] }
    $process = [Diagnostics.Process]::Start($start)
    $stdout = $process.StandardOutput.ReadToEndAsync()
    $stderr = $process.StandardError.ReadToEndAsync()
    $process.WaitForExit()
    return [pscustomobject]@{ ExitCode = $process.ExitCode; Output = $stdout.GetAwaiter().GetResult(); Error = $stderr.GetAwaiter().GetResult() }
}

function Get-CommonTemplateVerification {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$RelativePath,
        [Parameter(Mandatory)][string]$ScratchRoot,
        [string]$Python = 'python',
        [string]$Codex = 'codex'
    )
    $fragments = @('templates/languages/powerShell/editorconfig.fragment', 'templates/languages/shellScript/editorconfig.fragment', 'templates/languages/cSharp/editorconfig.fragment', 'templates/languages/kotlin/editorconfig.fragment', 'docs/verification/samples/languages/cSharp/.editorconfig', 'docs/verification/samples/languages/kotlin/.editorconfig')
    $allowed = @('templates/common/.editorconfig', 'templates/common/.gitattributes', 'config.toml') + $fragments
    $relative = $RelativePath.Replace('\', '/')
    if ($relative -cnotin $allowed) { throw "Unsupported common configuration: $relative" }
    $source = Join-Path $RepositoryRoot $relative
    if (-not (Test-Path -LiteralPath $source -PathType Leaf)) { throw "Missing configuration: $relative" }
    $null = New-Item -ItemType Directory -Path $ScratchRoot -Force
    $directory = Join-Path $ScratchRoot ('common-' + [guid]::NewGuid().ToString('N'))
    $null = New-Item -ItemType Directory -Path $directory
    $utf8 = [Text.UTF8Encoding]::new($false)
    try {
        $name = [IO.Path]::GetFileName($relative)
        Copy-Item -LiteralPath $source -Destination (Join-Path $directory $name)
        $assertions = 0
        if ($relative -cin $fragments) {
            $tool = Get-Command $Python -ErrorAction Stop
            $base = "root = true`n[*]`ncharset = utf-8`nend_of_line = crlf`nindent_style = space`nindent_size = 2`n"
            $fragment = [IO.File]::ReadAllText($source)
            [IO.File]::WriteAllText((Join-Path $directory '.editorconfig'), $base + $fragment, $utf8)
            $script = @'
import importlib.metadata
from pathlib import Path
import sys
import editorconfig

kind = sys.argv[1]
cases = {
    "powerShell": {"specificScript.ps1": {"charset": "utf-8", "indent_size": "2"}, "other.ps1": {"charset": "utf-8", "indent_size": "2"}},
    "shellScript": {"sample.sh": {"indent_size": "4", "end_of_line": "lf", "max_line_length": "120"}, "sample.bash": {"indent_size": "4", "end_of_line": "lf"}, "other.txt": {"indent_size": "2", "end_of_line": "crlf"}},
    "cSharp": {"sample.cs": {"csharp_prefer_braces": "true:warning", "csharp_style_namespace_declarations": "file_scoped:warning", "dotnet_sort_system_directives_first": "true"}, "other.txt": {"indent_size": "2"}},
    "kotlin": {"sample.kt": {"indent_size": "4", "end_of_line": "crlf", "max_line_length": "120"}, "sample.kts": {"indent_size": "4"}, "other.txt": {"indent_size": "2"}},
}
count = 0
for name, expected in cases[kind].items():
    actual = editorconfig.get_properties(str(Path.cwd() / name))
    for key, value in expected.items():
        if actual.get(key) != value:
            raise RuntimeError(f"{name}: {key} expected {value}, got {actual.get(key)}")
        count += 1
print(importlib.metadata.version("EditorConfig"))
print(count)
'@
            [IO.File]::WriteAllText((Join-Path $directory 'probe.py'), $script, $utf8)
            $parts = $relative -split '/'
            $kind = if ($relative.StartsWith('docs/')) { $parts[4] } else { $parts[2] }
            $result = Invoke-CommonTemplateProcess -Command $tool.Source -Arguments @('probe.py', $kind) -Directory $directory
            if ($result.ExitCode -ne 0) { throw "EditorConfig fragment consumer failed: $($result.Error) $($result.Output)" }
            $lines = @($result.Output.Trim() -split '\r?\n')
            if ($lines.Count -ne 2 -or -not [int]::TryParse($lines[1], [ref]$assertions) -or $assertions -lt 1) {
                throw 'EditorConfig fragment consumer returned invalid observations.'
            }
            $version = $lines[0]
            $consumer = 'EditorConfig Python reference implementation'
        }
        elseif ($name -ceq '.editorconfig') {
            $tool = Get-Command $Python -ErrorAction Stop
            $script = @'
import importlib.metadata
from pathlib import Path
import editorconfig

root = Path.cwd()
cases = {
    "sample.txt": {"charset": "utf-8", "end_of_line": "crlf", "indent_size": "4", "insert_final_newline": "true", "trim_trailing_whitespace": "true"},
    "sample.yaml": {"indent_size": "2"},
    "sample.md": {"trim_trailing_whitespace": "false"},
    "sample.go": {"indent_style": "tab", "end_of_line": "lf"},
    "sample.sh": {"end_of_line": "lf"},
    "Makefile": {"indent_style": "tab", "end_of_line": "lf"},
    "Dockerfile": {"end_of_line": "lf"},
}
count = 0
for name, expected in cases.items():
    values = editorconfig.get_properties(str(root / name))
    for key, value in expected.items():
        if values.get(key) != value:
            raise RuntimeError(f"{name}: {key} expected {value}, got {values.get(key)}")
        count += 1
print(importlib.metadata.version("EditorConfig"))
print(count)
'@
            [IO.File]::WriteAllText((Join-Path $directory 'probe.py'), $script, $utf8)
            $result = Invoke-CommonTemplateProcess -Command $tool.Source -Arguments @('probe.py') -Directory $directory
            if ($result.ExitCode -ne 0) { throw "EditorConfig consumer failed: $($result.Error) $($result.Output)" }
            $lines = @($result.Output.Trim() -split '\r?\n')
            if ($lines.Count -ne 2 -or -not [int]::TryParse($lines[1], [ref]$assertions) -or $assertions -lt 1) {
                throw 'EditorConfig consumer returned invalid observations.'
            }
            $version = $lines[0]
            $consumer = 'EditorConfig Python reference implementation'
        }
        elseif ($name -ceq '.gitattributes') {
            $git = Get-Command git -ErrorAction Stop
            $empty = Join-Path $directory 'empty-config'
            [IO.File]::WriteAllText($empty, '', $utf8)
            $environment = @{ GIT_CONFIG_NOSYSTEM = '1'; GIT_CONFIG_GLOBAL = $empty; GIT_ATTR_NOSYSTEM = '1' }
            foreach ($argsList in @(@('init', '--quiet'), @('config', 'core.autocrlf', 'false'), @('config', 'core.safecrlf', 'false'))) {
                $result = Invoke-CommonTemplateProcess -Command $git.Source -Arguments $argsList -Directory $directory -Environment $environment
                if ($result.ExitCode -ne 0) { throw "Git setup failed: $($result.Error)" }
            }
            $probes = @('sample.txt', 'sample.sh', 'sample.go', 'Dockerfile', 'sample.png')
            foreach ($probe in $probes) { [IO.File]::WriteAllBytes((Join-Path $directory $probe), [byte[]]@(65, 10, 66, 10)) }
            $result = Invoke-CommonTemplateProcess -Command $git.Source -Arguments (@('add', '--', '.gitattributes') + $probes) -Directory $directory -Environment $environment
            if ($result.ExitCode -ne 0) { throw "Git add failed: $($result.Error)" }
            foreach ($probe in $probes) { [IO.File]::Delete((Join-Path $directory $probe)) }
            $result = Invoke-CommonTemplateProcess -Command $git.Source -Arguments @('checkout-index', '--force', '--all') -Directory $directory -Environment $environment
            if ($result.ExitCode -ne 0) { throw "Git checkout failed: $($result.Error)" }
            foreach ($probe in $probes) {
                $bytes = [IO.File]::ReadAllBytes((Join-Path $directory $probe))
                $actual = [Convert]::ToHexString($bytes)
                $expected = if ($probe -ceq 'sample.txt') { '410D0A420D0A' } else { '410A420A' }
                if ($actual -cne $expected) { throw "Git checkout bytes differ for $probe. Expected $expected, got $actual" }
                $assertions++
            }
            $result = Invoke-CommonTemplateProcess -Command $git.Source -Arguments @('check-attr', 'text', 'diff', 'merge', '--', 'sample.png') -Directory $directory -Environment $environment
            foreach ($attribute in @('text', 'diff', 'merge')) {
                if ($result.ExitCode -ne 0 -or $result.Output -notmatch "sample\.png:\s+${attribute}:\s+unset") { throw "Git binary attribute missing: $attribute" }
                $assertions++
            }
            $version = (Invoke-CommonTemplateProcess -Command $git.Source -Arguments @('--version') -Directory $directory -Environment $environment).Output.Trim()
            $consumer = 'Git attributes checkout'
        }
        else {
            $command = Get-Command $Codex -CommandType Application -ErrorAction Stop | Select-Object -First 1
            $homePath = Join-Path $directory 'codex-home'
            $null = New-Item -ItemType Directory -Path $homePath
            Copy-Item -LiteralPath $source -Destination (Join-Path $homePath 'config.toml')
            $environment = @{ CODEX_HOME = $homePath }
            $executable = $command.Source
            $prefix = @()
            if ([IO.Path]::GetExtension($executable) -in @('.cmd', '.bat')) {
                $prefix = @('/d', '/c', $executable)
                $executable = $env:ComSpec
            }
            $result = Invoke-CommonTemplateProcess -Command $executable -Arguments ($prefix + @('mcp', 'list', '--json')) -Directory $directory -Environment $environment
            if ($result.ExitCode -ne 0 -or $result.Error -match 'failed to load') { throw "Codex configuration load failed: $($result.Error) $($result.Output)" }
            $servers = @($result.Output | ConvertFrom-Json -ErrorAction Stop)
            $server = @($servers | Where-Object name -ceq 'openaiDeveloperDocs')
            if ($server.Count -ne 1 -or -not $server[0].enabled -or $server[0].transport.url -cne 'https://developers.openai.com/mcp') {
                throw 'Codex did not load the configured MCP server.'
            }
            $assertions += 3
            $configPath = Join-Path $homePath 'config.toml'
            $original = [IO.File]::ReadAllText($configPath)
            $invalid = $original.Replace('sandbox_mode = "workspace-write"', 'sandbox_mode = "invalid-test-mode"')
            if ($invalid -ceq $original) { throw 'Codex negative control could not be constructed.' }
            [IO.File]::WriteAllText($configPath, $invalid, $utf8)
            $negative = Invoke-CommonTemplateProcess -Command $executable -Arguments ($prefix + @('mcp', 'list', '--json')) -Directory $directory -Environment $environment
            if ($negative.Error -notmatch 'invalid-test-mode') { throw 'Codex did not reject the invalid sandbox mode.' }
            $assertions++
            [IO.File]::WriteAllText($configPath, $original, $utf8)
            $version = (Invoke-CommonTemplateProcess -Command $executable -Arguments ($prefix + @('--version')) -Directory $directory -Environment $environment).Output.Trim()
            $consumer = 'Codex CLI configuration loader'
        }
        return [ordered]@{
            tool = $consumer
            toolVersion = $version
            metrics = [ordered]@{ syntaxParsePassed = 1; consumerLoadPassed = 1; consumerAssertionsPassed = $assertions; consumerAssertionsFailed = 0 }
            observations = [ordered]@{ testedPath = $relative }
        }
    }
    finally {
        if (Test-Path -LiteralPath $directory) { Remove-Item -LiteralPath $directory -Recurse -Force }
    }
}

Export-ModuleMember -Function Get-CommonTemplateVerification
