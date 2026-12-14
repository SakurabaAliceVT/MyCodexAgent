BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '../scripts/QualityGate.psm1') -Force
}

Describe 'Cross-language product code inventory detection' {
    BeforeEach {
        $Repository = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $Repository -Force
        $null = New-Item -ItemType Directory -Path (Join-Path $Repository 'docs/verification') -Force
        & git -C $Repository init --quiet
        if ($LASTEXITCODE -ne 0) {
            throw 'Could not initialize isolated product inventory repository.'
        }
    }

    It 'detects unregistered JavaScript module and CommonJS product files outside scripts' {
        $null = New-Item -ItemType Directory -Path (Join-Path $Repository 'src') -Force
        [IO.File]::WriteAllText((Join-Path $Repository 'src/main.mjs'), "export const ready = true;`r`n")
        [IO.File]::WriteAllText((Join-Path $Repository 'src/worker.cjs'), "module.exports = true;`r`n")
        [IO.File]::WriteAllText((Join-Path $Repository 'docs/verification/codeInventory.csv'), "path,kind,coverage_status,language,exclusion_reason,verification_system`r`n")
        & git -C $Repository add --all -- .

        $Result = Get-CodeInventoryValidation -RepositoryRoot $Repository

        $Result.IsValid | Should -BeFalse
        ($Result.Errors -join ' ') | Should -Match 'src/main\.mjs'
        ($Result.Errors -join ' ') | Should -Match 'src/worker\.cjs'
    }

    It 'detects an extensionless shebang executable outside the scripts directory' {
        $null = New-Item -ItemType Directory -Path (Join-Path $Repository 'bin') -Force
        [IO.File]::WriteAllText((Join-Path $Repository 'bin/check'), "#!/usr/bin/env bash`r`nexit 0`r`n")
        [IO.File]::WriteAllText((Join-Path $Repository 'docs/verification/codeInventory.csv'), "path,kind,coverage_status,language,exclusion_reason,verification_system`r`n")
        & git -C $Repository add --all -- .

        $Result = Get-CodeInventoryValidation -RepositoryRoot $Repository

        $Result.IsValid | Should -BeFalse
        ($Result.Errors -join ' ') | Should -Match 'bin/check'
    }

    It 'rejects a PowerShell-only verification route for JavaScript product code' {
        $null = New-Item -ItemType Directory -Path (Join-Path $Repository 'src') -Force
        [IO.File]::WriteAllText((Join-Path $Repository 'src/main.mjs'), "export const ready = true;`r`n")
        $Inventory = @'
path,kind,coverage_status,language,exclusion_reason,verification_system
src/main.mjs,product-code,pending,JavaScript/TypeScript,,Pester only
'@
        [IO.File]::WriteAllText((Join-Path $Repository 'docs/verification/codeInventory.csv'), $Inventory)
        & git -C $Repository add --all -- .

        $Result = Get-CodeInventoryValidation -RepositoryRoot $Repository

        $Result.IsValid | Should -BeFalse
        ($Result.Errors -join ' ') | Should -Match 'verification route|verification system|coverage system'
    }

    It 'accepts a registered JavaScript source with a language-matched test and coverage route' {
        $null = New-Item -ItemType Directory -Path (Join-Path $Repository 'src') -Force
        [IO.File]::WriteAllText((Join-Path $Repository 'src/main.mjs'), "export const ready = true;`r`n")
        $Inventory = @'
path,kind,coverage_status,language,exclusion_reason,verification_system
src/main.mjs,product-code,pending,JavaScript/TypeScript,,Jest and Istanbul statement/branch/function coverage
'@
        [IO.File]::WriteAllText((Join-Path $Repository 'docs/verification/codeInventory.csv'), $Inventory)
        & git -C $Repository add --all -- .

        $Result = Get-CodeInventoryValidation -RepositoryRoot $Repository

        $Result.IsValid | Should -BeTrue
        $Result.ProductCodeCount | Should -Be 1
        $Result.CoverageStatusIsDeclarationOnly | Should -BeTrue
        $Result.Pending | Should -Contain 'src/main.mjs'
    }
}
