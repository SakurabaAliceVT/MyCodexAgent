BeforeAll {
    $script:QualityGatePath = Join-Path $PSScriptRoot '..\scripts\QualityGate.psm1'
    Import-Module $script:QualityGatePath -Force
}

Describe 'Quality report validation' {
    It 'accepts only the exact registered set of executed passing tests' {
        $Manifest = Join-Path $TestDrive 'required-tests.txt'
        $ReportPath = Join-Path $TestDrive 'results.xml'
        [IO.File]::WriteAllText($Manifest, "suite.alpha`r`nsuite.beta`r`n")
        [IO.File]::WriteAllText($ReportPath, '<test-results total="2" errors="0" failures="0" not-run="0" inconclusive="0" ignored="0" skipped="0" invalid="0"><test-suite><results><test-case name="suite.alpha" executed="True" success="True" result="Success"/><test-case name="suite.beta" executed="True" success="True" result="Success"/></results></test-suite></test-results>')

        $Result = Get-PesterReportValidation -ReportPath $ReportPath -RequiredTestsPath $Manifest

        $Result.IsValid | Should -BeTrue
        $Result.Total | Should -Be 2
        $Result.Executed | Should -Be 2
    }

    It 'rejects missing required tests, skipped tests, and declared failures' {
        $Manifest = Join-Path $TestDrive 'required-tests.txt'
        $ReportPath = Join-Path $TestDrive 'skipped-results.xml'
        [IO.File]::WriteAllText($Manifest, "suite.alpha`r`nsuite.beta`r`n")
        [IO.File]::WriteAllText($ReportPath, '<test-results total="1" errors="0" failures="0" not-run="0" inconclusive="0" ignored="0" skipped="1" invalid="0"><results><test-case name="suite.alpha" executed="False" success="False" result="Ignored"/></results></test-results>')

        $Result = Get-PesterReportValidation -ReportPath $ReportPath -RequiredTestsPath $Manifest

        $Result.IsValid | Should -BeFalse
        $Result.Errors -join ' ' | Should -Match 'missing|skipped|successfully'
    }

    It 'rejects unknown and duplicate tests and malformed or missing NUnit reports' {
        $Manifest = Join-Path $TestDrive 'required-tests.txt'
        $ReportPath = Join-Path $TestDrive 'unexpected-results.xml'
        [IO.File]::WriteAllText($Manifest, "suite.alpha`r`n")
        [IO.File]::WriteAllText($ReportPath, '<test-results total="2" errors="0" failures="0" not-run="0" inconclusive="0" ignored="0" skipped="0" invalid="0"><results><test-case name="suite.other" executed="True" success="True" result="Success"/><test-case name="suite.other" executed="True" success="True" result="Success"/></results></test-results>')

        $Result = Get-PesterReportValidation -ReportPath $ReportPath -RequiredTestsPath $Manifest
        $Result.Errors -join ' ' | Should -Match 'duplicate|missing|Unregistered'
        [IO.File]::WriteAllText($ReportPath, 'not XML')
        (Get-PesterReportValidation -ReportPath $ReportPath -RequiredTestsPath $Manifest).IsValid | Should -BeFalse
        (Get-PesterReportValidation -ReportPath (Join-Path $TestDrive 'absent.xml') -RequiredTestsPath $Manifest).IsValid | Should -BeFalse
        (Get-PesterReportValidation -ReportPath $ReportPath -RequiredTestsPath (Join-Path $TestDrive 'absent.txt')).IsValid | Should -BeFalse
        [IO.File]::WriteAllText($ReportPath, '<not-results/>')
        (Get-PesterReportValidation -ReportPath $ReportPath -RequiredTestsPath $Manifest).Errors -join ' ' | Should -Match 'root element'
        [IO.File]::WriteAllText($ReportPath, '<test-results total="3" errors="0" failures="0" not-run="0" inconclusive="0" ignored="0" skipped="0" invalid="0"><results><test-case name="suite.alpha" executed="True" success="True" result="Success"/><test-case name="suite.beta" executed="True" success="True" result="Success"/></results></test-results>')
        (Get-PesterReportValidation -ReportPath $ReportPath -RequiredTestsPath $Manifest).Errors -join ' ' | Should -Match 'does not match'
    }

    It 'requires nonempty instruction, line, and method metrics for every expected source' {
        $CoveragePath = Join-Path $TestDrive 'coverage.xml'
        $Xml = '<report><package><class sourcefilename="StateStore.psm1"><method><counter type="INSTRUCTION" missed="0" covered="5"/><counter type="LINE" missed="0" covered="3"/><counter type="METHOD" missed="0" covered="2"/></method></class></package></report>'
        [IO.File]::WriteAllText($CoveragePath, $Xml)

        $Result = Get-CoverageReportValidation -ReportPath $CoveragePath -ExpectedFiles @('scripts/StateStore.psm1')

        $Result.IsValid | Should -BeTrue
        $Result.Metrics.Count | Should -Be 3
        ($Result.Metrics | Where-Object Metric -eq 'LINE').Percent | Should -Be 100
    }

    It 'rejects omitted targets, missed metrics, empty metrics, and duplicate report sources' {
        $CoveragePath = Join-Path $TestDrive 'coverage.xml'
        $Xml = '<report><package><class sourcefilename="StateStore.psm1"><method><counter type="INSTRUCTION" missed="1" covered="4"/><counter type="LINE" missed="0" covered="0"/><counter type="METHOD" missed="0" covered="2"/></method></class></package></report>'
        [IO.File]::WriteAllText($CoveragePath, $Xml)

        $Result = Get-CoverageReportValidation -ReportPath $CoveragePath -ExpectedFiles @('scripts/StateStore.psm1', 'scripts/ParserRuntime.psm1')

        $Result.IsValid | Should -BeFalse
        $Result.Errors -join ' ' | Should -Match 'absent|missed|no measurable'
        $DuplicateXml = '<report><package><class sourcefilename="StateStore.psm1"/><class sourcefilename="StateStore.psm1"/></package></report>'
        [IO.File]::WriteAllText($CoveragePath, $DuplicateXml)
        (Get-CoverageReportValidation -ReportPath $CoveragePath -ExpectedFiles @('StateStore.psm1')).Errors -join ' ' | Should -Match 'duplicate|missing'
        [IO.File]::WriteAllText($CoveragePath, '<report><package><class sourcefilename="Unknown.psm1"/></package></report>')
        (Get-CoverageReportValidation -ReportPath $CoveragePath -ExpectedFiles @('StateStore.psm1')).Errors -join ' ' | Should -Match 'absent|unregistered|missing'
        [IO.File]::WriteAllText($CoveragePath, '<report/>')
        (Get-CoverageReportValidation -ReportPath $CoveragePath -ExpectedFiles @('StateStore.psm1')).Errors -join ' ' | Should -Match 'no source files|absent'
    }

    It 'rejects malformed reports, absent files, and an empty target list' {
        $CoveragePath = Join-Path $TestDrive 'coverage.xml'
        [IO.File]::WriteAllText($CoveragePath, 'not XML')

        (Get-CoverageReportValidation -ReportPath $CoveragePath -ExpectedFiles @('StateStore.psm1')).IsValid | Should -BeFalse
        (Get-CoverageReportValidation -ReportPath (Join-Path $TestDrive 'absent.xml') -ExpectedFiles @('StateStore.psm1')).IsValid | Should -BeFalse
        (Get-CoverageReportValidation -ReportPath $CoveragePath -ExpectedFiles @()).IsValid | Should -BeFalse
    }

    It 'matches tracked product code and executable templates to the code inventory' {
        $FixtureRoot = Join-Path $TestDrive 'code-inventory-fixture'
        $null = New-Item -ItemType Directory -Path (Join-Path $FixtureRoot 'scripts') -Force
        $null = New-Item -ItemType Directory -Path (Join-Path $FixtureRoot 'templates') -Force
        $null = New-Item -ItemType Directory -Path (Join-Path $FixtureRoot 'docs/verification') -Force
        [IO.File]::WriteAllText((Join-Path $FixtureRoot 'scripts/product.py'), "print('fixture')`n")
        [IO.File]::WriteAllText((Join-Path $FixtureRoot 'templates/check.ps1'), "Write-Output 'fixture'`n")
        $Inventory = @'
path,kind,coverage_status,language,exclusion_reason,verification_system
scripts/product.py,product-code,pending,Python,,unittest and trace
templates/check.ps1,executable-template,pending,PowerShell,,isolated application test
'@
        [IO.File]::WriteAllText((Join-Path $FixtureRoot 'docs/verification/codeInventory.csv'), $Inventory)
        & git -C $FixtureRoot init --quiet
        & git -C $FixtureRoot add --all -- .

        $Result = Get-CodeInventoryValidation -RepositoryRoot $FixtureRoot

        $Result.IsValid | Should -BeTrue
        $Result.IsCoverageComplete | Should -BeFalse
        $Result.ProductCodeCount | Should -Be 1
        $Result.TemplateCodeCount | Should -Be 1
        $Result.Pending.Count | Should -Be 2
    }

    It 'rejects unregistered tracked code and exclusions without a reason' {
        $FixtureRoot = Join-Path $TestDrive 'invalid-code-inventory-fixture'
        $null = New-Item -ItemType Directory -Path (Join-Path $FixtureRoot 'scripts') -Force
        $null = New-Item -ItemType Directory -Path (Join-Path $FixtureRoot 'docs/verification') -Force
        [IO.File]::WriteAllText((Join-Path $FixtureRoot 'scripts/unlisted.ps1'), "Write-Output 'fixture'`n")
        $Inventory = @'
path,kind,coverage_status,language,exclusion_reason,verification_system
scripts/unlisted.ps1,product-code,excluded,PowerShell,,none
'@
        [IO.File]::WriteAllText((Join-Path $FixtureRoot 'docs/verification/codeInventory.csv'), $Inventory)
        & git -C $FixtureRoot init --quiet
        & git -C $FixtureRoot add --all -- .

        $Result = Get-CodeInventoryValidation -RepositoryRoot $FixtureRoot

        $Result.IsValid | Should -BeFalse
        $Result.Errors -join ' ' | Should -Match 'no reason'
        $DuplicateInventory = "path,kind,coverage_status,language,exclusion_reason,verification_system`r`nscripts/unlisted.ps1,product-code,pending,PowerShell,,Pester`r`nscripts/unlisted.ps1,product-code,pending,PowerShell,,Pester`r`n"
        [IO.File]::WriteAllText((Join-Path $FixtureRoot 'docs/verification/codeInventory.csv'), $DuplicateInventory)
        & git -C $FixtureRoot add -- docs/verification/codeInventory.csv
        (Get-CodeInventoryValidation -RepositoryRoot $FixtureRoot).Errors -join ' ' | Should -Match 'duplicate'
        $MissingInventoryRoot = Join-Path $TestDrive 'missing-code-inventory'
        $null = New-Item -ItemType Directory -Path $MissingInventoryRoot
        (Get-CodeInventoryValidation -RepositoryRoot $MissingInventoryRoot).Errors -join ' ' | Should -Match 'missing'
    }

    It 'checks tracked-file inventory presence, uniqueness, categorization, and complete assignment' {
        $FixtureRoot = Join-Path $TestDrive 'tracked-inventory-fixture'
        $null = New-Item -ItemType Directory -Path (Join-Path $FixtureRoot 'docs/verification') -Force
        [IO.File]::WriteAllText((Join-Path $FixtureRoot 'README.md'), "fixture`n")
        $InventoryPath = Join-Path $FixtureRoot 'docs/trackedFileInventory.csv'
        $Inventory = "path,category,assigned_check,verification_status`r`nREADME.md,Markdown / policy / documentation,UTF-8 and links,assigned`r`ndocs/trackedFileInventory.csv,Other tracked,CSV inventory self-check,assigned`r`n"
        [IO.File]::WriteAllText($InventoryPath, $Inventory)
        & git -C $FixtureRoot init --quiet
        & git -C $FixtureRoot add --all -- .

        $Result = Get-TrackedFileInventoryValidation -RepositoryRoot $FixtureRoot

        $Result.IsValid | Should -BeTrue
        $Result.TrackedCount | Should -Be 2
        [IO.File]::WriteAllText($InventoryPath, $Inventory + "README.md,Other tracked,duplicate,assigned`r`n")
        & git -C $FixtureRoot add -- docs/trackedFileInventory.csv
        $Invalid = Get-TrackedFileInventoryValidation -RepositoryRoot $FixtureRoot
        $Invalid.IsValid | Should -BeFalse
        $Invalid.Errors -join ' ' | Should -Match 'duplicate|category'
        $EmptyInventoryRoot = Join-Path $TestDrive 'missing-tracked-inventory'
        $null = New-Item -ItemType Directory -Path $EmptyInventoryRoot
        (Get-TrackedFileInventoryValidation -RepositoryRoot $EmptyInventoryRoot).Errors -join ' ' | Should -Match 'missing'
    }

    It 'distinguishes UTF-8, UTF-16, invalid text, unexpected NUL, and recognized binary files' {
        $Utf8 = Get-TrackedFileTextClassification -Path 'notes.txt' -Bytes ([Text.Encoding]::UTF8.GetBytes("sample`r`n"))
        $Utf8.IsText | Should -BeTrue
        $Utf8.Encoding | Should -Be 'UTF-8'
        $Utf16Bytes = [byte[]]([byte[]](0xFF, 0xFE) + [Text.Encoding]::Unicode.GetBytes("sample`r`n"))
        $Utf16 = Get-TrackedFileTextClassification -Path 'utf16.txt' -Bytes $Utf16Bytes
        $Utf16.Encoding | Should -Be 'UTF-16LE'
        $Utf16.Errors -join ' ' | Should -Match 'UTF-16'
        $Utf16BeBytes = [byte[]]([byte[]](0xFE, 0xFF) + [Text.Encoding]::BigEndianUnicode.GetBytes("sample`r`n"))
        $Utf16Be = Get-TrackedFileTextClassification -Path 'utf16be.txt' -Bytes $Utf16BeBytes
        $Utf16Be.Encoding | Should -Be 'UTF-16BE'
        $Utf16Be.Errors -join ' ' | Should -Match 'UTF-16'
        $Utf8Bom = Get-TrackedFileTextClassification -Path 'bom.txt' -Bytes ([byte[]](0xEF, 0xBB, 0xBF, 0x41, 0x0D, 0x0A))
        $Utf8Bom.Errors -join ' ' | Should -Match 'BOM'
        $Invalid = Get-TrackedFileTextClassification -Path 'invalid.txt' -Bytes ([byte[]](0xFF, 0xFE, 0x41))
        $Invalid.Errors -join ' ' | Should -Match 'not valid UTF-8 or UTF-16'
        $UnexpectedNul = Get-TrackedFileTextClassification -Path 'unknown.dat' -Bytes ([byte[]](0x41, 0x00, 0x42))
        $UnexpectedNul.IsText | Should -BeTrue
        $UnexpectedNul.Errors -join ' ' | Should -Match 'NUL byte'
        $KnownBinary = Get-TrackedFileTextClassification -Path 'image.png' -Bytes ([byte[]](0x89, 0x50, 0x4E, 0x47, 0x00))
        $KnownBinary.IsText | Should -BeFalse
        $KnownBinary.Encoding | Should -Be 'binary'
    }

    It 'scans recognized binary data for credential-shaped ASCII without exposing values' {
        $Secret = 'ghp_' + ('0123456789' * 4)
        $BinaryBytes = [byte[]]([Text.Encoding]::ASCII.GetBytes($Secret) + [byte[]](0x00, 0x89, 0x50))

        $Classification = Get-TrackedFileTextClassification -Path 'image.png' -Bytes $BinaryBytes

        $Classification.IsText | Should -BeFalse
        $Classification.SecretScanContent | Should -Match $Secret
    }
}
