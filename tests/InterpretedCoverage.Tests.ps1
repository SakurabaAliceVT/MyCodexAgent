BeforeAll {
    $script:target = Join-Path (Get-Location).Path 'coverage.ps1'
    function global:go {
        if ($args[0] -eq 'test') {
            if ($args[1] -cne "-coverprofile=$coverageFile") {
                Set-Variable -Name LASTEXITCODE -Scope Global -Value 99
                return
            }
            $file = $coverageFile
            if ($env:interpretedMissing -ne 'yes') {
                [IO.File]::WriteAllText($file, $env:interpretedProfile)
            }
            Set-Variable -Name LASTEXITCODE -Scope Global -Value ([int]$env:interpretedTestExit)
        } else {
            if ($args[2] -cne "-func=$coverageFile") {
                Set-Variable -Name LASTEXITCODE -Scope Global -Value 99
                return
            }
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
    Remove-Item -Path Env:interpretedTestExit,Env:interpretedCoverExit,Env:interpretedPercent,Env:interpretedCode,Env:interpretedProfile,Env:interpretedMissing -ErrorAction SilentlyContinue
}
Describe 'Applied coverage script' {
    BeforeEach {
        $env:interpretedTestExit = 0
        $env:interpretedCoverExit = 0
        $env:interpretedPercent = '100.0'
        $env:interpretedCode = 0
        $env:interpretedMissing = 'no'
        $env:interpretedProfile = @('mode: set', 'example.com/sample.go:1.1,2.1 2 1') -join [Environment]::NewLine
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
            $env:interpretedProfile = @('mode: set', 'example.com/sample.go:1.1,2.1 1 0') -join [Environment]::NewLine
            & $script:target
            (Get-Variable -Name LASTEXITCODE -Scope Global -ValueOnly) | Should -Be 1
        }
        It 'rejects uncovered statements even when the displayed percentage rounds to 100.0' -Tag 'go' {
            $env:interpretedProfile = @(
                'mode: set', 'example.com/sample.go:1.1,2.1 9999 1', 'example.com/sample.go:3.1,4.1 1 0'
            ) -join [Environment]::NewLine
            & $script:target
            (Get-Variable -Name LASTEXITCODE -Scope Global -ValueOnly) | Should -Be 1
        }
        It 'accepts covered statements and zero-statement blocks in supported modes' -Tag 'go' {
            foreach ($mode in @('set', 'count', 'atomic')) {
                $env:interpretedProfile = @(
                    "mode: $mode", 'C:\source\sample.go:1.1,1.9 0 0', 'C:\source\sample.go:2.1,3.1 2 12'
                ) -join [Environment]::NewLine
                & $script:target
                (Get-Variable -Name LASTEXITCODE -Scope Global -ValueOnly) | Should -Be 0
            }
        }
        It 'rejects missing, malformed and empty Go profiles' -Tag 'go' {
            $env:interpretedMissing = 'yes'
            & $script:target
            (Get-Variable -Name LASTEXITCODE -Scope Global -ValueOnly) | Should -Be 1
            $env:interpretedMissing = 'no'
            foreach ($profileText in @(
                '', 'mode: set', "mode: invalid$([Environment]::NewLine)file.go:1.1,2.1 1 1",
                "mode: set$([Environment]::NewLine)invalid",
                "mode: set$([Environment]::NewLine)file.go:2.1,1.1 1 1",
                "mode: set$([Environment]::NewLine)file.go:1.2,1.1 1 1",
                "mode: set$([Environment]::NewLine)file.go:1.1,2.1 0 0",
                (@('mode: set', 'file.go:1.1,2.1 1 1', 'file.go:1.1,2.1 1 1') -join [Environment]::NewLine)
            )) {
                $env:interpretedProfile = $profileText
                & $script:target
                (Get-Variable -Name LASTEXITCODE -Scope Global -ValueOnly) | Should -Be 1
            }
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
