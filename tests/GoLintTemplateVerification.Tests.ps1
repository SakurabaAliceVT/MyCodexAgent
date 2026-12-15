BeforeAll {
    $root = Split-Path -Parent $PSScriptRoot
    Import-Module (Join-Path $root 'scripts/GoLintTemplateVerification.psm1') -Force
}

Describe 'golangci-lint template verification' {
    It 'rejects an unsupported or missing template' {
        { Get-GoLintTemplateVerification -RepositoryRoot $root -RelativePath 'other.yml' -ScratchRoot $TestDrive } | Should -Throw '*Unsupported*'
        { Get-GoLintTemplateVerification -RepositoryRoot $TestDrive -RelativePath 'templates/languages/go/.golangci.yml' -ScratchRoot $TestDrive } | Should -Throw '*missing*'
    }

    It 'requires Windows x64 for the pinned release' {
        InModuleScope GoLintTemplateVerification {
            Assert-GoLintPlatform -Windows $true -Architecture X64
            { Assert-GoLintPlatform -Windows $false -Architecture X64 } | Should -Throw '*Windows x64*'
            { Assert-GoLintPlatform -Windows $true -Architecture X86 } | Should -Throw '*Windows x64*'
        }
    }

    It 'rejects an archive that differs from the pinned official release' {
        $archive = Join-Path $TestDrive 'invalid-archive'
        [IO.File]::WriteAllText($archive, 'invalid')
        $previous = $env:MYCODEXAGENT_GOLANGCI_ARCHIVE
        try {
            $env:MYCODEXAGENT_GOLANGCI_ARCHIVE = $archive
            InModuleScope GoLintTemplateVerification -Parameters @{ scratch=(Join-Path $TestDrive 'archive-check') } {
                param($scratch)
                $null = New-Item -ItemType Directory -Path $scratch
                { Get-GoLintArchive -Directory $scratch } | Should -Throw '*checksum mismatch*'
            }
        }
        finally { $env:MYCODEXAGENT_GOLANGCI_ARCHIVE = $previous }
    }

    It 'captures process output and exit codes' {
        InModuleScope GoLintTemplateVerification -Parameters @{ scratch=$TestDrive } {
            param($scratch)
            $result = Invoke-GoLintProcess -Command (Get-Process -Id $PID).Path -Arguments @('-NoProfile','-Command','[Console]::Write($env:GO_LINT_PROBE); [Console]::Error.Write("error"); exit 3') -Directory $scratch -Environment @{ GO_LINT_PROBE='output' }
            $result.ExitCode | Should -Be 3
            $result.Output | Should -Be 'output'
            $result.Error | Should -Be 'error'
        }
    }

    It 'checks a clean fixture and a staticcheck violation' {
        InModuleScope GoLintTemplateVerification -Parameters @{ root=$root; scratch=$TestDrive } {
            param($root,$scratch)
            $repoRoot = $root
            Mock Get-GoLintArchive { 'fake-lint' }
            Mock Get-Command { [pscustomobject]@{ Source=(Join-Path $scratch 'go') } } -ParameterFilter { $Name -eq 'go' }
            Mock Invoke-GoLintProcess {
                if ($Arguments[0] -eq 'version') { return [pscustomobject]@{ ExitCode=0; Output='golangci-lint has version 2.16.0'; Error='' } }
                if ($Arguments[0] -eq 'fmt') { return [pscustomobject]@{ ExitCode=0; Output=''; Error='' } }
                $source = Get-Content (Join-Path $Directory 'sample.go') -Raw
                if ($source -match 'Same') { return [pscustomobject]@{ ExitCode=1; Output='{"Issues":[{"FromLinter":"staticcheck"}]}'; Error='' } }
                return [pscustomobject]@{ ExitCode=0; Output='{"Issues":[]}'; Error='' }
            }
            $arguments = @{ RepositoryRoot=$repoRoot; RelativePath='templates/languages/go/.golangci.yml'; ScratchRoot=$scratch }
            $result = Get-GoLintTemplateVerification @arguments
            $result.metrics.consumerAssertionsPassed | Should -Be 3
            $result.observations.staticcheckNegativeDetected | Should -BeTrue
        }
    }

    It 'rejects <stage> failures and cleans the isolated directory' -ForEach @(
        @{ stage='go'; error='*Go is unavailable*' }
        @{ stage='format'; error='*formatter rejected*' }
        @{ stage='lint'; error='*rejected the clean fixture*' }
        @{ stage='negative'; error='*expected staticcheck issue*' }
    ) {
        InModuleScope GoLintTemplateVerification -Parameters @{ root=$root; scratch=(Join-Path $TestDrive $stage); stage=$stage; expected=$error } {
            param($root,$scratch,$stage,$expected)
            $scratch = Join-Path $scratch $stage
            $arguments = @{ RepositoryRoot=$root; RelativePath='templates/languages/go/.golangci.yml'; ScratchRoot=$scratch }
            Mock Get-GoLintArchive { 'fake-lint' }
            Mock Get-Command {
                if ($stage -eq 'go') { return $null }
                [pscustomobject]@{ Source=(Join-Path $scratch 'go') }
            } -ParameterFilter { $Name -eq 'go' }
            Mock Invoke-GoLintProcess {
                if ($Arguments[0] -eq 'version') { return [pscustomobject]@{ ExitCode=0; Output='version 2.16.0'; Error='' } }
                if ($Arguments[0] -eq 'fmt') {
                    return [pscustomobject]@{ ExitCode=0; Output=$(if ($stage -eq 'format') { 'diff' } else { '' }); Error='' }
                }
                if ($stage -eq 'lint') { return [pscustomobject]@{ ExitCode=1; Output=''; Error='lint failed' } }
                [pscustomobject]@{ ExitCode=0; Output='{"Issues":[]}'; Error='' }
            }
            { Get-GoLintTemplateVerification @arguments } | Should -Throw $expected
            @(Get-ChildItem -LiteralPath $scratch).Count | Should -Be 0
        }
    }

    It 'verifies downloaded archive and rejects a missing extracted executable' {
        InModuleScope GoLintTemplateVerification -Parameters @{ scratch=(Join-Path $TestDrive 'download-check') } {
            param($scratch)
            $null = New-Item -ItemType Directory -Path $scratch
            $previous = $env:MYCODEXAGENT_GOLANGCI_ARCHIVE
            try {
                $env:MYCODEXAGENT_GOLANGCI_ARCHIVE = $null
                Mock Invoke-WebRequest { [IO.File]::WriteAllText($OutFile, 'fixture') }
                Mock Get-FileHash { [pscustomobject]@{ Hash='56481aba18cd0c47d93598c85e369090375e83c0ee1da0b4e08f381d6cec8219' } }
                Mock Expand-Archive {}
                { Get-GoLintArchive -Directory $scratch } | Should -Throw '*executable is missing*'
                Mock Expand-Archive {
                    $bin = Join-Path $DestinationPath 'golangci-lint-2.16.0-windows-amd64'
                    $null = New-Item -ItemType Directory -Path $bin
                    [IO.File]::WriteAllText((Join-Path $bin 'golangci-lint.exe'), 'fixture')
                }
                Get-GoLintArchive -Directory $scratch | Should -Exist
                Should -Invoke Invoke-WebRequest -Times 2 -Exactly -ParameterFilter { $Uri -like 'https://github.com/golangci/golangci-lint/releases/download/v2.16.0/*' }
            }
            finally { $env:MYCODEXAGENT_GOLANGCI_ARCHIVE = $previous }
        }
    }

    It 'rejects an unexpected tool version and cleans its working directory' {
        InModuleScope GoLintTemplateVerification -Parameters @{ root=$root; scratch=(Join-Path $TestDrive 'version-check') } {
            param($root,$scratch)
            $repoRoot = $root
            Mock Get-GoLintArchive { 'fake-lint' }
            Mock Get-Command { [pscustomobject]@{ Source=(Join-Path $scratch 'go') } } -ParameterFilter { $Name -eq 'go' }
            Mock Invoke-GoLintProcess { [pscustomobject]@{ ExitCode=0; Output='unexpected version'; Error='' } }
            { Get-GoLintTemplateVerification -RepositoryRoot $repoRoot -RelativePath 'templates/languages/go/.golangci.yml' -ScratchRoot $scratch } | Should -Throw '*Unexpected golangci-lint version*'
            @(Get-ChildItem -LiteralPath $scratch).Count | Should -Be 0
        }
    }
}
