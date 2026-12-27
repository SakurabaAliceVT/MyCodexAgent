BeforeAll {
    $script:RepositoryRoot = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $script:RepositoryRoot 'scripts/TemplateConfigurationEvidence.psm1') -Force
}

Describe 'Template configuration consumer evidence' {
    It 'applies native formatting, naming and package manifest configurations' {
        foreach ($path in @('templates/languages/cpp/.clang-format','templates/languages/cpp/.clang-tidy','templates/languages/cpp/vcpkg.json')) {
            $result = Get-TemplateConfigurationEvidence -RepositoryRoot $script:RepositoryRoot -RelativePath $path -ScratchRoot $TestDrive
            $result.metrics.consumerAssertionsPassed | Should -Be 2
            $result.metrics.consumerAssertionsFailed | Should -Be 0
        }
    }

    It 'passes environment values to isolated consumer processes' {
        InModuleScope TemplateConfigurationEvidence -Parameters @{ scratch=$TestDrive } {
            param($scratch)
            $result = Invoke-ConfigurationConsumerProcess -Command (Get-Process -Id $PID).Path -Arguments @('-NoProfile','-Command','$env:MYCODEXAGENT_PROBE') -WorkingDirectory $scratch -Environment @{ MYCODEXAGENT_PROBE='fixture-value' }
            $result.ExitCode | Should -Be 0
            $result.Output.Trim() | Should -Be 'fixture-value'
        }
    }

    It 'rejects unavailable Node and npm consumers' {
        InModuleScope TemplateConfigurationEvidence -Parameters @{ root=$script:RepositoryRoot; scratch=$TestDrive } {
            param($root,$scratch)
            $paths = @{ RepositoryRoot=$root; ScratchRoot=$scratch }
            Mock Get-Command { $null } -ParameterFilter { $Name -eq 'node' }
            { Get-TemplateConfigurationEvidence @paths -RelativePath 'templates/languages/javaScript/package.json' } | Should -Throw '*Node.js*unavailable*'
            Mock Get-Command { [pscustomobject]@{ Source=(Join-Path $scratch 'missing/tool') } } -ParameterFilter { $Name -in @('node','npm') }
            { Get-TemplateConfigurationEvidence @paths -RelativePath 'templates/languages/javaScript/package.json' } | Should -Throw '*npm CLI*unavailable*'
        }
    }

    It 'rejects a variable catalog that cannot resolve the consumer fixture' {
        $fixture = Join-Path $TestDrive 'variable-consumer'
        $null = New-Item -ItemType Directory -Path (Join-Path $fixture 'templates/languages/javaScript') -Force
        [IO.File]::WriteAllText((Join-Path $fixture 'templates/variables.json'), '{"schemaVersion":1,"variables":[{"name":"known","purpose":"fixture"}]}')
        $manifest = Join-Path $fixture 'templates/languages/javaScript/package.json'
        [IO.File]::WriteAllText($manifest, '{"name":"fixture"}')
        { Get-TemplateConfigurationEvidence -RepositoryRoot $fixture -RelativePath 'templates/variables.json' -ScratchRoot $TestDrive } | Should -Throw '*no substitutions*'
        [IO.File]::WriteAllText($manifest, '{"name":"@unknown@"}')
        { Get-TemplateConfigurationEvidence -RepositoryRoot $fixture -RelativePath 'templates/variables.json' -ScratchRoot $TestDrive } | Should -Throw '*cannot resolve*'
    }
    It 'passes the selected Python executable to the common consumer' {
        InModuleScope TemplateConfigurationEvidence -Parameters @{ root=$script:RepositoryRoot; scratch=$TestDrive } {
            param($root,$scratch)
            $paths = @{ RepositoryRoot=$root; ScratchRoot=$scratch }
            $previous = $env:MYCODEXAGENT_PYTHON
            try {
                $env:MYCODEXAGENT_PYTHON = 'selected-python'
                Mock Get-CommonTemplateVerification { [pscustomobject]@{ tool='probe' } }
                (Get-TemplateConfigurationEvidence @paths -RelativePath 'templates/common/.editorconfig').tool | Should -Be 'probe'
                Should -Invoke Get-CommonTemplateVerification -Times 1 -ParameterFilter { $Python -eq 'selected-python' }
                $env:MYCODEXAGENT_PYTHON = $null
                $null = Get-TemplateConfigurationEvidence @paths -RelativePath 'templates/common/.editorconfig'
                Should -Invoke Get-CommonTemplateVerification -Times 1 -ParameterFilter { $Python -eq 'python' }
            }
            finally { $env:MYCODEXAGENT_PYTHON = $previous }
        }
    }

    It 'rejects npm failures and mismatched names and accepts scalar names' {
        InModuleScope TemplateConfigurationEvidence -Parameters @{ root=$script:RepositoryRoot; scratch=(Join-Path $TestDrive 'npm-errors') } {
            param($root,$scratch)
            $paths = @{ RepositoryRoot=$root; ScratchRoot=$scratch }
            Mock Invoke-ConfigurationConsumerProcess { [pscustomobject]@{ ExitCode=1; Output=''; Error='npm failed' } }
            { Get-TemplateConfigurationEvidence @paths -RelativePath 'templates/languages/javaScript/package.json' } | Should -Throw '*npm failed*'
            Mock Invoke-ConfigurationConsumerProcess { [pscustomobject]@{ ExitCode=0; Output='"wrong"'; Error='' } }
            { Get-TemplateConfigurationEvidence @paths -RelativePath 'templates/languages/javaScript/package.json' } | Should -Throw '*differs*'
            Mock Invoke-ConfigurationConsumerProcess { [pscustomobject]@{ ExitCode=0; Output='"mycodexagent-template-consumer"'; Error='' } }
            (Get-TemplateConfigurationEvidence @paths -RelativePath 'templates/languages/javaScript/package.json').metrics.consumerAssertionsPassed | Should -Be 1
        }
    }

    It 'accepts the object form of the npm package name response' {
        $npmRoot = Join-Path $TestDrive 'fake-npm'
        $cliDirectory = Join-Path $npmRoot 'node_modules/npm/bin'
        $null = New-Item -ItemType Directory -Path $cliDirectory -Force
        [IO.File]::WriteAllText((Join-Path $cliDirectory 'npm-cli.js'), '')
        InModuleScope TemplateConfigurationEvidence -Parameters @{ root=$script:RepositoryRoot; scratch=(Join-Path $TestDrive 'npm-object'); npmRoot=$npmRoot } {
            param($root,$scratch,$npmRoot)
            $npmSource = Join-Path $npmRoot 'npm.cmd'
            Mock Get-Command {
                [pscustomobject]@{ Source=$npmSource }
            } -ParameterFilter { $Name -in @('node','npm') }
            Mock Invoke-ConfigurationConsumerProcess {
                [pscustomobject]@{ ExitCode=0; Output='{"name":"mycodexagent-template-consumer"}'; Error='' }
            }
            $paths = @{ RepositoryRoot=$root; ScratchRoot=$scratch }
            (Get-TemplateConfigurationEvidence @paths -RelativePath 'templates/languages/javaScript/package.json').metrics.consumerAssertionsPassed | Should -Be 1
        }
    }

    It 'rejects an analyzer result that does not include the configured rule' {
        InModuleScope TemplateConfigurationEvidence -Parameters @{ root=$script:RepositoryRoot; scratch=$TestDrive } {
            param($root,$scratch)
            $paths = @{ RepositoryRoot=$root; ScratchRoot=$scratch }
            Mock Invoke-ScriptAnalyzer { @() }
            { Get-TemplateConfigurationEvidence @paths -RelativePath 'templates/languages/powerShell/PSScriptAnalyzerSettings.psd1' } | Should -Throw '*did not apply*'
        }
    }
    It 'requires a configure build and test artifact for CMake presets' {
        { Get-TemplateConfigurationEvidence -RepositoryRoot $script:RepositoryRoot -RelativePath 'docs/verification/samples/languages/c/CMakePresets.json' -ScratchRoot $TestDrive } | Should -Throw '*configure, build and test artifact*'
    }

    It 'uses Git check-attr to consume the common Git attribute template' {
        $relativePath = 'templates/common/.gitattributes'
        $result = Get-TemplateConfigurationEvidence -RepositoryRoot $script:RepositoryRoot -RelativePath $relativePath -ScratchRoot (Join-Path $TestDrive 'gitattributes-consumer')
        $result.tool | Should -Be 'Git attributes checkout'
        $result.metrics.syntaxParsePassed | Should -Be 1
        $result.metrics.consumerLoadPassed | Should -Be 1
        $result.metrics.consumerAssertionsPassed | Should -Be 8
        $result.metrics.consumerAssertionsFailed | Should -Be 0
    }

    It 'uses npm to consume the JavaScript package manifest' {
        $relativePath = 'templates/languages/javaScript/package.json'
        $result = Get-TemplateConfigurationEvidence -RepositoryRoot $script:RepositoryRoot -RelativePath $relativePath -ScratchRoot (Join-Path $TestDrive 'npm-package-consumer')
        $result.tool | Should -Be 'npm package manifest consumer'
        $result.metrics.syntaxParsePassed | Should -Be 1
        $result.metrics.consumerLoadPassed | Should -Be 1
        $result.metrics.consumerAssertionsPassed | Should -Be 1
        $result.metrics.consumerAssertionsFailed | Should -Be 0
    }

    It 'applies state and variable templates through the JSON consumer' {
        foreach ($path in @('templates/state/currentTask.json','templates/state/review.json','templates/state/validation.json','templates/variables.json')) {
            $result = Get-TemplateConfigurationEvidence -RepositoryRoot $script:RepositoryRoot -RelativePath $path -ScratchRoot (Join-Path $TestDrive 'state-consumer')
            $result.metrics.consumerAssertionsPassed | Should -BeGreaterThan 0
            $result.metrics.consumerAssertionsFailed | Should -Be 0
        }
    }

    It 'applies both PowerShell analyzer settings to an alias probe' {
        foreach ($path in @('templates/languages/powerShell/PSScriptAnalyzerSettings.psd1','docs/verification/samples/languages/powerShell/PSScriptAnalyzerSettings.psd1')) {
            $result = Get-TemplateConfigurationEvidence -RepositoryRoot $script:RepositoryRoot -RelativePath $path -ScratchRoot (Join-Path $TestDrive ([guid]::NewGuid().ToString('N')))
            $result.tool | Should -Be 'PSScriptAnalyzer settings consumer'
            $result.metrics.consumerAssertionsPassed | Should -Be 1
        }
    }

    It 'rejects state templates with missing fields or inferred review approval' {
        $fixture = Join-Path $TestDrive 'invalid-state'
        $directory = Join-Path $fixture 'templates/state'
        $null = New-Item -ItemType Directory -Path $directory -Force
        [IO.File]::WriteAllText((Join-Path $directory 'review.json'), '{"commit":null,"model":"gpt-6-luna","reasoningEffort":"high","status":"pass","findings":[]}')
        { Get-TemplateConfigurationEvidence -RepositoryRoot $fixture -RelativePath 'templates/state/review.json' -ScratchRoot $TestDrive } | Should -Throw '*notRun*'
        [IO.File]::WriteAllText((Join-Path $directory 'review.json'), '{}')
        { Get-TemplateConfigurationEvidence -RepositoryRoot $fixture -RelativePath 'templates/state/review.json' -ScratchRoot $TestDrive } | Should -Throw '*missing a required field*'
    }

    It 'fails closed when a configuration has no consumer implementation' {
        { Get-TemplateConfigurationEvidence -RepositoryRoot $script:RepositoryRoot -RelativePath 'templates/common/.gitignore' -ScratchRoot (Join-Path $TestDrive 'unsupported-consumer') } | Should -Throw '*No approved consumer test is implemented*'
    }

    It 'rejects a missing configuration file' {
        { Get-TemplateConfigurationEvidence -RepositoryRoot $script:RepositoryRoot -RelativePath 'templates/state/missing.json' -ScratchRoot (Join-Path $TestDrive 'missing-consumer') } | Should -Throw '*Configuration template is missing*'
    }

    It 'loads and executes both Pester configurations with the real consumer' {
        foreach ($path in @('templates/frameworks/pester/Pester.config.psd1','docs/verification/samples/frameworks/pester/Pester.config.psd1')) {
            $scratch = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
            $result = Get-TemplateConfigurationEvidence -RepositoryRoot $script:RepositoryRoot -RelativePath $path -ScratchRoot $scratch
            $result.tool | Should -Be 'Pester configuration consumer'
            $result.observations.testsPassed | Should -Be 2
            $result.observations.configuredResultWritten | Should -BeTrue
            $result.metrics.consumerAssertionsFailed | Should -Be 0
        }
    }

    It 'rejects a missing Pester consumer and missing configured reports' {
        InModuleScope TemplateConfigurationEvidence -Parameters @{ root=$script:RepositoryRoot; scratch=(Join-Path $TestDrive 'pester-failure') } {
            param($root,$scratch)
            $fixtureParameters = @{ RepositoryRoot=$root; ScratchRoot=$scratch }
            Mock Get-Module { @() } -ParameterFilter { $Name -eq 'Pester' }
            { Get-TemplateConfigurationEvidence @fixtureParameters -RelativePath 'templates/frameworks/pester/Pester.config.psd1' } | Should -Throw '*Pester 6.3.0*'
            Mock Get-Module { [pscustomobject]@{ Version=[version]'6.3.0' } } -ParameterFilter { $Name -eq 'Pester' }
            Mock Invoke-ConfigurationConsumerProcess { [pscustomobject]@{ ExitCode=1; Output=''; Error='failed' } }
            { Get-TemplateConfigurationEvidence @fixtureParameters -RelativePath 'templates/frameworks/pester/Pester.config.psd1' } | Should -Throw '*could not consume*'
            Mock Invoke-ConfigurationConsumerProcess { [pscustomobject]@{ ExitCode=0; Output=''; Error='' } }
            { Get-TemplateConfigurationEvidence @fixtureParameters -RelativePath 'templates/frameworks/pester/Pester.config.psd1' } | Should -Throw '*did not produce*'
        }
    }}

