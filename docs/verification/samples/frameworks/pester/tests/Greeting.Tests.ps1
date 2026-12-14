BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '..\src\Greeting.psm1') -Force
}

Describe 'Framework Pester template checks' {
    It 'returns a greeting for valid input' {
        Get-Greeting -Name 'Codex' | Should -Be 'Hello, Codex'
    }

    It 'rejects a blank name' {
        { Get-Greeting -Name '   ' } | Should -Throw
    }
}
