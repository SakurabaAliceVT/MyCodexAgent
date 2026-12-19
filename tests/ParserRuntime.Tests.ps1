BeforeAll {
    $script:RuntimeModulePath = Join-Path $PSScriptRoot '..\scripts\ParserRuntime.psm1'
    Import-Module $script:RuntimeModulePath -Force

    function New-PythonShim {
        [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Low')]
        param(
            [string]$Name,
            [string]$VersionOutput,
            [string]$ProbeOutput,
            [int]$ProbeExitCode = 0,
            [string]$ParserOutput = '{"available":true,"results":[]}',
            [int]$ParserExitCode = 0
        )

        $ShimPath = Join-Path $TestDrive $Name
        $ShimContent = @"
@echo off
if "%1"=="--version" (
  echo $VersionOutput
  exit /b 0
)
if "%1"=="-c" (
  echo $ProbeOutput
  exit /b $ProbeExitCode
)
echo $ParserOutput
exit /b $ParserExitCode
"@
        if ($PSCmdlet.ShouldProcess($ShimPath, 'Create a Python runtime test shim')) {
            [IO.File]::WriteAllText($ShimPath, $ShimContent, [Text.Encoding]::ASCII)
        }
        return $ShimPath
    }

    function New-RepositoryFixture {
        [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Low')]
        param([Parameter(Mandatory)][string]$Name)

        $SourceRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
        $FixtureRoot = Join-Path $TestDrive $Name
        $null = New-Item -ItemType Directory -Path $FixtureRoot
        $SourcePaths = @(& git -C $SourceRoot ls-files)
        foreach ($RelativePath in $SourcePaths) {
            $SourcePath = Join-Path $SourceRoot $RelativePath
            if (-not (Test-Path -LiteralPath $SourcePath -PathType Leaf)) { throw "Tracked fixture source is missing: $RelativePath" }
            $DestinationPath = Join-Path $FixtureRoot $RelativePath
            $DestinationDirectory = Split-Path -Parent $DestinationPath
            $null = New-Item -ItemType Directory -Path $DestinationDirectory -Force
            Copy-Item -LiteralPath $SourcePath -Destination $DestinationPath
        }
        $TrackedPathSet = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach ($RelativePath in $SourcePaths) { $null = $TrackedPathSet.Add($RelativePath.Replace('\', '/')) }
        foreach ($InventoryRelativePath in @('docs/trackedFileInventory.csv', 'docs/verification/codeInventory.csv')) {
            $InventoryPath = Join-Path $FixtureRoot $InventoryRelativePath
            $InventoryRows = @(Import-Csv -LiteralPath $InventoryPath | Where-Object { $TrackedPathSet.Contains(([string]$_.path).Replace('\', '/')) })
            $InventoryRows | Export-Csv -LiteralPath $InventoryPath -Encoding utf8NoBOM
        }
        & git -C $FixtureRoot init --quiet
        & git -C $FixtureRoot add --all -- .
        return $FixtureRoot
    }

    $script:OriginalPythonExecutable = $env:MYCODEXAGENT_PYTHON
    $PythonCandidates = [Collections.Generic.List[string]]::new()
    if (-not [string]::IsNullOrWhiteSpace($env:MYCODEXAGENT_PYTHON)) { $PythonCandidates.Add($env:MYCODEXAGENT_PYTHON) }
    foreach ($PythonPath in @(Get-ChildItem -LiteralPath $env:TEMP -Directory -Filter 'MyCodexAgent-Python-*' -ErrorAction SilentlyContinue | ForEach-Object { Join-Path $_.FullName 'Scripts/python.exe' })) { $PythonCandidates.Add($PythonPath) }
    $PythonInstallRoot = Join-Path $env:LOCALAPPDATA 'Programs/Python'
    foreach ($PythonPath in @(Get-ChildItem -LiteralPath $PythonInstallRoot -Directory -Filter 'Python*' -ErrorAction SilentlyContinue | ForEach-Object { Join-Path $_.FullName 'python.exe' })) { $PythonCandidates.Add($PythonPath) }
    $script:ValidatedPythonExecutable = $null
    foreach ($PythonCandidate in $PythonCandidates | Select-Object -Unique) {
        $CandidateRuntime = Resolve-ParserRuntime -PythonExecutable $PythonCandidate
        if ($CandidateRuntime.IsAvailable) {
            $script:ValidatedPythonExecutable = $PythonCandidate
            break
        }
    }
    if ($null -eq $script:ValidatedPythonExecutable) { throw 'ParserRuntime.Tests.ps1 requires an installed Python 3.11+ runtime with PyYAML 6.0.4 for its real parser integration cases.' }
    $env:MYCODEXAGENT_PYTHON = $script:ValidatedPythonExecutable
}

AfterAll {
    $env:MYCODEXAGENT_PYTHON = $script:OriginalPythonExecutable
}

Describe 'Python parser runtime selection' {
    It 'excludes untracked CI evidence files from repository fixtures' {
        $SourceRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
        $EvidenceDirectory = Join-Path $SourceRoot 'quality-evidence'
        $EvidenceDirectoryExisted = Test-Path -LiteralPath $EvidenceDirectory -PathType Container
        $EvidencePath = Join-Path $EvidenceDirectory ('parser-fixture-sentinel-' + [guid]::NewGuid().ToString('N') + '.log')
        $null = New-Item -ItemType Directory -Path $EvidenceDirectory -Force
        [IO.File]::WriteAllText($EvidencePath, 'ephemeral CI output', [Text.UTF8Encoding]::new($false))
        try {
            $FixtureRoot = New-RepositoryFixture -Name 'untracked-ci-evidence-fixture' -Confirm:$false
            Test-Path -LiteralPath (Join-Path $FixtureRoot ([IO.Path]::GetRelativePath($SourceRoot, $EvidencePath))) | Should -BeFalse
        }
        finally {
            Remove-Item -LiteralPath $EvidencePath -Force -ErrorAction SilentlyContinue
            if (-not $EvidenceDirectoryExisted) { Remove-Item -LiteralPath $EvidenceDirectory -Force -ErrorAction SilentlyContinue }
        }
    }

    It 'accepts one interpreter that meets the Python and PyYAML requirements' {
        $Shim = New-PythonShim -Name 'valid-python.cmd' -VersionOutput 'Python 3.12.7' -ProbeOutput '{"executable":"fixture-python","pythonVersion":"3.12.7","yamlVersion":"6.0.4"}' -Confirm:$false

        $Runtime = Resolve-ParserRuntime -PythonExecutable $Shim

        $Runtime.IsAvailable | Should -BeTrue
        $Runtime.PythonVersion | Should -Be '3.12.7'
        $Runtime.YamlVersion | Should -Be '6.0.4'
    }

    It 'rejects Python versions below the parser minimum before dependency probing' {
        $Shim = New-PythonShim -Name 'old-python.cmd' -VersionOutput 'Python 3.10.8' -ProbeOutput 'should not be reached' -Confirm:$false

        $Runtime = Test-ParserRuntime -Command $Shim -RequiredYamlVersion '6.0.4'

        $Runtime.IsValid | Should -BeFalse
        $Runtime.Error | Should -Match 'Python 3.11 or later'
    }

    It 'rejects a runtime without PyYAML' {
        $Shim = New-PythonShim -Name 'missing-yaml.cmd' -VersionOutput 'Python 3.12.7' -ProbeOutput 'ModuleNotFoundError: No module named yaml' -ProbeExitCode 1 -Confirm:$false

        $Runtime = Test-ParserRuntime -Command $Shim -RequiredYamlVersion '6.0.4'

        $Runtime.IsValid | Should -BeFalse
        $Runtime.Error | Should -Match 'PyYAML 6.0.4'
    }

    It 'rejects invalid output from the dependency probe' {
        $Shim = New-PythonShim -Name 'invalid-probe.cmd' -VersionOutput 'Python 3.12.7' -ProbeOutput 'not json' -Confirm:$false

        $Runtime = Test-ParserRuntime -Command $Shim -RequiredYamlVersion '6.0.4'

        $Runtime.IsValid | Should -BeFalse
        $Runtime.Error | Should -Match 'invalid output'
    }

    It 'rejects output that does not identify a Python version' {
        $Shim = New-PythonShim -Name 'unknown-version.cmd' -VersionOutput 'Python development build' -ProbeOutput '{}' -Confirm:$false

        $Runtime = Test-ParserRuntime -Command $Shim -RequiredYamlVersion '6.0.4'

        $Runtime.IsValid | Should -BeFalse
        $Runtime.Error | Should -Match 'could not be determined'
    }

    It 'rejects a PyYAML version below the repository pin' {
        $Shim = New-PythonShim -Name 'old-yaml.cmd' -VersionOutput 'Python 3.12.7' -ProbeOutput '{"executable":"fixture-python","pythonVersion":"3.12.7","yamlVersion":"6.0.1"}' -Confirm:$false

        $Runtime = Test-ParserRuntime -Command $Shim -RequiredYamlVersion '6.0.4'

        $Runtime.IsValid | Should -BeFalse
        $Runtime.Error | Should -Match 'PyYAML 6.0.4 or later'
    }

    It 'rejects a configured executable that does not exist' {
        $MissingExecutable = Join-Path $TestDrive 'missing-python.exe'

        $Runtime = Resolve-ParserRuntime -PythonExecutable $MissingExecutable

        $Runtime.IsAvailable | Should -BeFalse
        $Runtime.Error | Should -Match 'does not exist'
    }

    It 'selects only an interpreter whose parser dependency is available' {
        $Runtime = Resolve-ParserRuntime

        if ($Runtime.IsAvailable) {
            $Runtime.PythonVersion | Should -Not -BeNullOrEmpty
            $Runtime.YamlVersion | Should -Not -BeNullOrEmpty
        }
        else {
            $Runtime.Error | Should -Not -BeNullOrEmpty
        }
    }

    It 'reports when no Python command is available' {
        $PreviousPython = $env:MYCODEXAGENT_PYTHON
        $env:MYCODEXAGENT_PYTHON = $null
        try {
            InModuleScope ParserRuntime {
                Mock Get-Command { return $null } -ParameterFilter { $Name -in @('py', 'python') }

                $Runtime = Resolve-ParserRuntime

                $Runtime.IsAvailable | Should -BeFalse
                $Runtime.Error | Should -Match 'Python 3.11\+'
            }
        }
        finally { $env:MYCODEXAGENT_PYTHON = $PreviousPython }
    }

    It 'passes the full tracked-file validator with the configured Python environment' {
        $PythonExecutable = $env:MYCODEXAGENT_PYTHON
        $PythonExecutable | Should -Not -BeNullOrEmpty
        $RepositoryRoot = New-RepositoryFixture -Name 'full-validator-pass-fixture' -Confirm:$false

        $Output = . (Join-Path $PSScriptRoot '..\scripts\Test-Repository.ps1') -RepositoryRoot $RepositoryRoot -Format Console
        $Result = $Output | Where-Object { $_ -is [pscustomobject] -and $_.PSObject.Properties.Name -contains 'status' } | Select-Object -Last 1

        $Result.status | Should -Be 'pass'
        $Result.trackedFileCount | Should -BeGreaterThan 0
    }

    It 'fails the full validator when Python lacks the pinned YAML dependency' {
        $PythonShim = New-PythonShim -Name 'validator-missing-yaml.cmd' -VersionOutput 'Python 3.12.7' -ProbeOutput 'ModuleNotFoundError: No module named yaml' -ProbeExitCode 1 -Confirm:$false
        $RepositoryRoot = New-RepositoryFixture -Name 'validator-missing-yaml-fixture' -Confirm:$false

        $PreviousPython = $env:MYCODEXAGENT_PYTHON
        $env:MYCODEXAGENT_PYTHON = $PythonShim
        try {
            $Output = . (Join-Path $PSScriptRoot '..\scripts\Test-Repository.ps1') -RepositoryRoot $RepositoryRoot -Format Console
            $Result = $Output | Where-Object { $_ -is [pscustomobject] -and $_.PSObject.Properties.Name -contains 'status' } | Select-Object -Last 1
        }
        finally { $env:MYCODEXAGENT_PYTHON = $PreviousPython }

        $Result.status | Should -Be 'notRun'
        ($Result.findings | Where-Object testId -like '*V02*' | ForEach-Object message) -join ' ' | Should -Match 'PyYAML 6.0.4'
    }

    It 'rejects repository policy, path, metadata, encoding, and secret violations' {
        $FixtureRoot = New-RepositoryFixture -Name 'invalid-repository-fixture' -Confirm:$false
        $ReadmePath = Join-Path $FixtureRoot 'README.md'
        [IO.File]::AppendAllText($ReadmePath, "`r`n[missing](../outside.md)`r`n[untracked](untracked-target.md)`r`n[absolute](C:/outside.md)`r`n", [Text.UTF8Encoding]::new($false))
        & git -C $FixtureRoot rm --force --quiet policies/authority.md agents/architect.toml skills/architecture-design/SKILL.md
        $AgentsInstructionPath = Join-Path $FixtureRoot 'AGENTS.md'
        $AgentsInstruction = [IO.File]::ReadAllText($AgentsInstructionPath)
        [IO.File]::WriteAllText($AgentsInstructionPath, $AgentsInstruction.Replace('authority.md', ''), [Text.UTF8Encoding]::new($false))

        $AgentPath = Join-Path $FixtureRoot 'agents/debugger.toml'
        $AgentText = [IO.File]::ReadAllText($AgentPath)
        $AgentText = [regex]::Replace($AgentText, '(?m)^model\s*=.*\r?\n', '')
        [IO.File]::WriteAllText($AgentPath, $AgentText, [Text.UTF8Encoding]::new($false))

        $ConfigPath = Join-Path $FixtureRoot 'config.toml'
        $ConfigText = [IO.File]::ReadAllText($ConfigPath)
        $ConfigText = [regex]::Replace($ConfigText, '(?m)^approval_policy\s*=.*\r?\n', '')
        [IO.File]::WriteAllText($ConfigPath, "model = `"gpt-6-luna`"`r`n" + $ConfigText, [Text.UTF8Encoding]::new($false))

        $TemplateRoot = Join-Path $FixtureRoot 'templates/common'
        [IO.File]::WriteAllText((Join-Path $TemplateRoot 'unknown-variable.txt'), '@NotDeclared@' + "`r`n", [Text.UTF8Encoding]::new($false))
        [IO.File]::WriteAllText((Join-Path $TemplateRoot 'wrong-crlf.txt'), 'wrong LF' + "`n", [Text.UTF8Encoding]::new($false))
        [IO.File]::WriteAllBytes((Join-Path $TemplateRoot 'utf8-bom.txt'), [byte[]](0xEF, 0xBB, 0xBF, 0x41, 0x0D, 0x0A))
        [IO.File]::WriteAllBytes((Join-Path $TemplateRoot 'invalid-utf8.txt'), [byte[]](0xFF, 0xFE, 0x41, 0x0D, 0x0A))
        [IO.File]::WriteAllText((Join-Path $TemplateRoot 'missing-newline.txt'), 'missing newline', [Text.UTF8Encoding]::new($false))
        $Secret = 'ghp_' + ('0123456789' * 4)
        [IO.File]::WriteAllText((Join-Path $TemplateRoot 'credential.txt'), $Secret + "`r`n", [Text.UTF8Encoding]::new($false))
        [IO.File]::WriteAllText((Join-Path $TemplateRoot 'wrong-go-line-ending.go'), 'package fixture' + "`r`n", [Text.UTF8Encoding]::new($false))
        [IO.File]::WriteAllBytes((Join-Path $TemplateRoot 'binary.bin'), [byte[]](0x41, 0x00, 0x42))
        [IO.File]::WriteAllBytes((Join-Path $TemplateRoot 'known-binary.png'), [byte[]](0x89, 0x50, 0x4E, 0x47, 0x00))
        [IO.File]::WriteAllText((Join-Path $FixtureRoot 'untracked-target.md'), "untracked file`r`n", [Text.UTF8Encoding]::new($false))
        & git -C $FixtureRoot add --all -- .
        & git -C $FixtureRoot reset --quiet -- untracked-target.md

        $Output = . (Join-Path $PSScriptRoot '..\scripts\Test-Repository.ps1') -RepositoryRoot $FixtureRoot -Format Console
        $Result = $Output | Where-Object { $_ -is [pscustomobject] -and $_.PSObject.Properties.Name -contains 'status' } | Select-Object -Last 1
        $AllFindings = $Result.findings | ForEach-Object message | Out-String

        $Result.status | Should -Be 'fail'
        $AllFindings | Should -Match 'Required common policy is missing or not tracked'
        $AllFindings | Should -Match 'Required common policy is not referenced by AGENTS.md'
        $AllFindings | Should -Match 'Markdown reference is missing or escapes the repository'
        ($Result.findings | Where-Object message -match 'C:/outside\.md') | Should -BeNullOrEmpty
        $AllFindings | Should -Match 'Expected 13 agents'
        $AllFindings | Should -Match 'Expected 13 skills'
        $AllFindings | Should -Match 'Required approved agent fields are missing or invalid'
        $AllFindings | Should -Match 'Main-agent model or reasoning must remain user-selected'
        $AllFindings | Should -Match 'Template variable is not declared'
        $AllFindings | Should -Match 'expected LF'
        $AllFindings | Should -Match 'credential pattern found'
        ($Output -join "`n") | Should -Not -Match $Secret
    }

    It 'rejects an invalid variable catalog and an empty Git index' {
        $FixtureRoot = New-RepositoryFixture -Name 'invalid-variable-catalog-fixture' -Confirm:$false
        [IO.File]::WriteAllText((Join-Path $FixtureRoot 'templates/variables.json'), '{invalid', [Text.UTF8Encoding]::new($false))
        & git -C $FixtureRoot add -- templates/variables.json
        $Output = . (Join-Path $PSScriptRoot '..\scripts\Test-Repository.ps1') -RepositoryRoot $FixtureRoot -Format Console
        $Result = $Output | Where-Object { $_ -is [pscustomobject] -and $_.PSObject.Properties.Name -contains 'status' } | Select-Object -Last 1
        $Result.status | Should -Be 'fail'
        ($Result.findings | Where-Object testId -like '*V04*' | ForEach-Object message) -join ' ' | Should -Match 'invalid JSON'

        $EmptyRepository = Join-Path $TestDrive 'empty-git-repository'
        $null = New-Item -ItemType Directory -Path $EmptyRepository
        & git -C $EmptyRepository init --quiet
        { . (Join-Path $PSScriptRoot '..\scripts\Test-Repository.ps1') -RepositoryRoot $EmptyRepository -Format Console } | Should -Throw -ExpectedMessage '*Git returned no tracked files*'
        $OutsideGit = Join-Path $TestDrive 'not-git-repository'
        $null = New-Item -ItemType Directory -Path $OutsideGit
        { . (Join-Path $PSScriptRoot '..\scripts\Test-Repository.ps1') -RepositoryRoot $OutsideGit -Format Console } | Should -Throw -ExpectedMessage '*Git working tree*'
    }

    It 'detects a required policy that remains tracked but is missing from the working tree' {
        $FixtureRoot = New-RepositoryFixture -Name 'tracked-policy-missing-from-worktree-fixture' -Confirm:$false
        Remove-Item -LiteralPath (Join-Path $FixtureRoot 'policies/authority.md') -Force

        $Output = . (Join-Path $PSScriptRoot '..\scripts\Test-Repository.ps1') -RepositoryRoot $FixtureRoot -Format Console
        $Result = $Output | Where-Object { $_ -is [pscustomobject] -and $_.PSObject.Properties.Name -contains 'status' } | Select-Object -Last 1

        $Result.status | Should -Be 'fail'
        ($Result.findings | Where-Object path -eq 'AGENTS.md' | ForEach-Object message) -join ' ' | Should -Match 'Required common policy is missing or not tracked: policies/authority.md'
        ($Result.findings | Where-Object path -eq 'policies/authority.md' | ForEach-Object message) -join ' ' | Should -Match 'Tracked Markdown file is missing from the working tree'
    }

    It 'rejects template variables when their catalog is absent' {
        $FixtureRoot = New-RepositoryFixture -Name 'missing-variable-catalog-fixture' -Confirm:$false
        & git -C $FixtureRoot rm --force --quiet templates/variables.json
        [IO.File]::WriteAllText((Join-Path $FixtureRoot 'templates/common/missing-catalog-variable.txt'), '@FixtureVariable@' + "`r`n", [Text.UTF8Encoding]::new($false))
        & git -C $FixtureRoot add -- templates/common/missing-catalog-variable.txt

        $Output = . (Join-Path $PSScriptRoot '..\scripts\Test-Repository.ps1') -RepositoryRoot $FixtureRoot -Format Console
        $Result = $Output | Where-Object { $_ -is [pscustomobject] -and $_.PSObject.Properties.Name -contains 'status' } | Select-Object -Last 1

        $Result.status | Should -Be 'fail'
        ($Result.findings | ForEach-Object message) -join ' ' | Should -Match 'Template variables exist but templates/variables.json is missing'
    }

    It 'distinguishes unavailable parser results, malformed output, rejected files, and unexplained nonzero exits' {
        $FixtureRoot = New-RepositoryFixture -Name 'parser-output-status-fixture' -Confirm:$false
        $ValidatorPath = Join-Path $PSScriptRoot '..\scripts\Test-Repository.ps1'
        $PreviousPython = $env:MYCODEXAGENT_PYTHON
        try {
            $UnavailableShim = New-PythonShim -Name 'parser-unavailable.cmd' -VersionOutput 'Python 3.12.7' -ProbeOutput '{"executable":"fixture-python","pythonVersion":"3.12.7","yamlVersion":"6.0.4"}' -ParserOutput '{"available":false,"error":"fixture parser unavailable"}' -ParserExitCode 2 -Confirm:$false
            $env:MYCODEXAGENT_PYTHON = $UnavailableShim
            $UnavailableOutput = . $ValidatorPath -RepositoryRoot $FixtureRoot -Format Json
            $UnavailableResult = $UnavailableOutput | Where-Object { $_ -is [pscustomobject] -and $_.PSObject.Properties.Name -contains 'status' } | Select-Object -Last 1
            if ($UnavailableResult.status -ne 'notRun') {
                throw "Expected parser unavailability to be notRun; got '$($UnavailableResult.status)'. Findings: $(ConvertTo-Json -InputObject @($UnavailableResult.findings) -Compress -Depth 8)"
            }
            $UnavailableResult.status | Should -Be 'notRun'
            $JsonLine = $UnavailableOutput | Where-Object { $_ -is [string] -and $_.StartsWith('JSON: ') } | Select-Object -First 1
            $JsonLine | Should -Match '^JSON: \{.*"status":"notRun"'
            ($UnavailableResult.findings | ForEach-Object message) -join ' ' | Should -Match 'fixture parser unavailable'

            $MalformedShim = New-PythonShim -Name 'parser-malformed-json.cmd' -VersionOutput 'Python 3.12.7' -ProbeOutput '{"executable":"fixture-python","pythonVersion":"3.12.7","yamlVersion":"6.0.4"}' -ParserOutput 'not JSON' -ParserExitCode 1 -Confirm:$false
            $env:MYCODEXAGENT_PYTHON = $MalformedShim
            $MalformedOutput = . $ValidatorPath -RepositoryRoot $FixtureRoot -Format Console
            $MalformedResult = $MalformedOutput | Where-Object { $_ -is [pscustomobject] -and $_.PSObject.Properties.Name -contains 'status' } | Select-Object -Last 1
            $MalformedResult.status | Should -Be 'fail'
            ($MalformedResult.findings | ForEach-Object message) -join ' ' | Should -Match 'Format parser returned invalid JSON'

            $RejectedShim = New-PythonShim -Name 'parser-rejected-item.cmd' -VersionOutput 'Python 3.12.7' -ProbeOutput '{"executable":"fixture-python","pythonVersion":"3.12.7","yamlVersion":"6.0.4"}' -ParserOutput '{"available":true,"results":[{"path":"config.toml","parser":"toml","status":"fail","error":"invalid TOML fixture"}]}' -ParserExitCode 1 -Confirm:$false
            $env:MYCODEXAGENT_PYTHON = $RejectedShim
            $RejectedOutput = . $ValidatorPath -RepositoryRoot $FixtureRoot -Format Console
            $RejectedResult = $RejectedOutput | Where-Object { $_ -is [pscustomobject] -and $_.PSObject.Properties.Name -contains 'status' } | Select-Object -Last 1
            $RejectedResult.status | Should -Be 'fail'
            ($RejectedResult.findings | ForEach-Object message) -join ' ' | Should -Match 'Parser rejected input: invalid TOML fixture'

            $UnexpectedExitShim = New-PythonShim -Name 'parser-unexplained-exit.cmd' -VersionOutput 'Python 3.12.7' -ProbeOutput '{"executable":"fixture-python","pythonVersion":"3.12.7","yamlVersion":"6.0.4"}' -ParserOutput '{"available":true,"results":[]}' -ParserExitCode 1 -Confirm:$false
            $env:MYCODEXAGENT_PYTHON = $UnexpectedExitShim
            $ExitOutput = . $ValidatorPath -RepositoryRoot $FixtureRoot -Format Console
            $ExitResult = $ExitOutput | Where-Object { $_ -is [pscustomobject] -and $_.PSObject.Properties.Name -contains 'status' } | Select-Object -Last 1
            $ExitResult.status | Should -Be 'fail'
            ($ExitResult.findings | ForEach-Object message) -join ' ' | Should -Match 'Format parser exited unsuccessfully'
        }
        finally { $env:MYCODEXAGENT_PYTHON = $PreviousPython }
    }

    It 'reports successful parser results and emits both console and JSON output' {
        $FixtureRoot = New-RepositoryFixture -Name 'parser-success-result-fixture' -Confirm:$false
        $ValidatorPath = Join-Path $PSScriptRoot '..\scripts\Test-Repository.ps1'
        $PreviousPython = $env:MYCODEXAGENT_PYTHON
        try {
            $PassingShim = New-PythonShim -Name 'parser-passing-item.cmd' -VersionOutput 'Python 3.12.7' -ProbeOutput '{"executable":"fixture-python","pythonVersion":"3.12.7","yamlVersion":"6.0.4"}' -ParserOutput '{"available":true,"results":[{"path":"config.toml","parser":"tomllib","status":"pass","error":""}]}' -Confirm:$false
            $env:MYCODEXAGENT_PYTHON = $PassingShim

            $Output = & $ValidatorPath -RepositoryRoot $FixtureRoot -Format Both
            $ConsoleLine = $Output | Where-Object { $_ -is [string] -and $_ -match '^Overall: pass;' } | Select-Object -First 1
            $JsonLine = $Output | Where-Object { $_ -is [string] -and $_.StartsWith('JSON: ') } | Select-Object -First 1
            $Result = ($JsonLine -replace '^JSON: ', '') | ConvertFrom-Json

            if ($Result.status -ne 'pass') {
                throw "Expected parser success to pass; got '$($Result.status)'. Findings: $(ConvertTo-Json -InputObject @($Result.findings) -Compress -Depth 8)"
            }
            $Result.status | Should -Be 'pass'
            ($Result.findings | Where-Object path -eq 'config.toml' | ForEach-Object message) -join ' ' | Should -Match 'Parsed as tomllib'
            $ConsoleLine | Should -Match '^Overall: pass;'
            $JsonLine | Should -Match '^JSON: \{.*"status":"pass"'
        }
        finally { $env:MYCODEXAGENT_PYTHON = $PreviousPython }
    }

    It 'uses the repository containing the validator when RepositoryRoot is omitted' {
        $Output = . (Join-Path $PSScriptRoot '..\scripts\Test-Repository.ps1')
        $Result = $Output | Where-Object { $_ -is [pscustomobject] -and $_.PSObject.Properties.Name -contains 'status' } | Select-Object -Last 1

        $Result.repository | Should -Be ([IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..')))
    }

    It 'returns a nonzero process exit when the repository validation result fails' {
        $FixtureRoot = New-RepositoryFixture -Name 'failing-process-exit-fixture' -Confirm:$false
        [IO.File]::WriteAllText((Join-Path $FixtureRoot 'templates/variables.json'), '{invalid', [Text.UTF8Encoding]::new($false))
        & git -C $FixtureRoot add -- templates/variables.json
        $ValidatorPath = Join-Path $PSScriptRoot '..\scripts\Test-Repository.ps1'
        { & $ValidatorPath -RepositoryRoot $FixtureRoot -Format Json } | Should -Throw -ExpectedMessage '*Repository validation did not pass*'
        $PowerShellPath = (Get-Process -Id $PID).Path
        $ChildOutput = & $PowerShellPath -NoLogo -NoProfile -Command "& '$ValidatorPath' -RepositoryRoot '$FixtureRoot' -Format Json" 2>&1
        $ChildExitCode = $LASTEXITCODE

        $ChildExitCode | Should -Be 1
        ($ChildOutput -join "`n") | Should -Match '"status":"fail"'
        ($ChildOutput -join "`n") | Should -Match 'Variable catalog is invalid JSON or has an invalid structure'
    }

    It 'uses real TOML and JSON parsers to reject consumer-semantic configuration errors' {
        $FixtureRoot = New-RepositoryFixture -Name 'semantic-config-fixture' -Confirm:$false
        $ConfigPath = Join-Path $FixtureRoot 'config.toml'
        $ConfigText = [IO.File]::ReadAllText($ConfigPath).Replace('approval_policy = "on-request"', 'approval_policy = "never"')
        [IO.File]::WriteAllText($ConfigPath, $ConfigText, [Text.UTF8Encoding]::new($false))
        $HooksPath = Join-Path $FixtureRoot 'hooks/hooks.json'
        $Hooks = Get-Content -Raw -LiteralPath $HooksPath | ConvertFrom-Json -AsHashtable
        $Hooks.hooks.SessionStart[0].hooks[0].timeout = 31
        [IO.File]::WriteAllText($HooksPath, (ConvertTo-Json -InputObject $Hooks -Depth 20), [Text.UTF8Encoding]::new($false))
        & git -C $FixtureRoot add -- config.toml hooks/hooks.json

        $PythonExecutable = $env:MYCODEXAGENT_PYTHON
        $Output = & $PythonExecutable (Join-Path $FixtureRoot 'scripts/ParseFormats.py') $FixtureRoot
        $ParserExitCode = $LASTEXITCODE
        $Result = $Output | ConvertFrom-Json

        $ParserExitCode | Should -Be 1
        ($Result.results | Where-Object path -eq 'config.toml').status | Should -Be 'fail'
        ($Result.results | Where-Object path -eq 'hooks/hooks.json').status | Should -Be 'fail'
    }

    It 'accepts only the approved per-event Hook timeout limits' {
        $FixtureRoot = New-RepositoryFixture -Name 'hook-timeout-boundary-fixture' -Confirm:$false
        $HooksPath = Join-Path $FixtureRoot 'hooks/hooks.json'
        $OriginalContent = [IO.File]::ReadAllText($HooksPath)
        $Hooks = ConvertFrom-Json -InputObject $OriginalContent -AsHashtable
        $Hooks.hooks.SessionStart[0].hooks[0].timeout | Should -Be 30
        $Hooks.hooks.PreCompact[0].hooks[0].timeout | Should -Be 30
        $Hooks.hooks.PostCompact[0].hooks[0].timeout | Should -Be 30
        $Hooks.hooks.SessionEnd[0].hooks[0].timeout | Should -Be 3

        $PythonExecutable = $env:MYCODEXAGENT_PYTHON
        foreach ($hookEventName in @('SessionStart', 'PreCompact', 'PostCompact', 'SessionEnd')) {
            $Hooks = ConvertFrom-Json -InputObject $OriginalContent -AsHashtable
            $Hooks.hooks[$hookEventName][0].hooks[0].timeout = if ($hookEventName -eq 'SessionEnd') { 4 } else { 31 }
            [IO.File]::WriteAllText($HooksPath, (ConvertTo-Json -InputObject $Hooks -Depth 20), [Text.UTF8Encoding]::new($false))
            & git -C $FixtureRoot add -- hooks/hooks.json

            $Output = & $PythonExecutable (Join-Path $FixtureRoot 'scripts/ParseFormats.py') $FixtureRoot
            $ParserExitCode = $LASTEXITCODE
            $Result = $Output | ConvertFrom-Json

            $ParserExitCode | Should -Be 1 -Because "$hookEventName must reject a timeout above its approved limit"
            ($Result.results | Where-Object path -eq 'hooks/hooks.json').status | Should -Be 'fail'
        }
    }

    It 'rejects a Hook handler that omits the official required command field' {
        $FixtureRoot = New-RepositoryFixture -Name 'missing-hook-command-fixture' -Confirm:$false
        $HooksPath = Join-Path $FixtureRoot 'hooks/hooks.json'
        $Hooks = Get-Content -Raw -LiteralPath $HooksPath | ConvertFrom-Json -AsHashtable
        $Hooks.hooks.SessionStart[0].hooks[0].Remove('command')
        [IO.File]::WriteAllText($HooksPath, (ConvertTo-Json -InputObject $Hooks -Depth 20), [Text.UTF8Encoding]::new($false))
        & git -C $FixtureRoot add -- hooks/hooks.json

        $PythonExecutable = $env:MYCODEXAGENT_PYTHON
        $Output = & $PythonExecutable (Join-Path $FixtureRoot 'scripts/ParseFormats.py') $FixtureRoot
        $ParserExitCode = $LASTEXITCODE
        $Result = $Output | ConvertFrom-Json

        $ParserExitCode | Should -Be 1
        ($Result.results | Where-Object path -eq 'hooks/hooks.json').status | Should -Be 'fail'
        ($Result.results | Where-Object path -eq 'hooks/hooks.json').error | Should -Match 'requires a command'
    }
}
