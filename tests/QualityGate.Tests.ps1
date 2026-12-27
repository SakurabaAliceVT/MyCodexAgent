BeforeAll {
    $script:QualityGatePath = Join-Path $PSScriptRoot '..\scripts\QualityGate.psm1'
    Import-Module $script:QualityGatePath -Force
    function script:New-CoverageFixture {
        param(
            [string]$Package = 'scripts',
            [string]$File = 'StateStore.psm1',
            [long]$MissedInstructions = 0,
            [long]$CoveredInstructions = 5,
            [long]$MissedLines = 0,
            [long]$CoveredLines = 3,
            [long]$MissedMethods = 0,
            [long]$CoveredMethods = 1
        )

        $ClassCounters = "<counter type='INSTRUCTION' missed='$MissedInstructions' covered='$CoveredInstructions'/><counter type='LINE' missed='$MissedLines' covered='$CoveredLines'/><counter type='METHOD' missed='$MissedMethods' covered='$CoveredMethods'/>"
        return "<report><package name='$Package'><class name='$Package/fixture' sourcefilename='$File'><method name='Run' desc='()'><counter type='INSTRUCTION' missed='$MissedInstructions' covered='$CoveredInstructions'/><counter type='LINE' missed='$MissedLines' covered='$CoveredLines'/><counter type='METHOD' missed='$MissedMethods' covered='$CoveredMethods'/></method>$ClassCounters</class></package><counter type='INSTRUCTION' missed='$MissedInstructions' covered='$CoveredInstructions'/><counter type='LINE' missed='$MissedLines' covered='$CoveredLines'/><counter type='METHOD' missed='$MissedMethods' covered='$CoveredMethods'/></report>"
    }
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
        [IO.File]::WriteAllText($ReportPath, '<test-results errors="0"><results/></test-results>')
        (Get-PesterReportValidation -ReportPath $ReportPath -RequiredTestsPath $Manifest).Errors -join ' ' | Should -Match 'total is missing or invalid'
    }

    It 'requires nonempty instruction, line, and method metrics for every expected source' {
        $CoveragePath = Join-Path $TestDrive 'coverage.xml'
        $Xml = New-CoverageFixture -Package 'scripts' -File 'StateStore.psm1' -CoveredMethods 2
        [IO.File]::WriteAllText($CoveragePath, $Xml)

        $Result = Get-CoverageReportValidation -ReportPath $CoveragePath -ExpectedFiles @('scripts/StateStore.psm1') -RepositoryRoot $TestDrive

        $Result.IsValid | Should -BeTrue
        $Result.Metrics.Count | Should -Be 3
        ($Result.Metrics | Where-Object Metric -eq 'LINE').Percent | Should -Be 100
    }

    It 'rejects omitted targets, missed metrics, empty metrics, and duplicate report sources' {
        $CoveragePath = Join-Path $TestDrive 'coverage.xml'
        $Xml = New-CoverageFixture -Package 'scripts' -File 'StateStore.psm1' -MissedInstructions 1 -CoveredInstructions 4 -CoveredLines 0 -CoveredMethods 2
        [IO.File]::WriteAllText($CoveragePath, $Xml)

        $Result = Get-CoverageReportValidation -ReportPath $CoveragePath -ExpectedFiles @('scripts/StateStore.psm1', 'scripts/ParserRuntime.psm1') -RepositoryRoot $TestDrive

        $Result.IsValid | Should -BeFalse
        $Result.Errors -join ' ' | Should -Match 'absent|missed|no measurable'
        $DuplicateXml = '<report><package name="scripts"><class name="scripts/a" sourcefilename="StateStore.psm1"/><class name="scripts/b" sourcefilename="StateStore.psm1"/></package></report>'
        [IO.File]::WriteAllText($CoveragePath, $DuplicateXml)
        (Get-CoverageReportValidation -ReportPath $CoveragePath -ExpectedFiles @('scripts/StateStore.psm1') -RepositoryRoot $TestDrive).Errors -join ' ' | Should -Match 'duplicate|missing|aggregate'
        [IO.File]::WriteAllText($CoveragePath, (New-CoverageFixture -Package 'other' -File 'Unknown.psm1'))
        (Get-CoverageReportValidation -ReportPath $CoveragePath -ExpectedFiles @('scripts/StateStore.psm1') -RepositoryRoot $TestDrive).Errors -join ' ' | Should -Match 'absent|unregistered'
        [IO.File]::WriteAllText($CoveragePath, '<report/>')
        (Get-CoverageReportValidation -ReportPath $CoveragePath -ExpectedFiles @('scripts/StateStore.psm1') -RepositoryRoot $TestDrive).Errors -join ' ' | Should -Match 'no source files|absent'
    }

    It 'rejects malformed reports, absent files, and an empty target list' {
        $CoveragePath = Join-Path $TestDrive 'coverage.xml'
        [IO.File]::WriteAllText($CoveragePath, 'not XML')

        (Get-CoverageReportValidation -ReportPath $CoveragePath -ExpectedFiles @('scripts/StateStore.psm1') -RepositoryRoot $TestDrive).IsValid | Should -BeFalse
        (Get-CoverageReportValidation -ReportPath (Join-Path $TestDrive 'absent.xml') -ExpectedFiles @('scripts/StateStore.psm1') -RepositoryRoot $TestDrive).IsValid | Should -BeFalse
        (Get-CoverageReportValidation -ReportPath $CoveragePath -ExpectedFiles @() -RepositoryRoot $TestDrive).IsValid | Should -BeFalse
    }

    It 'rejects negative, missing, duplicate, invalid, and inconsistent coverage counters' {
        $CoveragePath = Join-Path $TestDrive 'strict-coverage.xml'
        $Valid = New-CoverageFixture -Package 'scripts' -File 'StateStore.psm1'
        [IO.File]::WriteAllText($CoveragePath, $Valid.Replace("missed='0' covered='5'", "missed='-1' covered='6'"))
        (Get-CoverageReportValidation -ReportPath $CoveragePath -ExpectedFiles @('scripts/StateStore.psm1') -RepositoryRoot $TestDrive).Errors -join ' ' | Should -Match 'negative|invalid'
        [IO.File]::WriteAllText($CoveragePath, $Valid.Replace("<counter type='LINE' missed='0' covered='3'/>", ''))
        (Get-CoverageReportValidation -ReportPath $CoveragePath -ExpectedFiles @('scripts/StateStore.psm1') -RepositoryRoot $TestDrive).Errors -join ' ' | Should -Match 'exactly once|inconsistent'
        $DuplicateCounter = $Valid -replace "(<method name='Run' desc='\(\)'>)", '$1<counter type=''LINE'' missed=''0'' covered=''0''/>'
        [IO.File]::WriteAllText($CoveragePath, $DuplicateCounter)
        (Get-CoverageReportValidation -ReportPath $CoveragePath -ExpectedFiles @('scripts/StateStore.psm1') -RepositoryRoot $TestDrive).Errors -join ' ' | Should -Match 'exactly once|inconsistent'
        [IO.File]::WriteAllText($CoveragePath, $Valid.Replace("missed='0' covered='5'", "missed='NaN' covered='5'"))
        (Get-CoverageReportValidation -ReportPath $CoveragePath -ExpectedFiles @('scripts/StateStore.psm1') -RepositoryRoot $TestDrive).Errors -join ' ' | Should -Match 'invalid'
        [IO.File]::WriteAllText($CoveragePath, (New-CoverageFixture -Package '../escape' -File 'StateStore.psm1'))
        (Get-CoverageReportValidation -ReportPath $CoveragePath -ExpectedFiles @('scripts/StateStore.psm1') -RepositoryRoot $TestDrive).Errors -join ' ' | Should -Match 'escapes repository'
    }

    It 'validates Python coverage JSON by normalized file path and exact statement and branch totals' {
        $PythonReport = Join-Path $TestDrive 'python-coverage.json'
        $Report = @{
            meta = @{ version = '7.18.0' }
            files = @{ 'scripts/ParseFormats.py' = @{ summary = @{ num_statements = 4; covered_lines = 4; missing_lines = 0; num_branches = 2; covered_branches = 2; missing_branches = 0 } } }
            totals = @{ num_statements = 4; covered_lines = 4; missing_lines = 0; num_branches = 2; covered_branches = 2; missing_branches = 0 }
        }
        $Report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $PythonReport -Encoding utf8
        $Valid = Get-PythonCoverageReportValidation -ReportPath $PythonReport -ExpectedFiles @('scripts/ParseFormats.py') -RepositoryRoot $TestDrive -RequiredVersion '7.18.0'
        $Valid.IsValid | Should -BeTrue
        $Valid.Metrics.Count | Should -Be 2
        ($Valid.Metrics | Where-Object Metric -eq 'branches').Percent | Should -Be 100

        $Report.files['scripts/ParseFormats.py'].summary.missing_branches = 1
        $Report.totals.missing_branches = 0
        $Report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $PythonReport -Encoding utf8
        $Invalid = Get-PythonCoverageReportValidation -ReportPath $PythonReport -ExpectedFiles @('scripts/ParseFormats.py') -RepositoryRoot $TestDrive -RequiredVersion '7.18.0'
        $Invalid.IsValid | Should -BeFalse
        $Invalid.Errors -join ' ' | Should -Match 'missed|inconsistent'

        $Report.files['scripts/ParseFormats.py'].summary.missing_branches = -1
        $Report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $PythonReport -Encoding utf8
        (Get-PythonCoverageReportValidation -ReportPath $PythonReport -ExpectedFiles @('scripts/ParseFormats.py') -RepositoryRoot $TestDrive -RequiredVersion '7.18.0').Errors -join ' ' | Should -Match 'invalid'
        $Report.meta.version = '7.17.0'
        $Report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $PythonReport -Encoding utf8
        (Get-PythonCoverageReportValidation -ReportPath $PythonReport -ExpectedFiles @('scripts/ParseFormats.py') -RepositoryRoot $TestDrive -RequiredVersion '7.18.0').Errors -join ' ' | Should -Match 'version'
        Set-Content -LiteralPath $PythonReport -Value '{broken' -Encoding utf8
        (Get-PythonCoverageReportValidation -ReportPath $PythonReport -ExpectedFiles @('scripts/ParseFormats.py') -RepositoryRoot $TestDrive -RequiredVersion '7.18.0').IsValid | Should -BeFalse
        (Get-PythonCoverageReportValidation -ReportPath $PythonReport -ExpectedFiles @() -RepositoryRoot $TestDrive -RequiredVersion '7.18.0').IsValid | Should -BeFalse
    }

    It 'rejects Python coverage documents with missing top-level objects and source summaries' {
        $ReportPath = Join-Path $TestDrive 'python-coverage-missing-objects.json'
        $ValidParts = @{
            meta = @{ version = '7.18.0' }
            files = @{ 'scripts/ParseFormats.py' = @{ summary = @{ num_statements=1; covered_lines=1; missing_lines=0; num_branches=1; covered_branches=1; missing_branches=0 } } }
            totals = @{ num_statements=1; covered_lines=1; missing_lines=0; num_branches=1; covered_branches=1; missing_branches=0 }
        }
        $NonObjectRoot = '["unexpected"]'
        [IO.File]::WriteAllText($ReportPath, $NonObjectRoot)
        $InvalidRoot = Get-PythonCoverageReportValidation -ReportPath $ReportPath -ExpectedFiles @('scripts/ParseFormats.py') -RepositoryRoot $TestDrive -RequiredVersion '7.18.0'
        $InvalidRoot.IsValid | Should -BeFalse
        $InvalidRoot.Errors -join ' ' | Should -Match 'missing required meta, files, or totals objects'

        foreach ($InvalidShape in @(
            @{ meta = $null; files = $ValidParts.files; totals = $ValidParts.totals },
            @{ meta = $ValidParts.meta; files = $null; totals = $ValidParts.totals },
            @{ meta = $ValidParts.meta; files = $ValidParts.files; totals = $null }
        )) {
            $InvalidShape | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $ReportPath -Encoding utf8
            $Result = Get-PythonCoverageReportValidation -ReportPath $ReportPath -ExpectedFiles @('scripts/ParseFormats.py') -RepositoryRoot $TestDrive -RequiredVersion '7.18.0'
            $Result.IsValid | Should -BeFalse
            $Result.Errors -join ' ' | Should -Match 'malformed|missing required meta, files, or totals objects'
        }

        $ValidParts.files['scripts/ParseFormats.py'] = @{ summary = $null }
        $ValidParts | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $ReportPath -Encoding utf8
        $MissingSummary = Get-PythonCoverageReportValidation -ReportPath $ReportPath -ExpectedFiles @('scripts/ParseFormats.py') -RepositoryRoot $TestDrive -RequiredVersion '7.18.0'
        $MissingSummary.IsValid | Should -BeFalse
        $MissingSummary.Errors -join ' ' | Should -Match 'source summary is missing'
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
        $Result.CoverageStatusIsDeclarationOnly | Should -BeTrue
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

        [IO.File]::WriteAllText($InventoryPath, "path,category,assigned_check,verification_status`r`nREADME.md,,,`r`n")
        & git -C $FixtureRoot add -- docs/trackedFileInventory.csv
        $Incomplete = Get-TrackedFileInventoryValidation -RepositoryRoot $FixtureRoot
        $Incomplete.IsValid | Should -BeFalse
        $Incomplete.Errors -join ' ' | Should -Match 'missing path, category, check assignment, or status'

        [IO.File]::WriteAllText($InventoryPath, "path,path,category,assigned_check,verification_status`r`nREADME.md,README.md,Markdown / policy / documentation,UTF-8 and links,assigned`r`n")
        & git -C $FixtureRoot add -- docs/trackedFileInventory.csv
        $Malformed = Get-TrackedFileInventoryValidation -RepositoryRoot $FixtureRoot
        $Malformed.IsValid | Should -BeFalse
        $Malformed.Errors -join ' ' | Should -Match 'malformed'
    }

    It 'classifies tracked configuration, script, Gradle, and JavaScript module extensions' {
        $Root = Join-Path $TestDrive 'tracked-extension-matrix'
        $null = New-Item -ItemType Directory -Path $Root -Force
        $Definitions = @(
            @{ Ext='.md'; Category='Markdown / policy / documentation' }, @{ Ext='.json'; Category='JSON' },
            @{ Ext='.toml'; Category='TOML' }, @{ Ext='.yml'; Category='YAML' }, @{ Ext='.yaml'; Category='YAML' },
            @{ Ext='.xml'; Category='XML/MSBuild' }, @{ Ext='.props'; Category='XML/MSBuild' }, @{ Ext='.targets'; Category='XML/MSBuild' },
            @{ Ext='.ps1'; Category='PowerShell' }, @{ Ext='.psm1'; Category='PowerShell' }, @{ Ext='.psd1'; Category='PowerShell' },
            @{ Ext='.py'; Category='Python' }, @{ Ext='.js'; Category='JS/TS' }, @{ Ext='.jsx'; Category='JS/TS' },
            @{ Ext='.ts'; Category='JS/TS' }, @{ Ext='.tsx'; Category='JS/TS' }, @{ Ext='.mjs'; Category='JS/TS' },
            @{ Ext='.cjs'; Category='JS/TS' }, @{ Ext='.mts'; Category='JS/TS' }, @{ Ext='.cts'; Category='JS/TS' },
            @{ Ext='.gradle'; Category='Gradle' }, @{ Ext='.kts'; Category='Gradle' }, @{ Ext='.unknown'; Category='Other tracked' }
        )
        $Rows = [Collections.Generic.List[object]]::new()
        for ($index = 0; $index -lt $Definitions.Count; $index++) {
            $definition = $Definitions[$index]
            $path = "sample-$index$($definition.Ext)"
            [IO.File]::WriteAllText((Join-Path $Root $path), 'tracked fixture')
            $Rows.Add([pscustomobject]@{ path=$path; category=$definition.Category; assigned_check='fixture extension classification'; verification_status='assigned' })
        }
        & git -C $Root init --quiet
        & git -C $Root add --all -- .
        $inventoryPath = Join-Path $Root 'docs/trackedFileInventory.csv'
        $null = New-Item -ItemType Directory -Path (Split-Path -Parent $inventoryPath) -Force
        $Rows.Add([pscustomobject]@{ path='docs/trackedFileInventory.csv'; category='Other tracked'; assigned_check='self inventory'; verification_status='assigned' })
        $Rows | Export-Csv -LiteralPath $inventoryPath
        & git -C $Root add --all -- .

        $Valid = Get-TrackedFileInventoryValidation -RepositoryRoot $Root

        $Valid.IsValid | Should -BeTrue -Because ($Valid.Errors -join '; ')
        $Valid.TrackedCount | Should -Be ($Definitions.Count + 1)
    }

    It 'checks every tracked template and verification sample against its separate applicability record' {
        $FixtureRoot = Join-Path $TestDrive 'template-inventory-fixture'
        $null = New-Item -ItemType Directory -Path (Join-Path $FixtureRoot 'templates/sample') -Force
        $null = New-Item -ItemType Directory -Path (Join-Path $FixtureRoot 'docs/verification/samples/sample') -Force
        [IO.File]::WriteAllText((Join-Path $FixtureRoot 'templates/sample/settings.json'), '{}')
        [IO.File]::WriteAllText((Join-Path $FixtureRoot 'docs/verification/samples/sample/README.md'), "fixture`n")
        $null = New-Item -ItemType Directory -Path (Join-Path $FixtureRoot 'docs/verification') -Force
        $InventoryPath = Join-Path $FixtureRoot 'docs/verification/templateInventory.csv'
        $Inventory = "path,classification,verification_method,verification_status,evidence_reference`r`ntemplates/sample/settings.json,configuration,JSON parser,syntax-parsed,docs/verification/environment.md`r`ndocs/verification/samples/sample/README.md,documentation,Markdown link validation,reference-checked,README.md`r`n"
        [IO.File]::WriteAllText($InventoryPath, $Inventory)
        & git -C $FixtureRoot init --quiet
        & git -C $FixtureRoot add --all -- .
        $Valid = Get-TemplateInventoryValidation -RepositoryRoot $FixtureRoot
        $Valid.IsValid | Should -BeTrue
        $Valid.TemplateCount | Should -Be 2
        [IO.File]::WriteAllText($InventoryPath, $Inventory + "templates/sample/settings.json,configuration,duplicate,syntax-parsed,docs/verification/environment.md`r`n")
        & git -C $FixtureRoot add -- docs/verification/templateInventory.csv
        $Invalid = Get-TemplateInventoryValidation -RepositoryRoot $FixtureRoot
        $Invalid.IsValid | Should -BeFalse
        $Invalid.Errors -join ' ' | Should -Match 'duplicate'
        [IO.File]::WriteAllText($InventoryPath, "path,classification,verification_method,verification_status,evidence_reference`r`n")
        & git -C $FixtureRoot add -- docs/verification/templateInventory.csv
        (Get-TemplateInventoryValidation -RepositoryRoot $FixtureRoot).Errors -join ' ' | Should -Match 'empty|absent'
    }

    It 'rejects absent template inventories, empty tracked repositories, and invalid applicability rows' {
        $MissingRoot = Join-Path $TestDrive 'template-inventory-absent'
        $null = New-Item -ItemType Directory -Path $MissingRoot -Force
        (Get-TemplateInventoryValidation -RepositoryRoot $MissingRoot).Errors -join ' ' | Should -Match 'inventory is missing'

        $EmptyGitRoot = Join-Path $TestDrive 'template-inventory-empty-git'
        $null = New-Item -ItemType Directory -Path (Join-Path $EmptyGitRoot 'docs/verification') -Force
        & git -C $EmptyGitRoot init --quiet
        [IO.File]::WriteAllText((Join-Path $EmptyGitRoot 'docs/verification/templateInventory.csv'), "path,classification,verification_method,verification_status,evidence_reference`n")
        & git -C $EmptyGitRoot add --all -- .
        (Get-TemplateInventoryValidation -RepositoryRoot $EmptyGitRoot).Errors -join ' ' | Should -Match 'empty|could not enumerate'

        $NoTrackedRoot = Join-Path $TestDrive 'template-inventory-no-tracked-files'
        $null = New-Item -ItemType Directory -Path (Join-Path $NoTrackedRoot 'docs/verification') -Force
        [IO.File]::WriteAllText((Join-Path $NoTrackedRoot 'docs/verification/templateInventory.csv'), "path,classification,verification_method,verification_status,evidence_reference`r`n")
        & git -C $NoTrackedRoot init --quiet
        (Get-TemplateInventoryValidation -RepositoryRoot $NoTrackedRoot).Errors -join ' ' | Should -Match 'could not enumerate'

        $NoGitRoot = Join-Path $TestDrive 'template-inventory-without-git'
        $null = New-Item -ItemType Directory -Path (Join-Path $NoGitRoot 'docs/verification') -Force
        [IO.File]::WriteAllText((Join-Path $NoGitRoot 'docs/verification/templateInventory.csv'), "path,classification,verification_method,verification_status,evidence_reference`r`n")
        $NoGitResult = Get-TemplateInventoryValidation -RepositoryRoot $NoGitRoot
        $NoGitResult.IsValid | Should -BeFalse
        $NoGitResult.Errors -join ' ' | Should -Match 'malformed|could not enumerate'

        $MalformedRoot = Join-Path $TestDrive 'template-inventory-malformed-csv'
        $null = New-Item -ItemType Directory -Path (Join-Path $MalformedRoot 'docs/verification') -Force
        [IO.File]::WriteAllText((Join-Path $MalformedRoot 'docs/verification/templateInventory.csv'), "path,path,classification,verification_method,verification_status,evidence_reference`r`nitem,item,configuration,consumer,notRun,ref`r`n")
        $Malformed = Get-TemplateInventoryValidation -RepositoryRoot $MalformedRoot
        $Malformed.IsValid | Should -BeFalse
        $Malformed.Errors -join ' ' | Should -Match 'malformed'

        $Root = Join-Path $TestDrive 'template-inventory-invalid-rows'
        $null = New-Item -ItemType Directory -Path (Join-Path $Root 'templates/sample') -Force
        $null = New-Item -ItemType Directory -Path (Join-Path $Root 'docs/verification') -Force
        [IO.File]::WriteAllText((Join-Path $Root 'templates/sample/item.json'), '{}')
        $InventoryPath = Join-Path $Root 'docs/verification/templateInventory.csv'
        $Inventory = "path,classification,verification_method,verification_status,evidence_reference`r`ntemplates/sample/item.json,unknown,,unknown,`r`ntemplates/sample/item.json,configuration,TBD,consumer-tested,missing.md`r`ntemplates/sample/untracked.json,configuration,JSON consumer,notRun,docs/verification/environment.md`r`n"
        [IO.File]::WriteAllText($InventoryPath, $Inventory)
        & git -C $Root init --quiet
        & git -C $Root add --all -- .
        $Result = Get-TemplateInventoryValidation -RepositoryRoot $Root
        $Result.IsValid | Should -BeFalse
        $Result.Errors -join ' ' | Should -Match 'incomplete row|unknown|without a concrete method|duplicate|not tracked'
    }

    It 'classifies executable modules and configuration templates by their actual role' {
        $InventoryPath = Join-Path $PSScriptRoot '..\docs\verification\templateInventory.csv'
        $Rows = @(Import-Csv -LiteralPath $InventoryPath)
        $ExpectedClassifications = @{
            'templates/languages/javaScript/eslint.config.mjs' = 'configuration'
            'templates/languages/javaScript/jest.config.cjs' = 'executable-code'
            'templates/languages/typeScript/eslint.config.mjs' = 'configuration'
            'templates/languages/typeScript/jest.config.cjs' = 'executable-code'
            'templates/languages/java/build.gradle.kts' = 'executable-code'
            'templates/languages/kotlin/build.gradle.kts' = 'executable-code'
            'templates/languages/c/CMakeLists.txt' = 'executable-code'
            'templates/languages/cpp/CMakeLists.txt' = 'executable-code'
            'templates/common/.editorconfig' = 'configuration'
            'templates/common/.gitattributes' = 'configuration'
            'templates/languages/cpp/.clang-format' = 'configuration'
            'templates/languages/cpp/.clang-tidy' = 'configuration'
            'templates/languages/lua/.luacheckrc' = 'configuration'
            'templates/languages/shellScript/.shellcheckrc' = 'configuration'
            'templates/languages/cSharp/editorconfig.fragment' = 'configuration'
            'templates/languages/kotlin/editorconfig.fragment' = 'configuration'
            'templates/languages/powerShell/editorconfig.fragment' = 'configuration'
            'templates/languages/shellScript/editorconfig.fragment' = 'configuration'
        }

        foreach ($Path in $ExpectedClassifications.Keys) {
            $MatchedRows = @($Rows | Where-Object { $_.path -eq $Path })
            $MatchedRows.Count | Should -Be 1
            $MatchedRows[0].classification | Should -Be $ExpectedClassifications[$Path]
        }
    }

    It 'distinguishes UTF-8, UTF-16, invalid text, unexpected NUL, and recognized binary files' {
        $EmptyMarkdown = Get-TrackedFileTextClassification -Path 'DRAFT.md' -Bytes ([byte[]]::new(0))
        $EmptyMarkdown.IsText | Should -BeTrue
        $EmptyMarkdown.Encoding | Should -Be 'UTF-8'
        $EmptyMarkdown.Content | Should -Be ''
        $EmptyMarkdown.Errors.Count | Should -Be 0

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

    It 'validates evidence for every supported template verification method and raw report integrity' {
        $Root = Join-Path $TestDrive 'template-evidence'
        $RawRoot = Join-Path $Root 'raw'
        $null = New-Item -ItemType Directory -Path $RawRoot -Force
        $Commit = 'a' * 40
        $RunId = 'run-123'
        $Definitions = @(
            @{ path='templates/app'; method='application-quality'; metrics=@{ testsDiscovered=1; testsRun=1; testsPassed=1; testsFailed=0; coverageStatementsCovered=2; coverageStatementsTotal=2; coverageBranchesCovered=1; coverageBranchesTotal=1; coverageFunctionsCovered=1; coverageFunctionsTotal=1 } },
            @{ path='templates/config'; method='consumer-configuration'; metrics=@{ syntaxParsePassed=1; consumerLoadPassed=1; consumerAssertionsPassed=1; consumerAssertionsFailed=0 } },
            @{ path='templates/docs'; method='markdown-reference'; metrics=@{ markdownParsed=1; markdownHeadingsFound=1; localLinksChecked=1; localLinksBroken=0 } },
            @{ path='templates/ignore'; method='ignore-semantics'; metrics=@{ ignoredPathsExpected=1; ignoredPathsObserved=1; retainedPathsExpected=1; retainedPathsObserved=1; unexpectedTrackedPaths=0 } },
            @{ path='templates/fixture'; method='fixture-consumer'; metrics=@{ consumerLoaded=1; consumerAssertionsPassed=1; consumerAssertionsFailed=0 } }
        )
        $Contracts = foreach ($Definition in $Definitions) { [pscustomobject]@{ path=$Definition.path; method_id=$Definition.method; required_metrics=(@($Definition.metrics.Keys | Sort-Object) -join ';') } }
        $ContractPath = Join-Path $Root 'contract.csv'
        $Contracts | Export-Csv -LiteralPath $ContractPath
        $Rows = foreach ($Definition in $Definitions) {
            $Raw = [ordered]@{ path=$Definition.path; commit=$Commit; runId=$RunId; methodId=$Definition.method; tool='validator'; toolVersion='1.0.0'; result='pass'; metrics=$Definition.metrics }
            $RawName = $Definition.path.Replace('/', '_') + '.json'
            $RawPath = Join-Path $RawRoot $RawName
            $RawJson = ConvertTo-Json -InputObject $Raw -Compress -Depth 8
            [IO.File]::WriteAllText($RawPath, $RawJson, [Text.UTF8Encoding]::new($false))
            [pscustomobject]@{ path=$Definition.path; commit=$Commit; runId=$RunId; methodId=$Definition.method; tool='validator'; toolVersion='1.0.0'; result='pass'; metrics=$Definition.metrics; rawReport=@{ path="raw/$RawName"; sha256=(Get-FileHash $RawPath -Algorithm SHA256).Hash.ToLowerInvariant() } }
        }
        $ReportPath = Join-Path $Root 'report.json'
        $Report = @{ schemaVersion=1; status='complete'; commit=$Commit; runId=$RunId; results=@($Rows) }
        $Report | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $ReportPath -Encoding utf8

        $Valid = Get-TemplateEvidenceValidation -ReportPath $ReportPath -ExpectedPaths @($Definitions.path) -ExpectedCommit $Commit -ContractPath $ContractPath -EvidenceRoot $Root -ExpectedRunId $RunId

        $Valid.IsValid | Should -BeTrue -Because ($Valid.Errors -join '; ')
        $Valid.VerifiedCount | Should -Be 5
        $Report.results[0].rawReport.sha256 = '0' * 64
        $Report | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $ReportPath -Encoding utf8
        $Tampered = Get-TemplateEvidenceValidation -ReportPath $ReportPath -ExpectedPaths @($Definitions.path) -ExpectedCommit $Commit -ContractPath $ContractPath -EvidenceRoot $Root -ExpectedRunId $RunId
        $Tampered.IsValid | Should -BeFalse
        $Tampered.Errors -join ' ' | Should -Match 'SHA-256'

        $FailureScenarios = @(
            @{ Index=0; Metric='testsDiscovered'; Value=0 },
            @{ Index=0; Metric='testsRun'; Value=0 },
            @{ Index=0; Metric='testsPassed'; Value=0 },
            @{ Index=0; Metric='testsFailed'; Value=1 },
            @{ Index=0; Metric='coverageStatementsCovered'; Value=1 },
            @{ Index=0; Metric='coverageStatementsTotal'; Value=0 },
            @{ Index=0; Metric='coverageBranchesTotal'; Value=0 },
            @{ Index=0; Metric='coverageFunctionsCovered'; Value=0 },
            @{ Index=0; Metric='coverageFunctionsTotal'; Value=0 },
            @{ Index=1; Metric='consumerLoadPassed'; Value=0 },
            @{ Index=1; Metric='syntaxParsePassed'; Value=0 },
            @{ Index=1; Metric='consumerAssertionsPassed'; Value=0 },
            @{ Index=1; Metric='consumerAssertionsFailed'; Value=1 },
            @{ Index=2; Metric='localLinksBroken'; Value=1 },
            @{ Index=2; Metric='markdownParsed'; Value=0 },
            @{ Index=2; Metric='markdownHeadingsFound'; Value=0 },
            @{ Index=3; Metric='unexpectedTrackedPaths'; Value=1 },
            @{ Index=3; Metric='ignoredPathsExpected'; Value=0 },
            @{ Index=3; Metric='ignoredPathsObserved'; Value=0 },
            @{ Index=3; Metric='retainedPathsExpected'; Value=0 },
            @{ Index=3; Metric='retainedPathsObserved'; Value=0 },
            @{ Index=4; Metric='consumerAssertionsFailed'; Value=1 },
            @{ Index=4; Metric='consumerAssertionsPassed'; Value=0 },
            @{ Index=4; Metric='consumerLoaded'; Value=0 }
        )
        foreach ($Scenario in $FailureScenarios) {
            $Row = $Rows[$Scenario.Index]
            $Row.metrics = @{}
            foreach ($MetricName in $Definitions[$Scenario.Index].metrics.Keys) { $Row.metrics[$MetricName] = $Definitions[$Scenario.Index].metrics[$MetricName] }
            $Row.metrics[$Scenario.Metric] = $Scenario.Value
            $RawPath = Join-Path $Root ([string]$Row.rawReport.path)
            $RawRow = [ordered]@{ path=$Row.path; commit=$Row.commit; runId=$Row.runId; methodId=$Row.methodId; tool=$Row.tool; toolVersion=$Row.toolVersion; result=$Row.result; metrics=$Row.metrics }
            [IO.File]::WriteAllText($RawPath, (ConvertTo-Json -InputObject $RawRow -Compress -Depth 8), [Text.UTF8Encoding]::new($false))
            $Row.rawReport.sha256 = (Get-FileHash -LiteralPath $RawPath -Algorithm SHA256).Hash.ToLowerInvariant()
            $Report.results = @($Rows)
            $Report | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $ReportPath -Encoding utf8
            $Rejected = Get-TemplateEvidenceValidation -ReportPath $ReportPath -ExpectedPaths @($Definitions.path) -ExpectedCommit $Commit -ContractPath $ContractPath -EvidenceRoot $Root -ExpectedRunId $RunId
            $Rejected.IsValid | Should -BeFalse -Because "$($Scenario.Metric) must reject a failed consumer result"
        }

        $Rows[0].metrics = $Definitions[0].metrics
        $Rows[0].rawReport.path = '../outside.json'
        $Report.results = @($Rows)
        $Report | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $ReportPath -Encoding utf8
        $UnsafeReference = Get-TemplateEvidenceValidation -ReportPath $ReportPath -ExpectedPaths @($Definitions.path) -ExpectedCommit $Commit -ContractPath $ContractPath -EvidenceRoot $Root -ExpectedRunId $RunId
        $UnsafeReference.Errors -join ' ' | Should -Match 'Raw report reference is missing or unsafe'

        $Rows[0].rawReport.path = 'raw/missing.json'
        $Rows[0].rawReport.sha256 = '0' * 64
        $Report | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $ReportPath -Encoding utf8
        $MissingRaw = Get-TemplateEvidenceValidation -ReportPath $ReportPath -ExpectedPaths @($Definitions.path) -ExpectedCommit $Commit -ContractPath $ContractPath -EvidenceRoot $Root -ExpectedRunId $RunId
        $MissingRaw.Errors -join ' ' | Should -Match 'Raw report is missing or escapes'

        $Rows[0].rawReport.path = 'raw/templates_app.json'
        $RawPath = Join-Path $RawRoot 'templates_app.json'
        $Raw = [ordered]@{ path='templates/different'; commit=$Commit; runId=$RunId; methodId='application-quality'; tool='validator'; toolVersion='1.0.0'; result='pass'; metrics=$Definitions[0].metrics }
        [IO.File]::WriteAllText($RawPath, (ConvertTo-Json -InputObject $Raw -Compress -Depth 8), [Text.UTF8Encoding]::new($false))
        $Rows[0].rawReport.sha256 = (Get-FileHash -LiteralPath $RawPath -Algorithm SHA256).Hash.ToLowerInvariant()
        $Report | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $ReportPath -Encoding utf8
        $MismatchedRaw = Get-TemplateEvidenceValidation -ReportPath $ReportPath -ExpectedPaths @($Definitions.path) -ExpectedCommit $Commit -ContractPath $ContractPath -EvidenceRoot $Root -ExpectedRunId $RunId
        $MismatchedRaw.Errors -join ' ' | Should -Match 'Raw report content does not correspond'
    }

    It 'rejects missing, malformed, mismatched, skipped, and incomplete Python test reports' {
        $ReportPath = Join-Path $TestDrive 'python-tests.json'
        $Commit = 'b' * 40
        $ValidReport = @{ schemaVersion=1; commit=$Commit; discovered=@('test_parser.a','test_parser.b'); testsRun=2; failures=0; errors=0; skipped=0; expectedFailures=0; unexpectedSuccesses=0; manifestErrors=@() }
        (Get-PythonTestReportValidation -ReportPath $ReportPath -RequiredTests @('test_parser.a') -ExpectedCommit $Commit).IsValid | Should -BeFalse
        $ValidReport | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $ReportPath -Encoding utf8
        $Good = Get-PythonTestReportValidation -ReportPath $ReportPath -RequiredTests @('test_parser.a','test_parser.b') -ExpectedCommit $Commit
        $Good.IsValid | Should -BeTrue -Because ($Good.Errors -join '; ')
        $Good.Passed | Should -Be 2
        $ValidReport.skipped = 1
        $ValidReport | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $ReportPath -Encoding utf8
        $Skipped = Get-PythonTestReportValidation -ReportPath $ReportPath -RequiredTests @('test_parser.a','test_parser.b') -ExpectedCommit $Commit
        $Skipped.IsValid | Should -BeFalse
        $Skipped.Skipped | Should -Be 1
        $ValidReport.skipped = 0; $ValidReport.discovered = @('test_parser.a','test_parser.a')
        $ValidReport | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $ReportPath -Encoding utf8
        (Get-PythonTestReportValidation -ReportPath $ReportPath -RequiredTests @('test_parser.a','test_parser.b') -ExpectedCommit $Commit).Errors -join ' ' | Should -Match 'duplicate|match'
        Set-Content -LiteralPath $ReportPath -Value '{broken' -Encoding utf8
        (Get-PythonTestReportValidation -ReportPath $ReportPath -RequiredTests @('test_parser.a') -ExpectedCommit $Commit).IsValid | Should -BeFalse
    }

    It 'rejects malformed required-test manifests and NUnit counters outside the tracked repository' {
        $Root = Join-Path $TestDrive 'pester-boundaries'
        $null = New-Item -ItemType Directory -Path $Root
        $null = & git -C $Root init --quiet
        $Manifest = Join-Path $Root 'required.txt'
        $ReportPath = Join-Path $Root 'results.xml'
        [IO.File]::WriteAllText($Manifest, "case.alpha`n")
        [IO.File]::WriteAllText($ReportPath, '<test-results total="1" errors="0" failures="0" not-run="0" inconclusive="0" ignored="0" skipped="0" invalid="0"><results><test-case name="case.alpha" executed="True" success="True" result="Success"/></results></test-results>')
        $Outside = Get-PesterReportValidation -ReportPath $ReportPath -RequiredTestsPath $Manifest -RepositoryRoot $Root
        $Outside.Errors -join ' ' | Should -Match 'not Git tracked'
        $null = & git -C $Root add required.txt
        $Valid = Get-PesterReportValidation -ReportPath $ReportPath -RequiredTestsPath $Manifest -RepositoryRoot $Root
        $Valid.IsValid | Should -BeTrue
        $OutsideManifest = Join-Path $TestDrive 'outside-required.txt'
        [IO.File]::WriteAllText($OutsideManifest, "case.alpha`n")
        $OutsideResult = Get-PesterReportValidation -ReportPath $ReportPath -RequiredTestsPath $OutsideManifest -RepositoryRoot $Root
        $OutsideResult.Errors -join ' ' | Should -Match 'manifest is outside the repository'
        [IO.File]::WriteAllText($Manifest, " case.alpha `ncase.alpha`n")
        $MalformedManifest = Get-PesterReportValidation -ReportPath $ReportPath -RequiredTestsPath $Manifest
        $MalformedManifest.Errors -join ' ' | Should -Match 'malformed identifier|duplicate'
        [IO.File]::WriteAllText($Manifest, "case.alpha`ncase.alpha`n")
        (Get-PesterReportValidation -ReportPath $ReportPath -RequiredTestsPath $Manifest).Errors -join ' ' | Should -Match 'duplicate identifiers'
        [IO.File]::WriteAllText($Manifest, "`n# comment`n")
        (Get-PesterReportValidation -ReportPath $ReportPath -RequiredTestsPath $Manifest).Errors -join ' ' | Should -Match 'empty'
        [IO.File]::WriteAllText($Manifest, "case.alpha`n")
        [IO.File]::WriteAllText($ReportPath, '<test-results total="1" errors="bad"><results><test-case name="" executed="False" success="False" result="Ignored"/></results></test-results>')
        $BadCounters = Get-PesterReportValidation -ReportPath $ReportPath -RequiredTestsPath $Manifest
        $BadCounters.Errors -join ' ' | Should -Match 'counter errors|without an identifier|successfully'
    }

    It 'rejects coverage targets and sources that escape the repository or lack complete aggregates' {
        $CoveragePath = Join-Path $TestDrive 'coverage-path-boundaries.xml'
        [IO.File]::WriteAllText($CoveragePath, (New-CoverageFixture -Package 'scripts' -File 'StateStore.psm1'))
        $EscapingTarget = Get-CoverageReportValidation -ReportPath $CoveragePath -ExpectedFiles @('../outside.psm1') -RepositoryRoot $TestDrive
        $EscapingTarget.Errors -join ' ' | Should -Match 'escapes repository'
        $OutsideSource = New-CoverageFixture -Package 'scripts' -File ([IO.Path]::GetFullPath((Join-Path $TestDrive '..\outside.psm1')))
        [IO.File]::WriteAllText($CoveragePath, $OutsideSource)
        $EscapingSource = Get-CoverageReportValidation -ReportPath $CoveragePath -ExpectedFiles @('scripts/StateStore.psm1') -RepositoryRoot $TestDrive
        $EscapingSource.Errors -join ' ' | Should -Match 'escapes repository'
        [IO.File]::WriteAllText($CoveragePath, '<report><package name="scripts"><class name="x" sourcefilename="StateStore.psm1"/></package></report>')
        $MissingMethodCounters = Get-CoverageReportValidation -ReportPath $CoveragePath -ExpectedFiles @('scripts/StateStore.psm1') -RepositoryRoot $TestDrive
        $MissingMethodCounters.Errors -join ' ' | Should -Match 'no method entries|must have exactly one|inconsistent'
        [IO.File]::WriteAllText($CoveragePath, '<coverage/>')
        (Get-CoverageReportValidation -ReportPath $CoveragePath -ExpectedFiles @('scripts/StateStore.psm1') -RepositoryRoot $TestDrive).Errors -join ' ' | Should -Match 'root element'
    }

    It 'rejects duplicate coverage targets and classes without a package or source path' {
        $CoveragePath = Join-Path $TestDrive 'coverage-class-boundaries.xml'
        [IO.File]::WriteAllText($CoveragePath, (New-CoverageFixture -Package 'scripts' -File 'StateStore.psm1'))
        $DuplicateTarget = Get-CoverageReportValidation -ReportPath $CoveragePath -ExpectedFiles @('scripts/StateStore.psm1','scripts/StateStore.psm1') -RepositoryRoot $TestDrive
        $DuplicateTarget.Errors -join ' ' | Should -Match 'duplicate paths'
        [IO.File]::WriteAllText($CoveragePath, '<report><package name=""><class name="fixture" sourcefilename=""/></package></report>')
        $MissingClassPath = Get-CoverageReportValidation -ReportPath $CoveragePath -ExpectedFiles @('scripts/StateStore.psm1') -RepositoryRoot $TestDrive
        $MissingClassPath.Errors -join ' ' | Should -Match 'source path or package is missing'
    }

    It 'rejects Python coverage paths, summaries, counters, and aggregate totals that are incomplete' {
        $ReportPath = Join-Path $TestDrive 'python-coverage-boundaries.json'
        $Root = $TestDrive
        $Base = @{ meta=@{ version='7.18.0' }; files=@{ 'scripts/ParseFormats.py'=@{ summary=@{ num_statements=1; covered_lines=1; missing_lines=0; num_branches=1; covered_branches=1; missing_branches=0 } } }; totals=@{ num_statements=1; covered_lines=1; missing_lines=0; num_branches=1; covered_branches=1; missing_branches=0 } }
        $Base | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $ReportPath -Encoding utf8
        (Get-PythonCoverageReportValidation -ReportPath $ReportPath -ExpectedFiles @('../outside.py') -RepositoryRoot $Root -RequiredVersion '7.18.0').Errors -join ' ' | Should -Match 'escapes repository'
        $Base.files = @{ '../outside.py'=@{ summary=@{ num_statements=1; covered_lines=1; missing_lines=0; num_branches=1; covered_branches=1; missing_branches=0 } } }
        $Base | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $ReportPath -Encoding utf8
        $Escaping = Get-PythonCoverageReportValidation -ReportPath $ReportPath -ExpectedFiles @('scripts/ParseFormats.py') -RepositoryRoot $Root -RequiredVersion '7.18.0'
        $Escaping.Errors -join ' ' | Should -Match 'escapes repository'
        $Base.files = @{ 'scripts/ParseFormats.py'=@{ summary=@{ num_statements=1; covered_lines=1; missing_lines=0; num_branches=1; covered_branches=1; missing_branches=0 } } }
        $Base.files['scripts/ParseFormats.py'].summary.Remove('covered_lines')
        $Base | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $ReportPath -Encoding utf8
        (Get-PythonCoverageReportValidation -ReportPath $ReportPath -ExpectedFiles @('scripts/ParseFormats.py') -RepositoryRoot $Root -RequiredVersion '7.18.0').Errors -join ' ' | Should -Match 'missing or invalid'
        $Base.files['scripts/ParseFormats.py'].summary['covered_lines'] = 1
        $Base.totals.num_branches = 99
        $Base | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $ReportPath -Encoding utf8
        (Get-PythonCoverageReportValidation -ReportPath $ReportPath -ExpectedFiles @('scripts/ParseFormats.py') -RepositoryRoot $Root -RequiredVersion '7.18.0').Errors -join ' ' | Should -Match 'inconsistent with file reports'

        $Base.totals.num_branches = 1
        $Base.files['scripts/ParseFormats.py'].summary.num_statements = 2
        $Base.files['scripts/ParseFormats.py'].summary.num_branches = 2
        $Base | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $ReportPath -Encoding utf8
        $InconsistentFile = Get-PythonCoverageReportValidation -ReportPath $ReportPath -ExpectedFiles @('scripts/ParseFormats.py') -RepositoryRoot $Root -RequiredVersion '7.18.0'
        $InconsistentFile.Errors -join ' ' | Should -Match 'statement totals are inconsistent|branch totals are inconsistent'

        $Base.files['scripts/ParseFormats.py'].summary.num_statements = 1
        $Base.files['scripts/ParseFormats.py'].summary.num_branches = 1
        $Base.totals.Remove('missing_lines')
        $Base | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $ReportPath -Encoding utf8
        $InvalidAggregate = Get-PythonCoverageReportValidation -ReportPath $ReportPath -ExpectedFiles @('scripts/ParseFormats.py') -RepositoryRoot $Root -RequiredVersion '7.18.0'
        $InvalidAggregate.Errors -join ' ' | Should -Match 'aggregate coverage counter missing_lines is missing or invalid'
    }

    It 'rejects malformed Python coverage structures, duplicate paths, overflow, and zero measurements' {
        $ReportPath = Join-Path $TestDrive 'python-coverage-structure-boundaries.json'
        $Root = $TestDrive
        $Base = @{ meta=@{ version='7.18.0' }; files=@{ 'scripts/ParseFormats.py'=@{ summary=@{ num_statements=1; covered_lines=1; missing_lines=0; num_branches=1; covered_branches=1; missing_branches=0 } } }; totals=@{ num_statements=1; covered_lines=1; missing_lines=0; num_branches=1; covered_branches=1; missing_branches=0 } }
        $Base.files['scripts/ParseFormats.py'].summary.num_statements = 0
        $Base.files['scripts/ParseFormats.py'].summary.covered_lines = 0
        $Base.files['scripts/ParseFormats.py'].summary.num_branches = 0
        $Base.files['scripts/ParseFormats.py'].summary.covered_branches = 0
        $Base.totals.num_statements = 0; $Base.totals.covered_lines = 0
        $Base.totals.num_branches = 0; $Base.totals.covered_branches = 0
        $Base | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $ReportPath -Encoding utf8
        (Get-PythonCoverageReportValidation -ReportPath $ReportPath -ExpectedFiles @('scripts/ParseFormats.py') -RepositoryRoot $Root -RequiredVersion '7.18.0').Errors -join ' ' | Should -Match 'no measurable items'

        $Base.files = @{ 'scripts/ParseFormats.py'=@{ summary=@{ num_statements='999999999999999999999999'; covered_lines=1; missing_lines=0; num_branches=1; covered_branches=1; missing_branches=0 } } }
        $Base | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $ReportPath -Encoding utf8
        (Get-PythonCoverageReportValidation -ReportPath $ReportPath -ExpectedFiles @('scripts/ParseFormats.py') -RepositoryRoot $Root -RequiredVersion '7.18.0').Errors -join ' ' | Should -Match 'exceeds range|counter.*invalid|malformed'

        $Base.files = @{ 'scripts/ParseFormats.py'=@{ summary=@{ num_statements=1; covered_lines=1; missing_lines=0; num_branches=1; covered_branches=1; missing_branches=0 } }; 'scripts\ParseFormats.py'=@{ summary=@{ num_statements=1; covered_lines=1; missing_lines=0; num_branches=1; covered_branches=1; missing_branches=0 } } }
        $Base.totals = @{ num_statements=2; covered_lines=2; missing_lines=0; num_branches=2; covered_branches=2; missing_branches=0 }
        $Base | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $ReportPath -Encoding utf8
        (Get-PythonCoverageReportValidation -ReportPath $ReportPath -ExpectedFiles @('scripts/ParseFormats.py','scripts/ParseFormats.py') -RepositoryRoot $Root -RequiredVersion '7.18.0').Errors -join ' ' | Should -Match 'duplicates|duplicate normalized'

        $Base.files = @{ 'scripts/ParseFormats.py'=@{ summary=@{ num_statements=1; covered_lines=1; missing_lines=0; num_branches=1; covered_branches=1; missing_branches=0 } }; 'scripts/other.py'=@{ summary=@{ num_statements=1; covered_lines=1; missing_lines=0; num_branches=1; covered_branches=1; missing_branches=0 } } }
        $Base | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $ReportPath -Encoding utf8
        (Get-PythonCoverageReportValidation -ReportPath $ReportPath -ExpectedFiles @('scripts/ParseFormats.py') -RepositoryRoot $Root -RequiredVersion '7.18.0').Errors -join ' ' | Should -Match 'unregistered source file|inconsistent with file reports'
    }

    It 'rejects unsupported and missing template evidence records and invalid report schemas' {
        $Root = Join-Path $TestDrive 'template-evidence-invalid'
        $null = New-Item -ItemType Directory -Path $Root
        $Commit = 'c' * 40
        $RunId = 'run-invalid-cases'
        $Path = 'templates/config'
        $ContractPath = Join-Path $Root 'contract.csv'
        [pscustomobject]@{ path=$Path; method_id='consumer-configuration'; required_metrics='syntaxParsePassed;consumerLoadPassed;consumerAssertionsPassed;consumerAssertionsFailed' } | Export-Csv -LiteralPath $ContractPath
        $Metrics = @{ syntaxParsePassed=1; consumerLoadPassed=1; consumerAssertionsPassed=1; consumerAssertionsFailed=0 }
        $RawPath = Join-Path $Root 'raw.json'
        $Raw = @{ path=$Path; commit=$Commit; runId=$RunId; methodId='consumer-configuration'; tool='consumer'; toolVersion='1'; result='pass'; metrics=$Metrics }
        $Raw | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $RawPath -Encoding utf8
        $Row = @{ path=$Path; commit=$Commit; runId=$RunId; methodId='consumer-configuration'; tool='consumer'; toolVersion='1'; result='pass'; metrics=$Metrics; rawReport=@{ path='raw.json'; sha256=(Get-FileHash $RawPath -Algorithm SHA256).Hash.ToLowerInvariant() } }
        $ReportPath = Join-Path $Root 'report.json'
        $Report = @{ schemaVersion=1; status='complete'; commit=$Commit; runId=$RunId; results=@($Row) }
        $GoodRow = $Row.Clone()
        $Report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $ReportPath -Encoding utf8

        (Get-TemplateEvidenceValidation -ReportPath (Join-Path $Root 'absent.json') -ExpectedPaths @($Path) -ExpectedCommit $Commit -ContractPath $ContractPath -EvidenceRoot $Root -ExpectedRunId $RunId).Errors -join ' ' | Should -Match 'evidence, contract, or isolated evidence directory is missing'
        (Get-TemplateEvidenceValidation -ReportPath $ReportPath -ExpectedPaths @($Path) -ExpectedCommit $Commit -ContractPath (Join-Path $Root 'absent.csv') -EvidenceRoot $Root -ExpectedRunId $RunId).Errors -join ' ' | Should -Match 'evidence, contract, or isolated evidence directory is missing'
        (Get-TemplateEvidenceValidation -ReportPath $ReportPath -ExpectedPaths @($Path) -ExpectedCommit $Commit -ContractPath $ContractPath -EvidenceRoot (Join-Path $Root 'absent-root') -ExpectedRunId $RunId).Errors -join ' ' | Should -Match 'evidence, contract, or isolated evidence directory is missing'

        $DuplicateContractPath = Join-Path $Root 'contract-duplicate.csv'
        @(
            [pscustomobject]@{ path=$Path; method_id='consumer-configuration'; required_metrics='syntaxParsePassed;consumerLoadPassed;consumerAssertionsPassed;consumerAssertionsFailed' },
            [pscustomobject]@{ path=$Path; method_id='consumer-configuration'; required_metrics='syntaxParsePassed;consumerLoadPassed;consumerAssertionsPassed;consumerAssertionsFailed' }
        ) | Export-Csv -LiteralPath $DuplicateContractPath
        (Get-TemplateEvidenceValidation -ReportPath $ReportPath -ExpectedPaths @($Path) -ExpectedCommit $Commit -ContractPath $DuplicateContractPath -EvidenceRoot $Root -ExpectedRunId $RunId).Errors -join ' ' | Should -Match 'contract is empty, duplicated, or does not match'

        $UnexpectedRow = $GoodRow.Clone(); $UnexpectedRow.path = 'templates/unexpected.json'
        $Report.results = @($UnexpectedRow)
        $Report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $ReportPath -Encoding utf8
        (Get-TemplateEvidenceValidation -ReportPath $ReportPath -ExpectedPaths @($Path) -ExpectedCommit $Commit -ContractPath $ContractPath -EvidenceRoot $Root -ExpectedRunId $RunId).Errors -join ' ' | Should -Match 'Unexpected template evidence path'

        $Report.results = @($GoodRow.Clone(), $GoodRow.Clone())
        $Report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $ReportPath -Encoding utf8
        (Get-TemplateEvidenceValidation -ReportPath $ReportPath -ExpectedPaths @($Path) -ExpectedCommit $Commit -ContractPath $ContractPath -EvidenceRoot $Root -ExpectedRunId $RunId).Errors -join ' ' | Should -Match 'duplicate paths'

        $Report.results = @($GoodRow.Clone())
        $Report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $ReportPath -Encoding utf8
        $Report.results[0].methodId = 'unknown-method'
        $Report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $ReportPath -Encoding utf8
        $UnknownMethod = Get-TemplateEvidenceValidation -ReportPath $ReportPath -ExpectedPaths @($Path) -ExpectedCommit $Commit -ContractPath $ContractPath -EvidenceRoot $Root -ExpectedRunId $RunId
        $UnknownMethod.Errors -join ' ' | Should -Match 'mismatched|unknown verification method'

        foreach ($RootMutation in @(
            @{ Property='schemaVersion'; Value=2 },
            @{ Property='status'; Value='incomplete' },
            @{ Property='commit'; Value=('e' * 40) },
            @{ Property='runId'; Value='different-run' }
        )) {
            $Report[$RootMutation.Property] = $RootMutation.Value
            $Report.results = @($GoodRow.Clone())
            $Report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $ReportPath -Encoding utf8
            $InvalidRoot = Get-TemplateEvidenceValidation -ReportPath $ReportPath -ExpectedPaths @($Path) -ExpectedCommit $Commit -ContractPath $ContractPath -EvidenceRoot $Root -ExpectedRunId $RunId
            $InvalidRoot.Errors -join ' ' | Should -Match 'schema, status, target commit, or execution identifier is invalid'
        }
        $Report.schemaVersion = 1; $Report.status = 'complete'; $Report.commit = $Commit; $Report.runId = $RunId

        foreach ($RowMutation in @(
            @{ Property='commit'; Value=('e' * 40) },
            @{ Property='runId'; Value='different-run' },
            @{ Property='methodId'; Value='unknown-method' },
            @{ Property='tool'; Value='' },
            @{ Property='toolVersion'; Value='' },
            @{ Property='result'; Value='failed' }
        )) {
            $InvalidRow = $GoodRow.Clone()
            $InvalidRow[$RowMutation.Property] = $RowMutation.Value
            $Report.results = @($InvalidRow)
            $Report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $ReportPath -Encoding utf8
            $RejectedRow = Get-TemplateEvidenceValidation -ReportPath $ReportPath -ExpectedPaths @($Path) -ExpectedCommit $Commit -ContractPath $ContractPath -EvidenceRoot $Root -ExpectedRunId $RunId
            $RejectedRow.Errors -join ' ' | Should -Match 'Missing, mismatched, or failed template evidence'
        }

        $InvalidMetrics = $GoodRow.Clone(); $InvalidMetrics.metrics = @{ unexpected=1 }
        $Report.results = @($InvalidMetrics)
        $Report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $ReportPath -Encoding utf8
        (Get-TemplateEvidenceValidation -ReportPath $ReportPath -ExpectedPaths @($Path) -ExpectedCommit $Commit -ContractPath $ContractPath -EvidenceRoot $Root -ExpectedRunId $RunId).Errors -join ' ' | Should -Match 'metrics do not exactly match'

        $InvalidMetrics = $GoodRow.Clone(); $InvalidMetrics.metrics = @{ syntaxParsePassed=-1; consumerLoadPassed=1; consumerAssertionsPassed=1; consumerAssertionsFailed=0 }
        $Report.results = @($InvalidMetrics)
        $Report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $ReportPath -Encoding utf8
        (Get-TemplateEvidenceValidation -ReportPath $ReportPath -ExpectedPaths @($Path) -ExpectedCommit $Commit -ContractPath $ContractPath -EvidenceRoot $Root -ExpectedRunId $RunId).Errors -join ' ' | Should -Match 'nonnegative integer'

        $UnsafeRawRow = $GoodRow.Clone(); $UnsafeRawRow.rawReport = @{ path='../outside.json'; sha256='0' * 64 }
        $Report.results = @($UnsafeRawRow)
        $Report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $ReportPath -Encoding utf8
        (Get-TemplateEvidenceValidation -ReportPath $ReportPath -ExpectedPaths @($Path) -ExpectedCommit $Commit -ContractPath $ContractPath -EvidenceRoot $Root -ExpectedRunId $RunId).Errors -join ' ' | Should -Match 'Raw report reference is missing or unsafe'

        $UnknownContractPath = Join-Path $Root 'contract-unknown.csv'
        [pscustomobject]@{ path=$Path; method_id='unknown-method'; required_metrics='syntaxParsePassed;consumerLoadPassed;consumerAssertionsPassed;consumerAssertionsFailed' } | Export-Csv -LiteralPath $UnknownContractPath
        $Report.results[0].methodId = 'unknown-method'
        $Raw.methodId = 'unknown-method'
        $Raw | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $RawPath -Encoding utf8
        $Report.results[0].rawReport.sha256 = (Get-FileHash $RawPath -Algorithm SHA256).Hash.ToLowerInvariant()
        $Report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $ReportPath -Encoding utf8
        $UnknownMethodId = Get-TemplateEvidenceValidation -ReportPath $ReportPath -ExpectedPaths @($Path) -ExpectedCommit $Commit -ContractPath $UnknownContractPath -EvidenceRoot $Root -ExpectedRunId $RunId
        $UnknownMethodId.Errors -join ' ' | Should -Match 'unknown verification method'

        $Report.results = @()
        $Report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $ReportPath -Encoding utf8
        $MissingResult = Get-TemplateEvidenceValidation -ReportPath $ReportPath -ExpectedPaths @($Path) -ExpectedCommit $Commit -ContractPath $ContractPath -EvidenceRoot $Root -ExpectedRunId $RunId
        $MissingResult.Errors -join ' ' | Should -Match 'no results|missing'
        Set-Content -LiteralPath $ReportPath -Value '{malformed' -Encoding utf8
        (Get-TemplateEvidenceValidation -ReportPath $ReportPath -ExpectedPaths @($Path) -ExpectedCommit $Commit -ContractPath $ContractPath -EvidenceRoot $Root -ExpectedRunId $RunId).IsValid | Should -BeFalse

        $TestDrivePath = [IO.Path]::GetFullPath($TestDrive).TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
        $RootTarget = Join-Path $TestDrive 'template-evidence-junction-target'
        $RootJunction = Join-Path $TestDrive 'template-evidence-root-junction'
        foreach ($Candidate in @($RootTarget, $RootJunction)) {
            if (-not [IO.Path]::GetFullPath($Candidate).StartsWith($TestDrivePath, [StringComparison]::OrdinalIgnoreCase)) { throw 'Junction fixture path escaped Pester TestDrive.' }
        }
        $null = New-Item -ItemType Directory -Path $RootTarget -Force
        $JunctionContractPath = Join-Path $RootTarget 'contract.csv'
        $JunctionRawPath = Join-Path $RootTarget 'raw.json'
        $JunctionReportPath = Join-Path $RootTarget 'report.json'
        [pscustomobject]@{ path=$Path; method_id='consumer-configuration'; required_metrics='syntaxParsePassed;consumerLoadPassed;consumerAssertionsPassed;consumerAssertionsFailed' } | Export-Csv -LiteralPath $JunctionContractPath
        $JunctionRaw = @{ path=$Path; commit=$Commit; runId=$RunId; methodId='consumer-configuration'; tool='consumer'; toolVersion='1'; result='pass'; metrics=$Metrics }
        $JunctionRaw | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $JunctionRawPath -Encoding utf8
        $JunctionRow = @{ path=$Path; commit=$Commit; runId=$RunId; methodId='consumer-configuration'; tool='consumer'; toolVersion='1'; result='pass'; metrics=$Metrics; rawReport=@{ path='raw.json'; sha256=(Get-FileHash $JunctionRawPath -Algorithm SHA256).Hash.ToLowerInvariant() } }
        @{ schemaVersion=1; status='complete'; commit=$Commit; runId=$RunId; results=@($JunctionRow) } | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $JunctionReportPath -Encoding utf8
        $RootJunctionCreated = $false
        try {
            $null = New-Item -ItemType Junction -Path $RootJunction -Target $RootTarget -ErrorAction Stop
            $RootJunctionCreated = $true
            ((Get-Item -LiteralPath $RootJunction -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) | Should -Not -Be 0
            $ReparseRoot = Get-TemplateEvidenceValidation -ReportPath $JunctionReportPath -ExpectedPaths @($Path) -ExpectedCommit $Commit -ContractPath $JunctionContractPath -EvidenceRoot $RootJunction -ExpectedRunId $RunId
            $ReparseRoot.Errors -join ' ' | Should -Match 'Isolated template evidence root must be a plain directory'
        }
        finally {
            if ($RootJunctionCreated) {
                if (-not [IO.Path]::GetFullPath($RootJunction).StartsWith($TestDrivePath, [StringComparison]::OrdinalIgnoreCase) -or -not [IO.Path]::GetFullPath($RootTarget).StartsWith($TestDrivePath, [StringComparison]::OrdinalIgnoreCase)) { throw 'Refusing to remove a junction whose link or target escaped Pester TestDrive.' }
                Remove-Item -LiteralPath $RootJunction -ErrorAction Stop
                (Test-Path -LiteralPath $RootTarget -PathType Container) | Should -BeTrue
            }
        }

        $RawTarget = Join-Path $Root 'raw-target'
        $RawJunction = Join-Path $Root 'raw-link'
        foreach ($Candidate in @($RawTarget, $RawJunction)) {
            if (-not [IO.Path]::GetFullPath($Candidate).StartsWith($TestDrivePath, [StringComparison]::OrdinalIgnoreCase)) { throw 'Raw-report junction fixture path escaped Pester TestDrive.' }
        }
        $null = New-Item -ItemType Directory -Path $RawTarget -Force
        $RawJunctionFile = Join-Path $RawTarget 'raw.json'
        [IO.File]::WriteAllText($RawJunctionFile, (ConvertTo-Json -InputObject $JunctionRaw -Compress -Depth 8), [Text.UTF8Encoding]::new($false))
        $JunctionRow.rawReport = @{ path='raw-link/raw.json'; sha256=(Get-FileHash -LiteralPath $RawJunctionFile -Algorithm SHA256).Hash.ToLowerInvariant() }
        @{ schemaVersion=1; status='complete'; commit=$Commit; runId=$RunId; results=@($JunctionRow) } | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $JunctionReportPath -Encoding utf8
        $RawJunctionCreated = $false
        try {
            $null = New-Item -ItemType Junction -Path $RawJunction -Target $RawTarget -ErrorAction Stop
            $RawJunctionCreated = $true
            ((Get-Item -LiteralPath $RawJunction -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) | Should -Not -Be 0
            $ReparseRaw = Get-TemplateEvidenceValidation -ReportPath $JunctionReportPath -ExpectedPaths @($Path) -ExpectedCommit $Commit -ContractPath $JunctionContractPath -EvidenceRoot $Root -ExpectedRunId $RunId
            $ReparseRaw.Errors -join ' ' | Should -Match 'Raw report path contains a reparse point'
        }
        finally {
            if ($RawJunctionCreated) {
                if (-not [IO.Path]::GetFullPath($RawJunction).StartsWith($TestDrivePath, [StringComparison]::OrdinalIgnoreCase) -or -not [IO.Path]::GetFullPath($RawTarget).StartsWith($TestDrivePath, [StringComparison]::OrdinalIgnoreCase)) { throw 'Refusing to remove a junction whose link or target escaped Pester TestDrive.' }
                Remove-Item -LiteralPath $RawJunction -ErrorAction Stop
                (Test-Path -LiteralPath $RawTarget -PathType Container) | Should -BeTrue
            }
        }
    }

    It 'rejects malformed Python required-test manifests and report counters at boundary values' {
        $ReportPath = Join-Path $TestDrive 'python-test-boundaries.json'
        $Commit = 'd' * 40
        $Report = @{ schemaVersion=1; commit=$Commit; discovered=@('test_parser.valid'); testsRun=1; failures=0; errors=0; skipped=0; expectedFailures=0; unexpectedSuccesses=0; manifestErrors=@() }
        $WriteReport = { $Report | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $ReportPath -Encoding utf8 }.GetNewClosure()
        Set-Content -LiteralPath $ReportPath -Value '["not-an-object"]' -Encoding utf8
        (Get-PythonTestReportValidation -ReportPath $ReportPath -RequiredTests @('test_parser.valid') -ExpectedCommit $Commit).Errors -join ' ' | Should -Match 'root must be a JSON object'

        $null = & $WriteReport
        (Get-PythonTestReportValidation -ReportPath $ReportPath -RequiredTests @() -ExpectedCommit $Commit).Errors -join ' ' | Should -Match 'Required Python test manifest is empty'
        (Get-PythonTestReportValidation -ReportPath $ReportPath -RequiredTests @('test_parser.valid','test_parser.valid') -ExpectedCommit $Commit).Errors -join ' ' | Should -Match 'duplicated'
        $Report.discovered = @(' ')
        $null = & $WriteReport
        (Get-PythonTestReportValidation -ReportPath $ReportPath -RequiredTests @('test_parser.valid') -ExpectedCommit $Commit).Errors -join ' ' | Should -Match 'missing or invalid'
        $Report.discovered = @('test_parser.valid'); $Report.failures = -1
        $null = & $WriteReport
        (Get-PythonTestReportValidation -ReportPath $ReportPath -RequiredTests @('test_parser.valid') -ExpectedCommit $Commit).Errors -join ' ' | Should -Match 'counter is invalid'
        $Report.failures = 0; $Report.testsRun = 0
        $null = & $WriteReport
        (Get-PythonTestReportValidation -ReportPath $ReportPath -RequiredTests @('test_parser.valid') -ExpectedCommit $Commit).Errors -join ' ' | Should -Match 'counts differ'
        $Report.testsRun = 1; $Report.manifestErrors = @('unregistered parameterized test')
        $null = & $WriteReport
        (Get-PythonTestReportValidation -ReportPath $ReportPath -RequiredTests @('test_parser.valid') -ExpectedCommit $Commit).Errors -join ' ' | Should -Match 'manifest errors'

        $Report.manifestErrors = @()
        $Report.discovered = @('test_parser.extra')
        $null = & $WriteReport
        (Get-PythonTestReportValidation -ReportPath $ReportPath -RequiredTests @('test_parser.valid') -ExpectedCommit $Commit).Errors -join ' ' | Should -Match 'do not match the required manifest'

        $Report.discovered = @('test_parser.valid')
        $Report.manifestErrors = 'not-an-array'
        $null = & $WriteReport
        (Get-PythonTestReportValidation -ReportPath $ReportPath -RequiredTests @('test_parser.valid') -ExpectedCommit $Commit).Errors -join ' ' | Should -Match 'manifest errors are missing or malformed'

        $Report.manifestErrors = @()
        $Report.testsRun = '1'
        $null = & $WriteReport
        $StringCounter = Get-PythonTestReportValidation -ReportPath $ReportPath -RequiredTests @('test_parser.valid') -ExpectedCommit $Commit
        $StringCounter.Errors -join ' ' | Should -Match 'counter is invalid: testsRun'
        $StringCounter.Passed | Should -Be 0

        $Report.testsRun = 1; $Report.failures = '0'
        $null = & $WriteReport
        $InvalidFailureCounter = Get-PythonTestReportValidation -ReportPath $ReportPath -RequiredTests @('test_parser.valid') -ExpectedCommit $Commit
        $InvalidFailureCounter.IsValid | Should -BeFalse
        $InvalidFailureCounter.Failed | Should -Be 0

        $Report.failures = 0; $Report.skipped = '0'
        $null = & $WriteReport
        $InvalidSkippedCounter = Get-PythonTestReportValidation -ReportPath $ReportPath -RequiredTests @('test_parser.valid') -ExpectedCommit $Commit
        $InvalidSkippedCounter.IsValid | Should -BeFalse
        $InvalidSkippedCounter.Skipped | Should -Be 0

        $Report.failures = 0; $Report.commit = 'not-a-commit'
        $null = & $WriteReport
        (Get-PythonTestReportValidation -ReportPath $ReportPath -RequiredTests @('test_parser.valid') -ExpectedCommit $Commit).Errors -join ' ' | Should -Match 'schema or target commit is invalid'
    }

    It 'detects invalid product classifications and JavaScript verification routes in the code inventory' {
        $FixtureRoot = Join-Path $TestDrive 'code-inventory-boundaries'
        $null = New-Item -ItemType Directory -Path (Join-Path $FixtureRoot 'scripts') -Force
        $null = New-Item -ItemType Directory -Path (Join-Path $FixtureRoot 'docs/verification') -Force
        [IO.File]::WriteAllText((Join-Path $FixtureRoot 'scripts/tool.ts'), 'export const tool = 1;')
        [IO.File]::WriteAllText((Join-Path $FixtureRoot 'docs/verification/codeInventory.csv'), "path,kind,coverage_status,language,exclusion_reason,verification_system`r`nscripts/tool.ts,product-code,unknown,JavaScript/TypeScript,,none`r`n")
        & git -C $FixtureRoot init --quiet
        & git -C $FixtureRoot add --all -- .

        $Result = Get-CodeInventoryValidation -RepositoryRoot $FixtureRoot

        $Result.Errors -join ' ' | Should -Match 'unsupported coverage declaration|no compatible verification route'
    }

    It 'reports tracked-file inventory omissions, untracked entries, and category mismatches' {
        $FixtureRoot = Join-Path $TestDrive 'tracked-inventory-boundaries'
        $null = New-Item -ItemType Directory -Path (Join-Path $FixtureRoot 'docs') -Force
        [IO.File]::WriteAllText((Join-Path $FixtureRoot 'README.md'), 'tracked')
        $Inventory = "path,category,assigned_check,verification_status`r`nREADME.md,JSON,UTF-8 and links,assigned`r`nmissing.md,Markdown / policy / documentation,reference check,assigned`r`n"
        [IO.File]::WriteAllText((Join-Path $FixtureRoot 'docs/trackedFileInventory.csv'), $Inventory)
        & git -C $FixtureRoot init --quiet
        & git -C $FixtureRoot add --all -- .

        $Result = Get-TrackedFileInventoryValidation -RepositoryRoot $FixtureRoot

        $Result.IsValid | Should -BeFalse
        $Result.Errors -join ' ' | Should -Match 'category is inconsistent|missing from inventory|not tracked'
    }

    It 'validates every supported product language and rejects unsupported declarations' {
        $Root = Join-Path $TestDrive 'language-inventory-matrix'
        $null = New-Item -ItemType Directory -Path (Join-Path $Root 'scripts') -Force
        $null = New-Item -ItemType Directory -Path (Join-Path $Root 'docs/verification') -Force
        $Definitions = @(
            @{ Ext = '.ps1'; Language = 'PowerShell' }, @{ Ext = '.psm1'; Language = 'PowerShell' },
            @{ Ext = '.psd1'; Language = 'PowerShell' }, @{ Ext = '.py'; Language = 'Python' },
            @{ Ext = '.js'; Language = 'JavaScript/TypeScript' }, @{ Ext = '.jsx'; Language = 'JavaScript/TypeScript' },
            @{ Ext = '.mjs'; Language = 'JavaScript/TypeScript' }, @{ Ext = '.cjs'; Language = 'JavaScript/TypeScript' },
            @{ Ext = '.ts'; Language = 'JavaScript/TypeScript' }, @{ Ext = '.tsx'; Language = 'JavaScript/TypeScript' },
            @{ Ext = '.mts'; Language = 'JavaScript/TypeScript' }, @{ Ext = '.cts'; Language = 'JavaScript/TypeScript' },
            @{ Ext = '.c'; Language = 'C/C++' }, @{ Ext = '.cc'; Language = 'C/C++' },
            @{ Ext = '.cpp'; Language = 'C/C++' }, @{ Ext = '.h'; Language = 'C/C++' },
            @{ Ext = '.hpp'; Language = 'C/C++' }, @{ Ext = '.cs'; Language = 'C#' },
            @{ Ext = '.java'; Language = 'Java' }, @{ Ext = '.kt'; Language = 'Kotlin' },
            @{ Ext = '.rs'; Language = 'Rust' }, @{ Ext = '.go'; Language = 'Go' },
            @{ Ext = '.lua'; Language = 'Lua' }, @{ Ext = '.sh'; Language = 'Shell' },
            @{ Ext = '.bash'; Language = 'Shell' }, @{ Ext = '.unknown'; Language = 'Unknown' }
        )
        $Rows = foreach ($index in 0..($Definitions.Count - 1)) {
            $definition = $Definitions[$index]
            $path = "scripts/lang-$index$($definition.Ext)"
            [IO.File]::WriteAllText((Join-Path $Root $path), 'fixture')
            [pscustomobject]@{ path=$path; kind='product-code'; coverage_status='pending'; language=$definition.Language; exclusion_reason=''; verification_system=if ($definition.Language -eq 'JavaScript/TypeScript') { 'jest with coverage' } else { 'language test and coverage' } }
        }
        $Rows | Export-Csv -LiteralPath (Join-Path $Root 'docs/verification/codeInventory.csv') -NoTypeInformation
        & git -C $Root init --quiet
        & git -C $Root add --all -- .

        $Result = Get-CodeInventoryValidation -RepositoryRoot $Root

        $Result.IsValid | Should -BeTrue -Because ($Result.Errors -join '; ')
        $Result.ProductCodeCount | Should -Be $Definitions.Count
        $Rows[-1].kind = 'other'
        $Rows | Export-Csv -LiteralPath (Join-Path $Root 'docs/verification/codeInventory.csv') -NoTypeInformation
        & git -C $Root add -- docs/verification/codeInventory.csv
        (Get-CodeInventoryValidation -RepositoryRoot $Root).Errors -join ' ' | Should -Match 'unsupported kind'
    }

    It 'rejects incomplete code classifications and language declarations that disagree with the file extension' {
        $Root = Join-Path $TestDrive 'code-inventory-invalid-classifications'
        $null = New-Item -ItemType Directory -Path (Join-Path $Root 'scripts') -Force
        $null = New-Item -ItemType Directory -Path (Join-Path $Root 'docs/verification') -Force
        [IO.File]::WriteAllText((Join-Path $Root 'scripts/incomplete.ps1'), 'Write-Output 1')
        [IO.File]::WriteAllText((Join-Path $Root 'scripts/wrong-language.py'), 'print(1)')
        $Inventory = "path,kind,coverage_status,language,exclusion_reason,verification_system`r`nscripts/incomplete.ps1,product-code,pending,PowerShell,,`r`nscripts/wrong-language.py,product-code,pending,PowerShell,,Pester`r`n"
        [IO.File]::WriteAllText((Join-Path $Root 'docs/verification/codeInventory.csv'), $Inventory)
        & git -C $Root init --quiet
        & git -C $Root add --all -- .

        $Result = Get-CodeInventoryValidation -RepositoryRoot $Root

        $Result.IsValid | Should -BeFalse
        $Result.Errors -join ' ' | Should -Match 'language does not match|incomplete classification'
    }

    It 'registers executable JavaScript module templates by their relative paths' {
        $Root = Join-Path $TestDrive 'javascript-module-templates'
        $null = New-Item -ItemType Directory -Path (Join-Path $Root 'templates/config') -Force
        $null = New-Item -ItemType Directory -Path (Join-Path $Root 'docs/verification') -Force
        foreach ($name in @('eslint.config.mjs', 'jest.config.cjs')) {
            [IO.File]::WriteAllText((Join-Path $Root "templates/config/$name"), 'export default {};')
        }
        $Inventory = "path,kind,coverage_status,language,exclusion_reason,verification_system`r`ntemplates/config/eslint.config.mjs,executable-template,pending,JavaScript/TypeScript,,node consumer`r`ntemplates/config/jest.config.cjs,executable-template,pending,JavaScript/TypeScript,,node consumer`r`n"
        [IO.File]::WriteAllText((Join-Path $Root 'docs/verification/codeInventory.csv'), $Inventory)
        & git -C $Root init --quiet
        & git -C $Root add --all -- .

        $Result = Get-CodeInventoryValidation -RepositoryRoot $Root

        $Result.IsValid | Should -BeTrue -Because ($Result.Errors -join '; ')
        $Result.TemplateCodeCount | Should -Be 2
    }

    It 'accepts documented JavaScript aliases and PowerShell data template classification' {
        $Root = Join-Path $TestDrive 'code-inventory-language-aliases'
        $null = New-Item -ItemType Directory -Path (Join-Path $Root 'docs/verification') -Force
        $null = New-Item -ItemType Directory -Path (Join-Path $Root 'templates') -Force
        [IO.File]::WriteAllText((Join-Path $Root 'templates/module.cjs'), 'module.exports = 1')
        [IO.File]::WriteAllText((Join-Path $Root 'templates/settings.psd1'), '@{ Name = ''example'' }')
        $Inventory = "path,kind,coverage_status,language,exclusion_reason,verification_system`r`ntemplates/module.cjs,configuration-template,pending,JavaScript,,Node consumer`r`ntemplates/settings.psd1,configuration-template,pending,PowerShell data,,PowerShell data parser`r`n"
        [IO.File]::WriteAllText((Join-Path $Root 'docs/verification/codeInventory.csv'), $Inventory)
        & git -C $Root init --quiet
        & git -C $Root add --all -- .

        $Result = Get-CodeInventoryValidation -RepositoryRoot $Root

        $Result.IsValid | Should -BeTrue -Because ($Result.Errors -join '; ')
        $Result.TemplateCodeCount | Should -Be 2
    }

    It 'rejects malformed code inventories and overflow coverage counters' {
        $Root = Join-Path $TestDrive 'malformed-inventory'
        $null = New-Item -ItemType Directory -Path (Join-Path $Root 'docs/verification') -Force
        [IO.File]::WriteAllText((Join-Path $Root 'docs/verification/codeInventory.csv'), "path,kind,coverage_status,language,exclusion_reason,verification_system`n")
        (Get-CodeInventoryValidation -RepositoryRoot $Root).Errors -join ' ' | Should -Match 'malformed'

        $MalformedCsvRoot = Join-Path $TestDrive 'malformed-code-inventory-csv'
        $null = New-Item -ItemType Directory -Path (Join-Path $MalformedCsvRoot 'docs/verification') -Force
        $null = New-Item -ItemType Directory -Path (Join-Path $MalformedCsvRoot 'scripts') -Force
        [IO.File]::WriteAllText((Join-Path $MalformedCsvRoot 'scripts/source.ps1'), 'Write-Output 1')
        [IO.File]::WriteAllText((Join-Path $MalformedCsvRoot 'docs/verification/codeInventory.csv'), "path,path,kind,coverage_status,language,exclusion_reason,verification_system`r`nscripts/source.ps1,scripts/source.ps1,product-code,pending,PowerShell,,Pester`r`n")
        & git -C $MalformedCsvRoot init --quiet
        & git -C $MalformedCsvRoot add --all -- .
        $MalformedCsv = Get-CodeInventoryValidation -RepositoryRoot $MalformedCsvRoot
        $MalformedCsv.IsValid | Should -BeFalse
        $MalformedCsv.Errors -join ' ' | Should -Match 'malformed|duplicate'

        $MismatchRoot = Join-Path $TestDrive 'code-inventory-path-mismatches'
        $null = New-Item -ItemType Directory -Path (Join-Path $MismatchRoot 'docs/verification') -Force
        $null = New-Item -ItemType Directory -Path (Join-Path $MismatchRoot 'scripts') -Force
        $null = New-Item -ItemType Directory -Path (Join-Path $MismatchRoot 'templates') -Force
        [IO.File]::WriteAllText((Join-Path $MismatchRoot 'scripts/tracked.ps1'), 'Write-Output 1')
        [IO.File]::WriteAllText((Join-Path $MismatchRoot 'templates/tracked.ps1'), 'Write-Output 1')
        $MismatchInventory = "path,kind,coverage_status,language,exclusion_reason,verification_system`r`nscripts/missing.ps1,product-code,pending,PowerShell,,Pester`r`ntemplates/missing.ps1,executable-template,pending,PowerShell,,Pester`r`n"
        [IO.File]::WriteAllText((Join-Path $MismatchRoot 'docs/verification/codeInventory.csv'), $MismatchInventory)
        & git -C $MismatchRoot init --quiet
        & git -C $MismatchRoot add --all -- .
        $Mismatches = Get-CodeInventoryValidation -RepositoryRoot $MismatchRoot
        $Mismatches.IsValid | Should -BeFalse
        $Mismatches.Errors -join ' ' | Should -Match 'Product code is absent from inventory|Inventory product code is not tracked|Executable or configuration template is absent from inventory|Inventory template is not tracked'

        $CoveragePath = Join-Path $TestDrive 'rooted-overflow-coverage.xml'
        $Rooted = New-CoverageFixture -Package 'scripts' -File ([IO.Path]::GetFullPath((Join-Path $TestDrive 'scripts/StateStore.psm1')))
        $Rooted = $Rooted.Replace("missed='0' covered='5'", "missed='0' covered='9223372036854775808'")
        [IO.File]::WriteAllText($CoveragePath, $Rooted)
        $Overflow = Get-CoverageReportValidation -ReportPath $CoveragePath -ExpectedFiles @('scripts/StateStore.psm1') -RepositoryRoot $TestDrive
        $Overflow.Errors -join ' ' | Should -Match 'exceeds the supported counter range'
    }
    It 'rejects non-scalar and incorrectly typed template evidence identities' {
        $Root = Join-Path $TestDrive 'typed-evidence'
        $null = New-Item -ItemType Directory -Path $Root
        $Commit = 'a' * 40; $RunId = 'run-1'; $Path = 'templates/config'
        $ContractPath = Join-Path $Root 'contract.csv'; $ReportPath = Join-Path $Root 'report.json'; $RawPath = Join-Path $Root 'raw.json'
        [pscustomobject]@{ path=$Path; method_id='consumer-configuration'; required_metrics='syntaxParsePassed;consumerLoadPassed;consumerAssertionsPassed;consumerAssertionsFailed' } | Export-Csv -LiteralPath $ContractPath
        $Metrics = @{ syntaxParsePassed=1; consumerLoadPassed=1; consumerAssertionsPassed=1; consumerAssertionsFailed=0 }
        $GoodRaw = @{ path=$Path; commit=$Commit; runId=$RunId; methodId='consumer-configuration'; tool='tool'; toolVersion='1'; result='pass'; metrics=$Metrics }
        $GoodRow = $GoodRaw.Clone(); $GoodRow.rawReport = @{ path='raw.json'; sha256='' }
        $GoodReport = @{ schemaVersion=1; status='complete'; commit=$Commit; runId=$RunId; results=@($GoodRow) }
        foreach ($Level in @('root', 'row', 'raw', 'reference', 'metric', 'results')) {
            $Fields = switch ($Level) {
                'root' { @('status','commit','runId','schemaVersion') }
                'row' { @('path','commit','runId','methodId','tool','toolVersion','result') }
                'raw' { @('path','commit','runId','methodId','tool','toolVersion','result') }
                'reference' { @('path','sha256') }
                'metric' { @('syntaxParsePassed') }
                'results' { @('results') }
            }
            foreach ($Field in $Fields) {
                foreach ($Kind in @('null','true','false','emptyArray','singleArray','number')) {
                    $Raw = $GoodRaw.Clone(); $Row = $GoodRow.Clone(); $Row.rawReport = $GoodRow.rawReport.Clone(); $Row.metrics = $Metrics.Clone()
                    $Report = $GoodReport.Clone(); $Report.results = @($Row)
                    $Target = switch ($Level) { 'root' { $Report } 'row' { $Row } 'raw' { $Raw } 'reference' { $Row.rawReport } 'metric' { $Row.metrics } 'results' { $Report } }
                    $Original = $Target[$Field]
                    $Value = switch ($Kind) { 'null' { $null } 'true' { $true } 'false' { $false } 'emptyArray' { ,@() } 'singleArray' { ,([object[]]::new(1)) } 'number' { 42 } }
                    if ($Kind -eq 'singleArray') { $Value[0] = $Original }
                    $Target[$Field] = $Value
                    $Raw | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $RawPath -Encoding utf8
                    if ($Level -ne 'reference' -or $Field -ne 'sha256') { $Row.rawReport.sha256 = (Get-FileHash $RawPath -Algorithm SHA256).Hash.ToLowerInvariant() }
                    $Report | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $ReportPath -Encoding utf8
                    if ($Level -eq 'results' -and $Kind -eq 'singleArray') {
                        $Serialized = Get-Content -LiteralPath $ReportPath -Raw | ConvertFrom-Json -AsHashtable
                        $Serialized.results[0] -is [System.Collections.IList] | Should -BeTrue -Because 'the fixture must contain a nested results array'
                    }
                    $Result = Get-TemplateEvidenceValidation -ReportPath $ReportPath -ExpectedPaths @($Path) -ExpectedCommit $Commit -ContractPath $ContractPath -EvidenceRoot $Root -ExpectedRunId $RunId
                    $Result.IsValid | Should -BeFalse -Because "$Level.$Field must reject $Kind"
                }
            }
        }
    }

    It 'rejects Python coverage version and counters with incorrect JSON types' {
        $Path = Join-Path $TestDrive 'coverage-types.json'
        $Summary = @{ num_statements=2; covered_lines=2; missing_lines=0; num_branches=2; covered_branches=2; missing_branches=0 }
        foreach ($Level in @('version','file','total')) {
            $Fields = if ($Level -eq 'version') { @('version') } else { @($Summary.Keys) }
            foreach ($Field in $Fields) {
                foreach ($Kind in @('null','true','false','emptyArray','singleArray','string')) {
                    $FileSummary = $Summary.Clone(); $Totals = $Summary.Clone(); $Meta = @{ version='7.18.0' }
                    $Report = @{ meta=$Meta; files=@{ 'scripts/ParseFormats.py'=@{ summary=$FileSummary } }; totals=$Totals }
                    $Target = switch ($Level) { 'version' { $Meta } 'file' { $FileSummary } 'total' { $Totals } }
                    $Original = $Target[$Field]
                    $Value = switch ($Kind) { 'null' { $null } 'true' { $true } 'false' { $false } 'emptyArray' { ,@() } 'singleArray' { ,@($Original) } 'string' { if ($Level -eq 'version') { 42 } else { [string]$Original } } }
                    $Target[$Field] = $Value
                    $Report | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $Path -Encoding utf8
                    $Result = Get-PythonCoverageReportValidation -ReportPath $Path -ExpectedFiles @('scripts/ParseFormats.py') -RepositoryRoot $TestDrive -RequiredVersion '7.18.0'
                    $Result.IsValid | Should -BeFalse -Because "$Level.$Field must reject $Kind"
                }
            }
        }
    }

}