Describe 'C++ configuration consumer boundaries' {
    It 'checks effective clang options and rejects ineffective consumer results' {
        InModuleScope TemplateConfigurationEvidence -Parameters @{ root=(Split-Path -Parent $PSScriptRoot); scratch=$TestDrive; tool=(Get-Process -Id $PID).Path } {
            param($root,$scratch,$tool)
            $paths = @{ RepositoryRoot=$root; ScratchRoot=$scratch }
            $script:clangTool = $tool
            Mock Get-Command { [pscustomobject]@{ Source=$script:clangTool } } -ParameterFilter { $Name -in @('clang-format','clang-tidy') }
            Mock Invoke-ConfigurationConsumerProcess {
                $scenario = $script:clangScenario
                if ($Arguments -contains '--dump-config') {
                    $style = [IO.File]::ReadAllText((Join-Path $WorkingDirectory '.clang-format'))
                    if ($scenario -eq 'mapping') {
                        $style = $style.Replace('AllowShortFunctionsOnASingleLine: None', "AllowShortFunctionsOnASingleLine:`n  Empty: false`n  Inline: false`n  Other: false")
                    }
                    if ($scenario -eq 'style') { $style = $style.Replace('TabWidth: 4', 'TabWidth: 2') }
                    return [pscustomobject]@{ ExitCode=0; Output=$style; Error='' }
                }
                if ($Arguments -contains '--style=file') {
                    $output = switch ($scenario) {
                        'formatIf' { '    if (false) {' }
                        'formatIndent' { 'if (true) {' }
                        default { "if (true) {`n    if" }
                    }
                    return [pscustomobject]@{ ExitCode=0; Output=$output; Error='' }
                }
                if ($Arguments -contains '--list-checks') {
                    return [pscustomobject]@{ ExitCode=0; Output='    concurrency-mt-unsafe'; Error='' }
                }
                if ($Arguments -contains '--verify-config') {
                    return [pscustomobject]@{ ExitCode=($scenario -eq 'verify' ? 1 : 0); Output=''; Error='' }
                }
                if ($Arguments -contains 'probe.cpp') {
                    return [pscustomobject]@{
                        ExitCode=($scenario -eq 'tidyExit' ? 1 : 0)
                        Output=($scenario -eq 'tidyNaming' ? '' : 'readability-identifier-naming'); Error=''
                    }
                }
                [pscustomobject]@{ ExitCode=0; Output='fixture'; Error='' }
            }
            try {
                $script:clangScenario = 'mapping'
                (Get-TemplateConfigurationEvidence @paths -RelativePath 'templates/languages/cpp/.clang-format').metrics.consumerAssertionsPassed | Should -Be 2
                foreach ($scenario in @('style','formatIf','formatIndent')) {
                    $script:clangScenario = $scenario
                    { Get-TemplateConfigurationEvidence @paths -RelativePath 'templates/languages/cpp/.clang-format' } | Should -Throw
                }
                foreach ($scenario in @('verify','tidyExit','tidyNaming')) {
                    $script:clangScenario = $scenario
                    { Get-TemplateConfigurationEvidence @paths -RelativePath 'templates/languages/cpp/.clang-tidy' } | Should -Throw '*clang-tidy did not apply the naming rule*'
                }
            }
            finally { Remove-Variable -Name clangScenario -Scope Script -ErrorAction SilentlyContinue }
        }
    }

    It 'resolves vcpkg from PATH when the installation root is unset' {
        InModuleScope TemplateConfigurationEvidence -Parameters @{ root=(Split-Path -Parent $PSScriptRoot); scratch=$TestDrive } {
            param($root,$scratch)
            $paths = @{ RepositoryRoot=$root; ScratchRoot=$scratch }
            $script:vcpkgTool = (Get-Process -Id $PID).Path
            $previous = $env:VCPKG_INSTALLATION_ROOT
            try {
                $env:VCPKG_INSTALLATION_ROOT = $null
                Mock Get-Command { [pscustomobject]@{ Source=$script:vcpkgTool } } -ParameterFilter { $Name -eq 'vcpkg' }
                Mock Invoke-ConfigurationConsumerProcess {
                    if ($Arguments -contains 'version') { return [pscustomobject]@{ ExitCode=0; Output='fixture'; Error='' } }
                    $manifest = Get-Content (Join-Path $WorkingDirectory 'vcpkg.json') -Raw | ConvertFrom-Json
                    [pscustomobject]@{ ExitCode=($manifest.name -eq 'sample' ? 0 : 1); Output=''; Error='' }
                }
                (Get-TemplateConfigurationEvidence @paths -RelativePath 'templates/languages/cpp/vcpkg.json').metrics.consumerAssertionsPassed | Should -Be 2
                Should -Invoke Get-Command -Times 1 -Exactly -ParameterFilter { $Name -eq 'vcpkg' }
            }
            finally { $env:VCPKG_INSTALLATION_ROOT = $previous }
        }
    }
    It 'validates clang format and tidy output and rejects failed consumers' {
        InModuleScope TemplateConfigurationEvidence -Parameters @{ root=(Split-Path -Parent $PSScriptRoot); scratch=$TestDrive; tool=(Get-Process -Id $PID).Path } {
            param($root,$scratch,$tool)
            $paths = @{ RepositoryRoot=$root; ScratchRoot=$scratch }
            $script:clangTool = $tool
            Mock Get-Command { [pscustomobject]@{ Source=$script:clangTool } } -ParameterFilter { $Name -in @('clang-format','clang-tidy') }
            Mock Invoke-ConfigurationConsumerProcess {
                if ($Arguments -contains '--dump-config') {
                    return [pscustomobject]@{ ExitCode=0; Output=[IO.File]::ReadAllText((Join-Path $WorkingDirectory '.clang-format')); Error='' }
                }
                if ($Arguments -contains '--list-checks') {
                    return [pscustomobject]@{ ExitCode=0; Output='    concurrency-mt-unsafe'; Error='' }
                }
                if ($Arguments -contains '--style=file') { return [pscustomobject]@{ ExitCode=0; Output="if (true) {`n    if"; Error='' } }
                if ($Arguments -contains 'probe.cpp') { return [pscustomobject]@{ ExitCode=0; Output='readability-identifier-naming'; Error='' } }
                return [pscustomobject]@{ ExitCode=0; Output='clang version fixture'; Error='' }
            }
            (Get-TemplateConfigurationEvidence @paths -RelativePath 'templates/languages/cpp/.clang-format').metrics.consumerAssertionsPassed | Should -Be 2
            (Get-TemplateConfigurationEvidence @paths -RelativePath 'templates/languages/cpp/.clang-tidy').metrics.consumerAssertionsPassed | Should -Be 2
            Mock Invoke-ConfigurationConsumerProcess { [pscustomobject]@{ ExitCode=1; Output=''; Error='fixture failure' } }
            { Get-TemplateConfigurationEvidence @paths -RelativePath 'templates/languages/cpp/.clang-format' } | Should -Throw '*clang-format did not load*'
            { Get-TemplateConfigurationEvidence @paths -RelativePath 'templates/languages/cpp/.clang-tidy' } | Should -Throw '*clang-tidy did not apply the concurrency*'
            @(Get-ChildItem -LiteralPath $scratch -Directory -Filter 'clang-*').Count | Should -Be 0
        }
    }

    It 'finds clang through the Visual Studio locator when it is absent from PATH' {
        InModuleScope TemplateConfigurationEvidence -Parameters @{ root=(Split-Path -Parent $PSScriptRoot); scratch=$TestDrive } {
            param($root,$scratch)
            $paths = @{ RepositoryRoot=$root; ScratchRoot=$scratch }
            $installation = Join-Path $scratch 'visual-studio'
            $bin = Join-Path $installation 'VC/Tools/Llvm/x64/bin'
            $null = New-Item -ItemType Directory -Path $bin -Force
            [IO.File]::WriteAllText((Join-Path $bin 'clang-format.exe'), '')
            $locator = Join-Path $scratch 'vswhere.ps1'
            [IO.File]::WriteAllText($locator, ("Write-Output '" + $installation.Replace("'","''") + "'"))
            $script:clangLocator = $locator
            $previous = ${env:ProgramFiles(x86)}
            try {
                ${env:ProgramFiles(x86)} = $scratch
                Mock Get-Command { $null } -ParameterFilter { $Name -eq 'clang-format' }
                Mock Join-Path { Microsoft.PowerShell.Management\Join-Path -Path $Path -ChildPath $ChildPath }
                Mock Join-Path { $script:clangLocator } -ParameterFilter { $ChildPath -eq 'Microsoft Visual Studio/Installer/vswhere.exe' }
                Mock Invoke-ConfigurationConsumerProcess {
                    if ($Arguments -contains '--dump-config') {
                        return [pscustomobject]@{ ExitCode=0; Output=[IO.File]::ReadAllText((Join-Path $WorkingDirectory '.clang-format')); Error='' }
                    }
                    [pscustomobject]@{ ExitCode=0; Output="if (true) {`n    if"; Error='' }
                }
                $result = Get-TemplateConfigurationEvidence @paths -RelativePath 'templates/languages/cpp/.clang-format'
                $result.tool | Should -Be 'clang-format configuration consumer'
                Should -Invoke Invoke-ConfigurationConsumerProcess -Times 3 -Exactly -ParameterFilter { $Command -like '*clang-format.exe' }
            }
            finally { ${env:ProgramFiles(x86)} = $previous }
        }
    }

    It 'checks vcpkg dry-run and rejects failed or accepted invalid manifests' {
        InModuleScope TemplateConfigurationEvidence -Parameters @{ root=(Split-Path -Parent $PSScriptRoot); scratch=$TestDrive } {
            param($root,$scratch)
            $paths = @{ RepositoryRoot=$root; ScratchRoot=$scratch }
            $toolRoot = Join-Path $scratch 'vcpkg-tool'
            $null = New-Item -ItemType Directory -Path $toolRoot -Force
            [IO.File]::WriteAllText((Join-Path $toolRoot 'vcpkg.exe'), '')
            $previous = $env:VCPKG_INSTALLATION_ROOT
            try {
                $env:VCPKG_INSTALLATION_ROOT = $toolRoot
                Mock Invoke-ConfigurationConsumerProcess {
                    if ($Arguments -contains 'version') { return [pscustomobject]@{ ExitCode=0; Output='vcpkg fixture'; Error='' } }
                    $manifest = Get-Content (Join-Path $WorkingDirectory 'vcpkg.json') -Raw | ConvertFrom-Json
                    return [pscustomobject]@{ ExitCode=($manifest.name -eq 'sample' ? 0 : 1); Output=''; Error='' }
                }
                $result = Get-TemplateConfigurationEvidence @paths -RelativePath 'templates/languages/cpp/vcpkg.json'
                $result.metrics.consumerAssertionsPassed | Should -Be 2
                $result.observations.invalidManifestRejected | Should -BeTrue
                Mock Invoke-ConfigurationConsumerProcess { [pscustomobject]@{ ExitCode=1; Output=''; Error='failed' } }
                { Get-TemplateConfigurationEvidence @paths -RelativePath 'templates/languages/cpp/vcpkg.json' } | Should -Throw '*could not consume the manifest*'
                Mock Invoke-ConfigurationConsumerProcess { [pscustomobject]@{ ExitCode=0; Output=''; Error='' } }
                { Get-TemplateConfigurationEvidence @paths -RelativePath 'templates/languages/cpp/vcpkg.json' } | Should -Throw '*accepted an invalid manifest*'
                $env:VCPKG_INSTALLATION_ROOT = Join-Path $scratch 'missing-tool'
                { Get-TemplateConfigurationEvidence @paths -RelativePath 'templates/languages/cpp/vcpkg.json' } | Should -Throw '*vcpkg consumer is unavailable*'
                @(Get-ChildItem -LiteralPath $scratch -Directory -Filter 'vcpkg-*' | Where-Object Name -ne 'vcpkg-tool').Count | Should -Be 0
            }
            finally { $env:VCPKG_INSTALLATION_ROOT = $previous }
        }
    }
}

