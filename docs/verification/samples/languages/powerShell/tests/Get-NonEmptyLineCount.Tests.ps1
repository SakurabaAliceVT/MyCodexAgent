BeforeAll {
    . (Join-Path $PSScriptRoot '../src/Get-NonEmptyLineCount.ps1')
}

Describe 'Get-NonEmptyLineCount verification sample' {
    It 'returns zero for an empty collection' {
        Get-NonEmptyLineCount -Lines @() | Should -Be 0
    }

    It 'ignores empty, whitespace-only, and null entries' {
        Get-NonEmptyLineCount -Lines @('', '  ', $null) | Should -Be 0
    }

    It 'counts lines that contain non-whitespace text' {
        Get-NonEmptyLineCount -Lines @('alpha', ' ', 'beta') | Should -Be 2
    }
}
