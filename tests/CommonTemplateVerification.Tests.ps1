Describe 'Common template consumer verification' {
    BeforeAll {
        $script:Repository = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
        $script:EditorPython = if ($env:MYCODEXAGENT_PYTHON) { $env:MYCODEXAGENT_PYTHON } else { 'python' }
        $script:CodexExecutable = (Get-Command codex -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1).Source
        Import-Module (Join-Path $script:Repository 'scripts/CommonTemplateVerification.psm1') -Force
    }

    It 'checks Git checkout bytes and binary attributes in an isolated repository' {
        $result = Get-CommonTemplateVerification -RepositoryRoot $script:Repository -RelativePath 'templates/common/.gitattributes' -ScratchRoot $TestDrive
        $result.metrics.syntaxParsePassed | Should -Be 1
        $result.metrics.consumerLoadPassed | Should -Be 1
        $result.metrics.consumerAssertionsPassed | Should -Be 8
        $result.metrics.consumerAssertionsFailed | Should -Be 0
        @(Get-ChildItem -LiteralPath $TestDrive -Force).Count | Should -Be 0
    }

    It 'resolves common editor settings for different file types' {
        $python = if ($env:MYCODEXAGENT_PYTHON) { $env:MYCODEXAGENT_PYTHON } else { 'python' }
        $result = Get-CommonTemplateVerification -RepositoryRoot $script:Repository -RelativePath 'templates/common/.editorconfig' -ScratchRoot $TestDrive -Python $python
        $result.metrics.consumerAssertionsPassed | Should -BeGreaterThan 5
        $result.metrics.consumerAssertionsFailed | Should -Be 0
    }

    It 'applies each language EditorConfig fragment to matching and unrelated files' {
        foreach ($language in @('powerShell', 'shellScript', 'cSharp', 'kotlin')) {
            $path = "templates/languages/$language/editorconfig.fragment"
            $result = Get-CommonTemplateVerification -RepositoryRoot $script:Repository -RelativePath $path -ScratchRoot $TestDrive -Python $script:EditorPython
            $result.metrics.consumerAssertionsPassed | Should -BeGreaterThan 1
            $result.metrics.consumerAssertionsFailed | Should -Be 0
        }
        foreach ($language in @('cSharp', 'kotlin')) {
            $path = "docs/verification/samples/languages/$language/.editorconfig"
            (Get-CommonTemplateVerification -RepositoryRoot $script:Repository -RelativePath $path -ScratchRoot $TestDrive -Python $script:EditorPython).metrics.consumerAssertionsPassed | Should -BeGreaterThan 1
        }
    }

    It 'rejects an editor fragment that changes required consumer behavior' {
        $fixture = Join-Path $TestDrive 'editor-fixture'
        $directory = Join-Path $fixture 'templates/languages/shellScript'
        $null = New-Item -ItemType Directory -Path $directory -Force
        [IO.File]::WriteAllText((Join-Path $directory 'editorconfig.fragment'), "[*.sh]`nindent_size = 8`n")
        { Get-CommonTemplateVerification -RepositoryRoot $fixture -RelativePath 'templates/languages/shellScript/editorconfig.fragment' -ScratchRoot $TestDrive -Python $script:EditorPython } | Should -Throw '*fragment consumer failed*'
    }

    It 'loads the supplied Codex configuration and rejects an invalid sandbox setting' {
        $result = Get-CommonTemplateVerification -RepositoryRoot $script:Repository -RelativePath 'config.toml' -ScratchRoot $TestDrive -Codex $script:CodexExecutable
        $result.tool | Should -Be 'Codex CLI configuration loader'
        $result.metrics.consumerAssertionsPassed | Should -Be 4
        @(Get-ChildItem -LiteralPath $TestDrive -Force -Filter 'common-*').Count | Should -Be 0
    }

    It 'rejects paths outside the supported configuration set' {
        { Get-CommonTemplateVerification -RepositoryRoot $script:Repository -RelativePath '../config.toml' -ScratchRoot $TestDrive } | Should -Throw
    }

    It 'rejects missing source files' {
        { Get-CommonTemplateVerification -RepositoryRoot $TestDrive -RelativePath 'config.toml' -ScratchRoot $TestDrive } | Should -Throw
    }

    It 'rejects failed and malformed EditorConfig consumer output' {
        InModuleScope CommonTemplateVerification -Parameters @{ root=$script:Repository; scratch=$TestDrive } {
            param($root,$scratch)
            $paths = @{ RepositoryRoot=$root; ScratchRoot=$scratch }
            Mock Invoke-CommonTemplateProcess { [pscustomobject]@{ ExitCode=1; Output=''; Error='probe failed' } }
            { Get-CommonTemplateVerification @paths -RelativePath 'templates/common/.editorconfig' -Python (Get-Process -Id $PID).Path } | Should -Throw '*probe failed*'
            Mock Invoke-CommonTemplateProcess { [pscustomobject]@{ ExitCode=0; Output='invalid'; Error='' } }
            { Get-CommonTemplateVerification @paths -RelativePath 'templates/common/.editorconfig' -Python (Get-Process -Id $PID).Path } | Should -Throw '*invalid observations*'
            { Get-CommonTemplateVerification @paths -RelativePath 'templates/languages/shellScript/editorconfig.fragment' -Python (Get-Process -Id $PID).Path } | Should -Throw '*invalid observations*'
            Mock Invoke-CommonTemplateProcess { [pscustomobject]@{ ExitCode=1; Output=''; Error='fragment failed' } }
            { Get-CommonTemplateVerification @paths -RelativePath 'templates/languages/shellScript/editorconfig.fragment' -Python (Get-Process -Id $PID).Path } | Should -Throw '*fragment failed*'
        }
    }

    It 'rejects Git setup, staging and checkout failures' {
        InModuleScope CommonTemplateVerification -Parameters @{ root=$script:Repository; scratch=$TestDrive } {
            param($root,$scratch)
            $paths = @{ RepositoryRoot=$root; ScratchRoot=$scratch }
            $original = (Get-Command Invoke-CommonTemplateProcess).ScriptBlock
            foreach ($stage in @('init','add','checkout-index')) {
                Mock Invoke-CommonTemplateProcess {
                    if ($Arguments[0] -eq $stage) {
                        [pscustomobject]@{ ExitCode=1; Output=''; Error='simulated failure' }
                    }
                    else {
                        & $original -Command $Command -Arguments $Arguments -Directory $Directory -Environment $Environment
                    }
                }
                { Get-CommonTemplateVerification @paths -RelativePath 'templates/common/.gitattributes' } | Should -Throw '*simulated failure*'
            }
        }
    }

    It 'rejects missing Codex server and a missing negative-control rejection' {
        InModuleScope CommonTemplateVerification -Parameters @{ root=$script:Repository; scratch=$TestDrive } {
            param($root,$scratch)
            $paths = @{ RepositoryRoot=$root; ScratchRoot=$scratch }
            Mock Invoke-CommonTemplateProcess { [pscustomobject]@{ ExitCode=1; Output=''; Error='load failed' } }
            { Get-CommonTemplateVerification @paths -RelativePath 'config.toml' -Codex (Get-Process -Id $PID).Path } | Should -Throw '*load failed*'
            Mock Invoke-CommonTemplateProcess { [pscustomobject]@{ ExitCode=0; Output='[]'; Error='' } }
            { Get-CommonTemplateVerification @paths -RelativePath 'config.toml' -Codex (Get-Process -Id $PID).Path } | Should -Throw '*configured MCP server*'
            Mock Invoke-CommonTemplateProcess {
                [pscustomobject]@{ ExitCode=0; Output='[{"name":"openaiDeveloperDocs","enabled":true,"transport":{"url":"https://developers.openai.com/mcp"}}]'; Error='' }
            }
            { Get-CommonTemplateVerification @paths -RelativePath 'config.toml' -Codex (Get-Process -Id $PID).Path } | Should -Throw '*invalid sandbox mode*'
        }
    }

    It 'rejects Git attributes that change checkout bytes or omit binary attributes' {
        $fixture = Join-Path $TestDrive 'fixture'
        $common = Join-Path $fixture 'templates/common'
        $null = New-Item -ItemType Directory -Path $common -Force
        $attributes = Join-Path $common '.gitattributes'
        [IO.File]::WriteAllText($attributes, "* text eol=lf`n")
        { Get-CommonTemplateVerification -RepositoryRoot $fixture -RelativePath 'templates/common/.gitattributes' -ScratchRoot $TestDrive } | Should -Throw '*checkout bytes differ*'
        $original = [IO.File]::ReadAllText((Join-Path $script:Repository 'templates/common/.gitattributes'))
        [IO.File]::WriteAllText($attributes, $original + "`n*.png -text !diff !merge`n")
        { Get-CommonTemplateVerification -RepositoryRoot $fixture -RelativePath 'templates/common/.gitattributes' -ScratchRoot $TestDrive } | Should -Throw '*binary attribute missing*'
    }

    It 'rejects a configuration without the expected sandbox negative control' {
        $fixture = Join-Path $TestDrive 'codex-fixture'
        $null = New-Item -ItemType Directory -Path $fixture
        $original = [IO.File]::ReadAllText((Join-Path $script:Repository 'config.toml'))
        [IO.File]::WriteAllText((Join-Path $fixture 'config.toml'), $original.Replace('"workspace-write"', '"read-only"'))
        InModuleScope CommonTemplateVerification -Parameters @{ root=$fixture; scratch=$TestDrive } {
            param($root,$scratch)
            $paths = @{ RepositoryRoot=$root; ScratchRoot=$scratch }
            Mock Invoke-CommonTemplateProcess {
                [pscustomobject]@{ ExitCode=0; Output='[{"name":"openaiDeveloperDocs","enabled":true,"transport":{"url":"https://developers.openai.com/mcp"}}]'; Error='' }
            }
            { Get-CommonTemplateVerification @paths -RelativePath 'config.toml' -Codex (Get-Process -Id $PID).Path } | Should -Throw '*negative control could not be constructed*'
        }
    }
}