Describe 'Configuration failure boundaries' {
    It 'rejects a clang executable that cannot be found on disk' {
        InModuleScope TemplateConfigurationEvidence -Parameters @{ root=(Split-Path -Parent $PSScriptRoot); scratch=$TestDrive } {
            param($root,$scratch)
            $paths = @{ RepositoryRoot=$root; ScratchRoot=$scratch }
            $script:missingClang = Join-Path $scratch 'missing-clang.exe'
            Mock Get-Command { [pscustomobject]@{ Source=$script:missingClang } } -ParameterFilter { $Name -eq 'clang-format' }
            { Get-TemplateConfigurationEvidence @paths -RelativePath 'templates/languages/cpp/.clang-format' } | Should -Throw '*clang-format consumer is unavailable*'
        }
    }

    It 'rejects a resolved vcpkg manifest with an invalid name before running the consumer' {
        $root = Join-Path $TestDrive 'invalid-vcpkg'
        $dir = Join-Path $root 'templates/languages/cpp'
        $tool = Join-Path $root 'tool'
        $null = New-Item -ItemType Directory -Path $dir,$tool -Force
        [IO.File]::WriteAllText((Join-Path $tool 'vcpkg.exe'), '')
        [IO.File]::WriteAllText((Join-Path $dir 'vcpkg.json'), '{"name":"Bad Name","builtin-baseline":"@vcpkgBaseline@","dependencies":[]}')
        $previous = $env:VCPKG_INSTALLATION_ROOT
        try {
            $env:VCPKG_INSTALLATION_ROOT = $tool
            { Get-TemplateConfigurationEvidence -RepositoryRoot $root -RelativePath 'templates/languages/cpp/vcpkg.json' -ScratchRoot $root } | Should -Throw '*Invalid resolved vcpkg manifest*'
            @(Get-ChildItem -LiteralPath $root -Directory -Filter 'vcpkg-*').Count | Should -Be 0
        }
        finally { $env:VCPKG_INSTALLATION_ROOT = $previous }
    }

    It 'rejects invalid catalog schema and duplicate variable names' {
        $root = Join-Path $TestDrive 'invalid-catalog'
        $dir = Join-Path $root 'templates'
        $null = New-Item -ItemType Directory -Path $dir -Force
        $file = Join-Path $dir 'variables.json'
        foreach ($value in @('null','true','"1"','1.5')) {
            [IO.File]::WriteAllText($file, "{`"schemaVersion`":$value,`"variables`":[]}")
            { Get-TemplateConfigurationEvidence -RepositoryRoot $root -RelativePath 'templates/variables.json' -ScratchRoot $root } | Should -Throw
        }
        [IO.File]::WriteAllText($file, '{"variables":[]}')
        { Get-TemplateConfigurationEvidence -RepositoryRoot $root -RelativePath 'templates/variables.json' -ScratchRoot $root } | Should -Throw
        [IO.File]::WriteAllText($file, '{"schemaVersion":2,"variables":[]}')
        { Get-TemplateConfigurationEvidence -RepositoryRoot $root -RelativePath 'templates/variables.json' -ScratchRoot $root } | Should -Throw '*invalid schema*'
        [IO.File]::WriteAllText($file, '{"schemaVersion":1,"variables":[{"name":"same","purpose":"one"},{"name":"same","purpose":"two"}]}')
        { Get-TemplateConfigurationEvidence -RepositoryRoot $root -RelativePath 'templates/variables.json' -ScratchRoot $root } | Should -Throw '*invalid or duplicate entry*'
    }

    It 'delegates the Go lint configuration to its consumer' {
        InModuleScope TemplateConfigurationEvidence -Parameters @{ root=(Split-Path -Parent $PSScriptRoot); scratch=$TestDrive } {
            param($root,$scratch)
            $paths = @{ RepositoryRoot=$root; ScratchRoot=$scratch }
            Mock Get-GoLintTemplateVerification { [pscustomobject]@{ tool='golangci-lint fixture' } }
            $result = Get-TemplateConfigurationEvidence @paths -RelativePath 'templates/languages/go/.golangci.yml'
            $result.tool | Should -Be 'golangci-lint fixture'
            Should -Invoke Get-GoLintTemplateVerification -Times 1 -Exactly
        }
    }
}

