BeforeAll {
    $script:target = Join-Path (Get-Location).Path 'coverage.ps1'
    function global:go {
        if ($args[0] -eq 'test') {
            $file = $coverageFile
            [IO.File]::WriteAllText($file, 'test coverage')
            Set-Variable -Name LASTEXITCODE -Scope Global -Value ([int]$env:interpretedTestExit)
        } else {
            Set-Variable -Name LASTEXITCODE -Scope Global -Value ([int]$env:interpretedCoverExit)
            "total: (statements) $env:interpretedPercent%"
        }
    }
    function global:cargo {
        Set-Variable -Name LASTEXITCODE -Scope Global -Value ([int]$env:interpretedCode)
    }
}
AfterAll {
    Remove-Item -Path Function:go,Function:cargo -ErrorAction SilentlyContinue
    Remove-Item -Path Env:interpretedTestExit,Env:interpretedCoverExit,Env:interpretedPercent,Env:interpretedCode -ErrorAction SilentlyContinue
}
Describe 'Applied coverage script' {
    BeforeEach {
        $env:interpretedTestExit = 0
        $env:interpretedCoverExit = 0
        $env:interpretedPercent = '100.0'
        $env:interpretedCode = 0
    }
    if ($env:INTERPRETED_COVERAGE_LANGUAGE -eq 'go') {
        It 'accepts complete Go coverage' -Tag 'go' {
            & $script:target
            (Get-Variable -Name LASTEXITCODE -Scope Global -ValueOnly) | Should -Be 0
        }
        It 'propagates Go test failure' -Tag 'go' {
            $env:interpretedTestExit = 2
            & $script:target
            (Get-Variable -Name LASTEXITCODE -Scope Global -ValueOnly) | Should -Be 2
        }
        It 'propagates Go cover failure' -Tag 'go' {
            $env:interpretedCoverExit = 3
            & $script:target
            (Get-Variable -Name LASTEXITCODE -Scope Global -ValueOnly) | Should -Be 3
        }
        It 'rejects incomplete Go coverage' -Tag 'go' {
            $env:interpretedPercent = '99.0'
            & $script:target
            (Get-Variable -Name LASTEXITCODE -Scope Global -ValueOnly) | Should -Be 1
        }
    }
    if ($env:INTERPRETED_COVERAGE_LANGUAGE -eq 'rust') {
        It 'accepts successful Rust coverage' -Tag 'rust' {
            & $script:target
            (Get-Variable -Name LASTEXITCODE -Scope Global -ValueOnly) | Should -Be 0
        }
        It 'rejects failed Rust coverage' -Tag 'rust' {
            $env:interpretedCode = 4
            { & $script:target } | Should -Throw '*exit code 4*'
        }
    }
}
