BeforeAll {
    $script:RepositoryRoot = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $script:RepositoryRoot 'scripts/TemplateConfigurationEvidence.psm1') -Force
}

Describe 'Template configuration consumer evidence' {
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