Describe 'Additional configuration validation boundaries' {
    It 'rejects standalone .NET SDK configuration evidence' {
        { Get-TemplateConfigurationEvidence -RepositoryRoot $script:RepositoryRoot -RelativePath 'templates/languages/cSharp/global.json' -ScratchRoot $TestDrive } | Should -Throw '*.NET SDK configuration requires*'
    }

    It 'rejects state templates containing a real commit' {
        $root = Join-Path $TestDrive 'state-commit'
        $null = New-Item -ItemType Directory -Path (Join-Path $root 'templates/state') -Force
        [IO.File]::WriteAllText((Join-Path $root 'templates/state/review.json'), '{"commit":"abc","model":"fixture","reasoningEffort":"high","status":"notRun","findings":[]}')
        { Get-TemplateConfigurationEvidence -RepositoryRoot $root -RelativePath 'templates/state/review.json' -ScratchRoot $TestDrive } | Should -Throw '*must not contain a real commit*'
    }

    It 'rejects missing Pester fixtures and failed configured test reports' {
        $root = Join-Path $TestDrive 'pester-fixture-boundaries'
        $configDir = Join-Path $root 'templates/frameworks/pester'
        $sampleDir = Join-Path $root 'docs/verification/samples/frameworks/pester'
        $null = New-Item -ItemType Directory -Path $configDir,$sampleDir -Force
        Copy-Item (Join-Path $script:RepositoryRoot 'templates/frameworks/pester/Pester.config.psd1') $configDir
        InModuleScope TemplateConfigurationEvidence -Parameters @{ root=$root } {
            param($root)
            $paths = @{ RepositoryRoot=$root; ScratchRoot=$root }
            Mock Get-Module { [pscustomobject]@{ Version=[version]'6.3.0' } } -ParameterFilter { $Name -eq 'Pester' }
            { Get-TemplateConfigurationEvidence @paths -RelativePath 'templates/frameworks/pester/Pester.config.psd1' } | Should -Throw '*Pester fixture is missing*'
            $sample = Join-Path $root 'docs/verification/samples/frameworks/pester'
            $null = New-Item -ItemType Directory -Path (Join-Path $sample 'src'),(Join-Path $sample 'tests') -Force
            Mock Invoke-ConfigurationConsumerProcess {
                $null = New-Item -ItemType Directory -Path (Join-Path $WorkingDirectory 'TestResults') -Force
                [IO.File]::WriteAllText((Join-Path $WorkingDirectory 'TestResults/pester.xml'), '<test-results failures="1" errors="0"><test-case success="False" executed="True"/></test-results>')
                [pscustomobject]@{ ExitCode=0; Output=''; Error='' }
            }
            { Get-TemplateConfigurationEvidence @paths -RelativePath 'templates/frameworks/pester/Pester.config.psd1' } | Should -Throw '*incomplete or failed tests*'
            @(Get-ChildItem -LiteralPath $root -Directory -Filter 'pester-config-*').Count | Should -Be 0
        }
    }
}
