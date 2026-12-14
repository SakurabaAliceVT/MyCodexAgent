BeforeAll {
    $script:RepositoryRoot = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $script:RepositoryRoot 'scripts/TemplateConfigurationEvidence.psm1') -Force
}

Describe 'Template configuration consumer evidence' {
    It 'uses CMake to consume the checked-in C configure presets' {
        $relativePath = 'docs/verification/samples/languages/c/CMakePresets.json'
        $result = Get-TemplateConfigurationEvidence -RepositoryRoot $script:RepositoryRoot -RelativePath $relativePath -ScratchRoot (Join-Path $TestDrive 'cmake-preset-consumer')
        $result.tool | Should -Be 'CMake preset consumer'
        $result.metrics.syntaxParsePassed | Should -Be 1
        $result.metrics.consumerLoadPassed | Should -Be 1
        $result.metrics.consumerAssertionsPassed | Should -BeGreaterThan 0
        $result.metrics.consumerAssertionsFailed | Should -Be 0
    }

    It 'uses Git check-attr to consume the common Git attribute template' {
        $relativePath = 'templates/common/.gitattributes'
        $result = Get-TemplateConfigurationEvidence -RepositoryRoot $script:RepositoryRoot -RelativePath $relativePath -ScratchRoot (Join-Path $TestDrive 'gitattributes-consumer')
        $result.tool | Should -Be 'Git attributes consumer'
        $result.metrics.syntaxParsePassed | Should -Be 1
        $result.metrics.consumerLoadPassed | Should -Be 1
        $result.metrics.consumerAssertionsPassed | Should -Be 1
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

    It 'fails closed when a configuration has no consumer implementation' {
        { Get-TemplateConfigurationEvidence -RepositoryRoot $script:RepositoryRoot -RelativePath 'templates/state/currentTask.json' -ScratchRoot (Join-Path $TestDrive 'unsupported-consumer') } | Should -Throw '*No approved consumer test is implemented*'
    }

    It 'rejects a missing configuration file' {
        { Get-TemplateConfigurationEvidence -RepositoryRoot $script:RepositoryRoot -RelativePath 'templates/state/missing.json' -ScratchRoot (Join-Path $TestDrive 'missing-consumer') } | Should -Throw '*Configuration template is missing*'
    }
}
