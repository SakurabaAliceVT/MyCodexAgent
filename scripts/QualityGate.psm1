Set-StrictMode -Version Latest

function Get-PesterReportValidation {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ReportPath,
        [Parameter(Mandatory)][string]$RequiredTestsPath,
        [Parameter()][string]$RepositoryRoot
    )

    $Errors = [Collections.Generic.List[string]]::new()
    if (-not (Test-Path -LiteralPath $ReportPath -PathType Leaf) -or -not (Test-Path -LiteralPath $RequiredTestsPath -PathType Leaf)) {
        return [pscustomobject]@{ IsValid = $false; Errors = @('Test result or required-test manifest is missing.'); Total = 0; Executed = 0 }
    }
    try {
        [xml]$Report = [IO.File]::ReadAllText($ReportPath)
        $Root = $Report.SelectSingleNode('/test-results')
        if ($null -eq $Root) { throw 'NUnit root element is missing.' }
        $DeclaredTotalText = $Root.GetAttribute('total')
        if ($DeclaredTotalText -notmatch '^(0|[1-9][0-9]*)$') { throw 'NUnit total is missing or invalid.' }
        $DeclaredTotal = [int]$DeclaredTotalText
        $TestCases = @($Report.SelectNodes('/test-results//test-case'))
        if ($RepositoryRoot) {
            $FullRoot = [IO.Path]::GetFullPath($RepositoryRoot).TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
            $FullManifest = [IO.Path]::GetFullPath($RequiredTestsPath)
            if (-not $FullManifest.StartsWith($FullRoot, [StringComparison]::OrdinalIgnoreCase)) { throw 'Required-test manifest is outside the repository.' }
            $ManifestRelativePath = [IO.Path]::GetRelativePath($FullRoot, $FullManifest).Replace('\', '/')
            $null = & git -C $RepositoryRoot ls-files --error-unmatch -- $ManifestRelativePath 2>$null
            if ($LASTEXITCODE -ne 0) { throw 'Required-test manifest is not Git tracked.' }
        }
        $Names = @($TestCases | ForEach-Object { $_.GetAttribute('name') })
        $ManifestText = [IO.File]::ReadAllText($RequiredTestsPath, [Text.UTF8Encoding]::new($false, $true))
        $ManifestLines = @($ManifestText -split "`r?`n")
        $RequiredNames = [Collections.Generic.List[string]]::new()
        foreach ($Line in $ManifestLines) {
            if ($Line.Length -eq 0 -or $Line.StartsWith('#', [StringComparison]::Ordinal)) { continue }
            if ($Line -ne $Line.Trim() -or $Line.Contains("`t")) { $Errors.Add('Required-test manifest contains a malformed identifier.'); continue }
            $RequiredNames.Add($Line)
        }
        if ($RequiredNames.Count -eq 0) { $Errors.Add('Required-test manifest is empty.') }
        $RequiredSet = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        foreach ($Name in $RequiredNames) { if (-not $RequiredSet.Add($Name)) { $Errors.Add('Required-test manifest contains duplicate identifiers.') } }
        if ($DeclaredTotal -le 0 -or $TestCases.Count -ne $DeclaredTotal) { $Errors.Add('Test case count is zero or does not match the report total.') }
        foreach ($Attribute in @('errors', 'failures', 'not-run', 'inconclusive', 'ignored', 'skipped', 'invalid')) {
            $Value = $Root.GetAttribute($Attribute)
            if ($Value -notmatch '^(0|[1-9][0-9]*)$') { $Errors.Add("Test report counter $Attribute is missing or invalid."); continue }
            if ([int]$Value -ne 0) { $Errors.Add("Test report contains $Attribute cases.") }
        }
        if (@($Names | Where-Object { [string]::IsNullOrWhiteSpace($_) }).Count -gt 0) { $Errors.Add('Test result contains a case without an identifier.') }
        $NameSet = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        foreach ($Name in $Names) { if (-not [string]::IsNullOrWhiteSpace($Name) -and -not $NameSet.Add($Name)) { $Errors.Add('Test result contains duplicate test names.') } }
        $Missing = @($RequiredNames | Where-Object { -not $NameSet.Contains($_) })
        $Unexpected = @($Names | Where-Object { -not $RequiredSet.Contains($_) })
        if ($Missing.Count -gt 0) { $Errors.Add("Required tests are missing: $($Missing -join ', ')") }
        if ($Unexpected.Count -gt 0) { $Errors.Add("Unregistered tests are present: $($Unexpected -join ', ')") }
        foreach ($Case in $TestCases) {
            if ($Case.GetAttribute('executed') -ne 'True' -or $Case.GetAttribute('success') -ne 'True' -or $Case.GetAttribute('result') -ne 'Success') {
                $Errors.Add("Test did not complete successfully: $($Case.GetAttribute('name'))")
            }
        }
        return [pscustomobject]@{ IsValid = ($Errors.Count -eq 0); Errors = @($Errors); Total = $TestCases.Count; Executed = @($TestCases | Where-Object { $_.GetAttribute('executed') -eq 'True' }).Count }
    }
    catch {
        return [pscustomobject]@{ IsValid = $false; Errors = @("Test result is malformed: $($_.Exception.Message)"); Total = 0; Executed = 0 }
    }
}

function Get-CoverageReportValidation {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ReportPath,
        [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$ExpectedFiles,
        [Parameter(Mandatory)][string]$RepositoryRoot
    )

    $Errors = [Collections.Generic.List[string]]::new()
    $Metrics = [Collections.Generic.List[object]]::new()
    if (-not (Test-Path -LiteralPath $ReportPath -PathType Leaf) -or $ExpectedFiles.Count -eq 0) {
        return [pscustomobject]@{ IsValid = $false; Errors = @('Coverage report is missing or expected target set is empty.'); Metrics = @() }
    }
    try {
        $Settings = [Xml.XmlReaderSettings]::new()
        $Settings.DtdProcessing = [Xml.DtdProcessing]::Ignore
        $Settings.XmlResolver = $null
        $Reader = [Xml.XmlReader]::Create($ReportPath, $Settings)
        $Report = [Xml.XmlDocument]::new()
        $Report.XmlResolver = $null
        $Report.Load($Reader)
        $Reader.Dispose()
        if ($Report.DocumentElement.LocalName -ne 'report') { throw 'Coverage XML root element is missing.' }
        $RootPath = [IO.Path]::GetFullPath($RepositoryRoot).TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
        $ExpectedPaths = @($ExpectedFiles | ForEach-Object {
                $Full = [IO.Path]::GetFullPath((Join-Path $RepositoryRoot $_))
                if (-not $Full.StartsWith($RootPath, [StringComparison]::OrdinalIgnoreCase)) { throw "Expected coverage target escapes repository: $_" }
                [IO.Path]::GetRelativePath($RootPath, $Full).Replace('\', '/')
            })
        if (@($ExpectedPaths | Sort-Object -Unique).Count -ne $ExpectedPaths.Count) { $Errors.Add('Expected coverage target set contains duplicate paths.') }
        $Classes = @($Report.SelectNodes('/report/package/class'))
        if ($Classes.Count -eq 0) { $Errors.Add('Coverage report contains no source files.') }
        $ActualPaths = [Collections.Generic.List[string]]::new()
        $Aggregates = @{}
        foreach ($Type in @('INSTRUCTION', 'LINE', 'METHOD')) { $Aggregates[$Type] = [long[]]@(0, 0) }
        foreach ($Class in $Classes) {
            $Source = $Class.GetAttribute('sourcefilename')
            $Package = $Class.ParentNode.GetAttribute('name')
            if ([string]::IsNullOrWhiteSpace($Source) -or [string]::IsNullOrWhiteSpace($Package)) {
                $Errors.Add('Coverage source path or package is missing.')
                continue
            }
            $Relative = if ([IO.Path]::IsPathRooted($Source)) {
                $FullSource = [IO.Path]::GetFullPath($Source)
                if (-not $FullSource.StartsWith($RootPath, [StringComparison]::OrdinalIgnoreCase)) { $Errors.Add("Coverage source escapes repository: $Source"); continue }
                [IO.Path]::GetRelativePath($RootPath, $FullSource).Replace('\', '/')
            }
            else {
                $Combined = [IO.Path]::GetFullPath((Join-Path $RepositoryRoot (Join-Path ($Package.Replace('/', [IO.Path]::DirectorySeparatorChar)) $Source)))
                if (-not $Combined.StartsWith($RootPath, [StringComparison]::OrdinalIgnoreCase)) { $Errors.Add("Coverage source escapes repository: $Source"); continue }
                [IO.Path]::GetRelativePath($RootPath, $Combined).Replace('\', '/')
            }
            $ActualPaths.Add($Relative)
            $Name = $Relative
            $Methods = @($Class.SelectNodes('./method'))
            if ($Methods.Count -eq 0) { $Errors.Add("Coverage source has no method entries: $Name") }
            $ClassTotals = @{}
            foreach ($Type in @('INSTRUCTION', 'LINE', 'METHOD')) {
                $MethodMissed = [long]0
                $MethodCovered = [long]0
                foreach ($Method in $Methods) {
                    $Counters = @($Method.SelectNodes("./counter[@type='$Type']"))
                    if ($Counters.Count -ne 1) { $Errors.Add("Coverage metric $Type must occur exactly once for each method in $Name."); continue }
                    $Counter = $Counters[0]
                    $MissedText = $Counter.GetAttribute('missed')
                    $CoveredText = $Counter.GetAttribute('covered')
                    if ($MissedText -notmatch '^(0|[1-9][0-9]*)$' -or $CoveredText -notmatch '^(0|[1-9][0-9]*)$') { $Errors.Add("Coverage metric $Type has a missing, negative, or invalid counter for $Name."); continue }
                    try { $MethodMissed += [long]::Parse($MissedText, [Globalization.CultureInfo]::InvariantCulture); $MethodCovered += [long]::Parse($CoveredText, [Globalization.CultureInfo]::InvariantCulture) }
                    catch { $Errors.Add("Coverage metric $Type exceeds the supported counter range for $Name.") }
                }
                $ClassCounters = @($Class.SelectNodes("./counter[@type='$Type']"))
                if ($ClassCounters.Count -ne 1) { $Errors.Add("Coverage metric $Type must have exactly one class aggregate for $Name.") }
                elseif ($ClassCounters[0].GetAttribute('missed') -cne [string]$MethodMissed -or $ClassCounters[0].GetAttribute('covered') -cne [string]$MethodCovered) { $Errors.Add("Coverage metric $Type class aggregate is inconsistent for $Name.") }
                $Missed = $MethodMissed
                $Covered = $MethodCovered
                $Total = $Missed + $Covered
                if ($Total -eq 0) { $Errors.Add("Coverage metric $Type has no measurable items for $Name.") }
                if ($Missed -ne 0) { $Errors.Add("Coverage metric $Type has $Missed missed items for $Name.") }
                $Metrics.Add([pscustomobject]@{ File = $Name; Metric = $Type; Covered = $Covered; Total = $Total; Percent = if ($Total -gt 0) { 100.0 * $Covered / $Total } else { 0.0 } })
                $ClassTotals[$Type] = @($Missed, $Covered)
                $Aggregates[$Type][0] += $Missed
                $Aggregates[$Type][1] += $Covered
            }
        }
        if (@($ActualPaths | Sort-Object -Unique).Count -ne $ActualPaths.Count) { $Errors.Add('Coverage report contains duplicate normalized source paths.') }
        foreach ($Path in $ExpectedPaths) { if ($Path -notin $ActualPaths) { $Errors.Add("Coverage target is absent from report: $Path") } }
        foreach ($Path in $ActualPaths) { if ($Path -notin $ExpectedPaths) { $Errors.Add("Coverage report contains an unregistered source file: $Path") } }
        foreach ($Type in @('INSTRUCTION', 'LINE', 'METHOD')) {
            $Counters = @($Report.SelectNodes("/report/counter[@type='$Type']"))
            if ($Counters.Count -ne 1) { $Errors.Add("Coverage report must have exactly one $Type total counter."); continue }
            if ($Counters[0].GetAttribute('missed') -cne [string]$Aggregates[$Type][0] -or $Counters[0].GetAttribute('covered') -cne [string]$Aggregates[$Type][1]) { $Errors.Add("Coverage report $Type total is inconsistent with source files.") }
        }
        return [pscustomobject]@{ IsValid = ($Errors.Count -eq 0); Errors = @($Errors); Metrics = @($Metrics) }
    }
    catch {
        return [pscustomobject]@{ IsValid = $false; Errors = @("Coverage report is malformed: $($_.Exception.Message)"); Metrics = @() }
    }
}

function Get-PythonCoverageReportValidation {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ReportPath,
        [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$ExpectedFiles,
        [Parameter(Mandatory)][string]$RepositoryRoot,
        [Parameter(Mandatory)][string]$RequiredVersion
    )

    $Errors = [Collections.Generic.List[string]]::new()
    $Metrics = [Collections.Generic.List[object]]::new()
    if (-not (Test-Path -LiteralPath $ReportPath -PathType Leaf) -or $ExpectedFiles.Count -eq 0) {
        return [pscustomobject]@{ IsValid = $false; Errors = @('Python coverage report is missing or expected target set is empty.'); Metrics = @() }
    }
    try {
        $Report = Get-Content -LiteralPath $ReportPath -Raw -Encoding utf8 | ConvertFrom-Json -AsHashtable -ErrorAction Stop
        if ($Report -isnot [Collections.IDictionary] -or $Report.meta -isnot [Collections.IDictionary] -or $Report.files -isnot [Collections.IDictionary] -or $Report.totals -isnot [Collections.IDictionary]) {
            throw 'Python coverage JSON is missing required meta, files, or totals objects.'
        }
        if ($Report.meta.version -isnot [string] -or $Report.meta.version -cne $RequiredVersion) { throw "Python coverage version must be $RequiredVersion." }

        $RootPath = [IO.Path]::GetFullPath($RepositoryRoot).TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
        $ExpectedPaths = @($ExpectedFiles | ForEach-Object {
                $FullPath = [IO.Path]::GetFullPath((Join-Path $RepositoryRoot $_))
                if (-not $FullPath.StartsWith($RootPath, [StringComparison]::OrdinalIgnoreCase)) { throw "Expected Python coverage target escapes repository: $_" }
                [IO.Path]::GetRelativePath($RootPath, $FullPath).Replace('\', '/')
            })
        if (@($ExpectedPaths | Sort-Object -Unique).Count -ne $ExpectedPaths.Count) { $Errors.Add('Python coverage expected paths contain duplicates.') }
        $ActualPaths = [Collections.Generic.List[string]]::new()
        foreach ($Key in $Report.files.Keys) {
            $FullPath = [IO.Path]::GetFullPath((Join-Path $RootPath ([string]$Key)))
            if (-not $FullPath.StartsWith($RootPath, [StringComparison]::OrdinalIgnoreCase)) { $Errors.Add("Python coverage path escapes repository: $Key"); continue }
            $RelativePath = [IO.Path]::GetRelativePath($RootPath, $FullPath).Replace('\', '/')
            $ActualPaths.Add($RelativePath)
            if ($Report.files[$Key] -isnot [Collections.IDictionary] -or $Report.files[$Key].summary -isnot [Collections.IDictionary]) {
                $Errors.Add("Python coverage source summary is missing: $RelativePath")
                continue
            }
            $Summary = $Report.files[$Key].summary
            $Values = @{}
            foreach ($Name in @('num_statements', 'covered_lines', 'missing_lines', 'num_branches', 'covered_branches', 'missing_branches')) {
                $RawValue = $Summary[$Name]
                if (($RawValue -isnot [int] -and $RawValue -isnot [long]) -or [string]$RawValue -notmatch '^(0|[1-9][0-9]*)$') {
                    $Errors.Add("Python coverage counter $Name is missing or invalid for $RelativePath.")
                    continue
                }
                $Values[$Name] = [long]$RawValue
            }
            if ($Values.Count -ne 6) { continue }
            if ($Values.num_statements -ne ($Values.covered_lines + $Values.missing_lines)) { $Errors.Add("Python statement totals are inconsistent for $RelativePath.") }
            if ($Values.num_branches -ne ($Values.covered_branches + $Values.missing_branches)) { $Errors.Add("Python branch totals are inconsistent for $RelativePath.") }
            foreach ($Pair in @(@('statements', 'covered_lines', 'num_statements', 'missing_lines'), @('branches', 'covered_branches', 'num_branches', 'missing_branches'))) {
                $Kind = $Pair[0]; $Covered = $Values[$Pair[1]]; $Total = $Values[$Pair[2]]; $Missed = $Values[$Pair[3]]
                if ($Total -le 0) { $Errors.Add("Python $Kind coverage has no measurable items for $RelativePath.") }
                if ($Missed -ne 0) { $Errors.Add("Python $Kind coverage has $Missed missed items for $RelativePath.") }
                $Metrics.Add([pscustomobject]@{ File = $RelativePath; Metric = $Kind; Covered = $Covered; Total = $Total; Percent = if ($Total -gt 0) { 100.0 * $Covered / $Total } else { 0.0 } })
            }
        }
        if (@($ActualPaths | Sort-Object -Unique).Count -ne $ActualPaths.Count) { $Errors.Add('Python coverage contains duplicate normalized source paths.') }
        foreach ($Path in $ExpectedPaths) { if ($Path -notin $ActualPaths) { $Errors.Add("Python coverage target is absent from report: $Path") } }
        foreach ($Path in $ActualPaths) { if ($Path -notin $ExpectedPaths) { $Errors.Add("Python coverage contains an unregistered source file: $Path") } }
        foreach ($Name in @('num_statements', 'covered_lines', 'missing_lines', 'num_branches', 'covered_branches', 'missing_branches')) {
            $RawValue = $Report.totals[$Name]
            if (($RawValue -isnot [int] -and $RawValue -isnot [long]) -or [string]$RawValue -notmatch '^(0|[1-9][0-9]*)$') { $Errors.Add("Python aggregate coverage counter $Name is missing or invalid."); continue }
            $FileSum = [long]0
            foreach ($Source in $Report.files.Values) { if ($Source.summary -and $null -ne $Source.summary[$Name]) { $FileSum += [long]$Source.summary[$Name] } }
            if ([long]$RawValue -ne $FileSum) { $Errors.Add("Python aggregate coverage counter $Name is inconsistent with file reports.") }
        }
        return [pscustomobject]@{ IsValid = ($Errors.Count -eq 0); Errors = @($Errors); Metrics = @($Metrics) }
    }
    catch {
        return [pscustomobject]@{ IsValid = $false; Errors = @("Python coverage report is malformed: $($_.Exception.Message)"); Metrics = @($Metrics) }
    }
}

function Get-CodeInventoryValidation {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$RepositoryRoot)

    $Errors = [Collections.Generic.List[string]]::new()
    $InventoryPath = Join-Path $RepositoryRoot 'docs/verification/codeInventory.csv'
    if (-not (Test-Path -LiteralPath $InventoryPath -PathType Leaf)) {
        return [pscustomobject]@{ IsValid = $false; IsCoverageComplete = $false; Errors = @('Code inventory is missing.'); ProductCodeCount = 0; TemplateCodeCount = 0 }
    }
    try {
        $Rows = @(Import-Csv -LiteralPath $InventoryPath -ErrorAction Stop)
        $Tracked = @(((@(& git -C $RepositoryRoot ls-files -z) -join '') -split "`0") | Where-Object { $_ })
        if ($LASTEXITCODE -ne 0 -or $Tracked.Count -eq 0) { throw 'Git could not enumerate tracked code inventory candidates.' }
        $SourceExtensions = @('.ps1', '.psm1', '.psd1', '.py', '.js', '.jsx', '.mjs', '.cjs', '.ts', '.tsx', '.mts', '.cts', '.c', '.cc', '.cpp', '.h', '.hpp', '.cs', '.java', '.kt', '.rs', '.go', '.lua', '.sh', '.bash', '.rb', '.php', '.swift', '.m', '.ex', '.exs', '.pl')
        $ProductFiles = @($Tracked | Where-Object {
                $Path = $_.Replace('\', '/')
                $Extension = [IO.Path]::GetExtension($Path).ToLowerInvariant()
                $IsScriptRoot = $Path.StartsWith('scripts/', [StringComparison]::OrdinalIgnoreCase)
                $IsApplicationSource = $Extension -in $SourceExtensions -and $Path -notmatch '^(templates|tests|docs)/'
                $IsExtensionlessScript = ($Path -match '^(scripts|bin)/') -and [string]::IsNullOrEmpty($Extension) -and (Test-Path -LiteralPath (Join-Path $RepositoryRoot $Path) -PathType Leaf) -and ([IO.File]::ReadAllLines((Join-Path $RepositoryRoot $Path)) | Select-Object -First 1) -match '^#!'
                $IsScriptRoot -or $IsApplicationSource -or $IsExtensionlessScript
            } | ForEach-Object { $_.Replace('\', '/') } | Sort-Object -Unique)
        $TemplateFiles = @($Tracked | Where-Object { $_ -match '^templates/.*\.(ps1|psm1|psd1|py|js|jsx|ts|tsx|mjs|cjs|mts|cts|c|cc|cpp|h|hpp|cs|java|kt|rs|go|lua|sh|bash)$' } | ForEach-Object { $_.Replace('\', '/') } | Sort-Object)
        $ProductRows = @($Rows | Where-Object kind -eq 'product-code')
        $TemplateRows = @($Rows | Where-Object kind -in @('executable-template', 'configuration-template'))
        $Paths = @($Rows | ForEach-Object path)
        $ProductPaths = @($ProductRows | ForEach-Object path)
        $TemplatePaths = @($TemplateRows | ForEach-Object path)
        if (@($Paths | Sort-Object -Unique).Count -ne $Paths.Count) { $Errors.Add('Code inventory contains duplicate paths.') }
        $AllowedKinds = @('product-code', 'executable-template', 'configuration-template')
        foreach ($Row in $Rows) {
            if ([string]::IsNullOrWhiteSpace($Row.path) -or [string]::IsNullOrWhiteSpace($Row.kind) -or [string]::IsNullOrWhiteSpace($Row.language) -or [string]::IsNullOrWhiteSpace($Row.verification_system) -or [string]::IsNullOrWhiteSpace($Row.coverage_status)) {
                $Errors.Add('Code inventory contains an incomplete classification row.')
            }
            if ($Row.coverage_status -eq 'excluded' -and [string]::IsNullOrWhiteSpace($Row.exclusion_reason)) {
                $Errors.Add("Excluded code has no reason: $($Row.path)")
            }
            if ($Row.kind -notin $AllowedKinds) { $Errors.Add("Code inventory has an unsupported kind: $($Row.path)") }
            if ($Row.coverage_status -notin @('pending', 'measured', 'excluded')) { $Errors.Add("Code inventory has an unsupported coverage declaration: $($Row.path)") }
            $ExpectedLanguage = switch ([IO.Path]::GetExtension([string]$Row.path).ToLowerInvariant()) {
                { $_ -in @('.ps1', '.psm1', '.psd1') } { 'PowerShell' }
                '.py' { 'Python' }
                { $_ -in @('.js', '.jsx', '.mjs', '.cjs', '.ts', '.tsx', '.mts', '.cts') } { 'JavaScript/TypeScript' }
                { $_ -in @('.c', '.cc', '.cpp', '.h', '.hpp') } { 'C/C++' }
                '.cs' { 'C#' }
                '.java' { 'Java' }
                '.kt' { 'Kotlin' }
                '.rs' { 'Rust' }
                '.go' { 'Go' }
                '.lua' { 'Lua' }
                { $_ -in @('.sh', '.bash') } { 'Shell' }
                default { $null }
            }
            $LanguageMatches = $Row.language -eq $ExpectedLanguage
            if ($ExpectedLanguage -eq 'JavaScript/TypeScript' -and $Row.language -in @('JavaScript', 'TypeScript', 'JS/TS')) { $LanguageMatches = $true }
            if ($ExpectedLanguage -eq 'PowerShell' -and $Row.kind -eq 'configuration-template' -and $Row.language -eq 'PowerShell data') { $LanguageMatches = $true }
            if ($ExpectedLanguage -and -not $LanguageMatches) {
                $Errors.Add("Code inventory language does not match its file extension: $($Row.path)")
            }
            if ($Row.kind -eq 'product-code' -and $ExpectedLanguage -eq 'JavaScript/TypeScript' -and $Row.verification_system -notmatch '(?i)(jest|istanbul|nyc|vitest|c8|coverage)') {
                $Errors.Add("JavaScript/TypeScript product code has no compatible verification route: $($Row.path)")
            }
        }
        foreach ($Path in $ProductFiles) { if ($Path -notin $ProductPaths) { $Errors.Add("Product code is absent from inventory: $Path") } }
        foreach ($Path in $ProductPaths) { if ($Path -notin $ProductFiles) { $Errors.Add("Inventory product code is not tracked: $Path") } }
        foreach ($Path in $TemplateFiles) { if ($Path -notin $TemplatePaths) { $Errors.Add("Executable or configuration template is absent from inventory: $Path") } }
        foreach ($Path in $TemplatePaths) { if ($Path -notin $TemplateFiles) { $Errors.Add("Inventory template is not tracked as executable/configuration content: $Path") } }
        $Pending = @($Rows | Where-Object coverage_status -ne 'measured')
        return [pscustomobject]@{
            IsValid = ($Errors.Count -eq 0)
            CoverageStatusIsDeclarationOnly = $true
            Errors = @($Errors)
            Pending = @($Pending | ForEach-Object path)
            ProductCodeCount = $ProductFiles.Count
            TemplateCodeCount = $TemplateFiles.Count
        }
    }
    catch {
        return [pscustomobject]@{ IsValid = $false; CoverageStatusIsDeclarationOnly = $true; Errors = @("Code inventory is malformed: $($_.Exception.Message)"); ProductCodeCount = 0; TemplateCodeCount = 0 }
    }
}

function Get-TemplateInventoryValidation {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$RepositoryRoot)

    $Errors = [Collections.Generic.List[string]]::new()
    $InventoryPath = Join-Path $RepositoryRoot 'docs/verification/templateInventory.csv'
    if (-not (Test-Path -LiteralPath $InventoryPath -PathType Leaf)) {
        return [pscustomobject]@{ IsValid = $false; Errors = @('Template inventory is missing.'); TemplateCount = 0 }
    }
    try {
        $Rows = @(Import-Csv -LiteralPath $InventoryPath -ErrorAction Stop)
        $Tracked = @(((@(& git -C $RepositoryRoot ls-files -z) -join '') -split "`0") | Where-Object { $_ })
        if ($LASTEXITCODE -ne 0 -or $Tracked.Count -eq 0) { throw 'Git could not enumerate tracked templates.' }
        $Expected = @($Tracked | Where-Object { $_.Replace('\', '/') -match '^(templates|docs/verification/samples)/' } | ForEach-Object { $_.Replace('\', '/') } | Sort-Object)
        $Paths = @($Rows | ForEach-Object { ([string]$_.path).Replace('\', '/') })
        if ($Rows.Count -eq 0) { $Errors.Add('Template inventory is empty.') }
        if (@($Paths | Sort-Object -Unique).Count -ne $Paths.Count) { $Errors.Add('Template inventory contains duplicate paths.') }
        foreach ($Row in $Rows) {
            if ([string]::IsNullOrWhiteSpace($Row.path) -or [string]::IsNullOrWhiteSpace($Row.classification) -or [string]::IsNullOrWhiteSpace($Row.verification_method) -or [string]::IsNullOrWhiteSpace($Row.verification_status) -or [string]::IsNullOrWhiteSpace($Row.evidence_reference)) {
                $Errors.Add('Template inventory contains an incomplete row.')
            }
            if ($Row.classification -notin @('executable-code', 'configuration', 'documentation', 'ignore-fragment', 'fixture-data')) { $Errors.Add("Template inventory classification is unknown: $($Row.path)") }
            if ($Row.verification_status -notin @('notRun', 'syntax-parsed', 'reference-checked', 'consumer-tested')) { $Errors.Add("Template inventory verification status is unknown: $($Row.path)") }
            if ($Row.verification_status -eq 'consumer-tested' -and $Row.verification_method -match '(?i)not run|not available|TODO|TBD') { $Errors.Add("Template is marked consumer-tested without a concrete method: $($Row.path)") }
        }
        foreach ($Path in $Expected) { if ($Path -notin $Paths) { $Errors.Add("Tracked template or verification sample is absent from inventory: $Path") } }
        foreach ($Path in $Paths) { if ($Path -notin $Expected) { $Errors.Add("Template inventory path is not tracked: $Path") } }
        return [pscustomobject]@{ IsValid = ($Errors.Count -eq 0); Errors = @($Errors); TemplateCount = $Expected.Count }
    }
    catch {
        return [pscustomobject]@{ IsValid = $false; Errors = @("Template inventory is malformed: $($_.Exception.Message)"); TemplateCount = 0 }
    }
}

function Get-TrackedFileInventoryValidation {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$RepositoryRoot)

    $Errors = [Collections.Generic.List[string]]::new()
    $InventoryPath = Join-Path $RepositoryRoot 'docs/trackedFileInventory.csv'
    if (-not (Test-Path -LiteralPath $InventoryPath -PathType Leaf)) {
        return [pscustomobject]@{ IsValid = $false; Errors = @('Tracked-file inventory is missing.'); TrackedCount = 0 }
    }
    try {
        $Rows = @(Import-Csv -LiteralPath $InventoryPath -ErrorAction Stop)
        $Tracked = @(((@(& git -C $RepositoryRoot ls-files -z) -join '') -split "`0") | Where-Object { $_ })
        $Paths = @($Rows | ForEach-Object { ([string]$_.path).Replace('\', '/') })
        if (@($Paths | Sort-Object -Unique).Count -ne $Paths.Count) { $Errors.Add('Tracked-file inventory contains duplicate paths.') }
        foreach ($Row in $Rows) {
            $Extension = [IO.Path]::GetExtension([string]$Row.path).ToLowerInvariant()
            $ExpectedCategory = switch ($Extension) {
                '.md' { 'Markdown / policy / documentation' }
                '.json' { 'JSON' }
                '.toml' { 'TOML' }
                '.yml' { 'YAML' }
                '.yaml' { 'YAML' }
                '.xml' { 'XML/MSBuild' }
                '.props' { 'XML/MSBuild' }
                '.targets' { 'XML/MSBuild' }
                '.ps1' { 'PowerShell' }
                '.psm1' { 'PowerShell' }
                '.psd1' { 'PowerShell' }
                '.py' { 'Python' }
                '.js' { 'JS/TS' }
                '.jsx' { 'JS/TS' }
                '.ts' { 'JS/TS' }
                '.tsx' { 'JS/TS' }
                '.mjs' { 'JS/TS' }
                '.cjs' { 'JS/TS' }
                '.mts' { 'JS/TS' }
                '.cts' { 'JS/TS' }
                '.gradle' { 'Gradle' }
                '.kts' { 'Gradle' }
                default { 'Other tracked' }
            }
            if ([string]::IsNullOrWhiteSpace($Row.path) -or [string]::IsNullOrWhiteSpace($Row.category) -or [string]::IsNullOrWhiteSpace($Row.assigned_check) -or [string]::IsNullOrWhiteSpace($Row.verification_status)) {
                $Errors.Add('Tracked-file inventory has a row with a missing path, category, check assignment, or status.')
            }
            if ($Row.category -ne $ExpectedCategory) { $Errors.Add("Tracked-file inventory category is inconsistent: $($Row.path)") }
        }
        foreach ($Path in $Tracked) { if ($Path -notin $Paths) { $Errors.Add("Tracked file is missing from inventory: $Path") } }
        foreach ($Path in $Paths) { if ($Path -notin $Tracked) { $Errors.Add("Inventory path is not tracked: $Path") } }
        return [pscustomobject]@{ IsValid = ($Errors.Count -eq 0); Errors = @($Errors); TrackedCount = $Tracked.Count }
    }
    catch {
        return [pscustomobject]@{ IsValid = $false; Errors = @("Tracked-file inventory is malformed: $($_.Exception.Message)"); TrackedCount = 0 }
    }
}

function Get-TrackedFileTextClassification {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][AllowEmptyCollection()][byte[]]$Bytes)

    $Extension = [IO.Path]::GetExtension($Path).ToLowerInvariant()
    $BinaryExtensions = @('.bmp', '.dll', '.exe', '.gif', '.ico', '.jpeg', '.jpg', '.pdf', '.png', '.7z', '.zip', '.woff', '.woff2')
    $AsciiContent = [Text.Encoding]::ASCII.GetString($Bytes)
    if ($Extension -in $BinaryExtensions) {
        return [pscustomobject]@{ IsText = $false; Encoding = 'binary'; Content = $null; SecretScanContent = $AsciiContent; Errors = @() }
    }

    $Errors = [Collections.Generic.List[string]]::new()
    $Content = $null
    $EncodingName = 'UTF-8'
    try {
        if ($Bytes.Length -ge 2 -and $Bytes[0] -eq 0xFF -and $Bytes[1] -eq 0xFE) {
            $EncodingName = 'UTF-16LE'
            $Content = [Text.UnicodeEncoding]::new($false, $false, $true).GetString($Bytes, 2, $Bytes.Length - 2)
            $Errors.Add('UTF-16 text is not supported; UTF-8 is required.')
        }
        elseif ($Bytes.Length -ge 2 -and $Bytes[0] -eq 0xFE -and $Bytes[1] -eq 0xFF) {
            $EncodingName = 'UTF-16BE'
            $Content = [Text.UnicodeEncoding]::new($true, $false, $true).GetString($Bytes, 2, $Bytes.Length - 2)
            $Errors.Add('UTF-16 text is not supported; UTF-8 is required.')
        }
        else {
            $Content = [Text.UTF8Encoding]::new($false, $true).GetString($Bytes)
            if ($Bytes.Length -ge 3 -and $Bytes[0] -eq 0xEF -and $Bytes[1] -eq 0xBB -and $Bytes[2] -eq 0xBF) {
                $Errors.Add('UTF-8 BOM is not allowed for this PowerShell 7 / repository source file.')
            }
            if ([Array]::IndexOf($Bytes, [byte]0) -ge 0) {
                $Errors.Add('NUL byte exists in a file not classified as binary by its type.')
            }
        }
    }
    catch {
        $Errors.Add('Tracked text file is not valid UTF-8 or UTF-16.')
        $Content = $null
    }

    return [pscustomobject]@{ IsText = $true; Encoding = $EncodingName; Content = $Content; SecretScanContent = if ($null -ne $Content) { $Content } else { $AsciiContent }; Errors = @($Errors) }
}

function Get-TemplateEvidenceValidation {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ReportPath,
        [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$ExpectedPaths,
        [Parameter(Mandatory)][string]$ExpectedCommit,
        [Parameter(Mandatory)][string]$ContractPath,
        [Parameter(Mandatory)][string]$EvidenceRoot,
        [Parameter(Mandatory)][string]$ExpectedRunId
    )
    $Errors = [Collections.Generic.List[string]]::new()
    if (-not (Test-Path -LiteralPath $ReportPath -PathType Leaf) -or -not (Test-Path -LiteralPath $ContractPath -PathType Leaf) -or -not (Test-Path -LiteralPath $EvidenceRoot -PathType Container)) { return [pscustomobject]@{ IsValid = $false; Errors = @('Template evidence, contract, or isolated evidence directory is missing.'); VerifiedCount = 0 } }
    try {
        $Report = Get-Content -LiteralPath $ReportPath -Raw -Encoding UTF8 | ConvertFrom-Json -AsHashtable -ErrorAction Stop
        if ($Report -isnot [System.Collections.IDictionary] -or ($Report.schemaVersion -isnot [int] -and $Report.schemaVersion -isnot [long]) -or $Report.schemaVersion -ne 1 -or $Report.status -isnot [string] -or $Report.status -cne 'complete' -or $Report.commit -isnot [string] -or $Report.commit -cne $ExpectedCommit -or $ExpectedCommit -notmatch '^[0-9a-f]{40}$' -or $Report.runId -isnot [string] -or $Report.runId -cne $ExpectedRunId -or [string]::IsNullOrWhiteSpace($ExpectedRunId)) { $Errors.Add('Template evidence schema, status, target commit, or execution identifier is invalid.') }
        $Contracts = @(Import-Csv -LiteralPath $ContractPath)
        $ContractPaths = @($Contracts | ForEach-Object { ([string]$_.path).Replace('\', '/') })
        if ($Contracts.Count -eq 0 -or @($ContractPaths | Sort-Object -Unique).Count -ne $ContractPaths.Count -or @(Compare-Object @($ExpectedPaths | ForEach-Object { ([string]$_).Replace('\', '/') } | Sort-Object -Unique) @($ContractPaths | Sort-Object)).Count -ne 0) { throw 'Template verification contract is empty, duplicated, or does not match inventory targets.' }
        $ContractByPath = @{}
        foreach ($Contract in $Contracts) { $ContractByPath[([string]$Contract.path).Replace('\', '/')] = $Contract }
        $Expected = @($ExpectedPaths | ForEach-Object { ([string]$_).Replace('\', '/') } | Sort-Object -Unique)
        if ($Report.results -isnot [System.Collections.IList]) { throw 'Template evidence results must be an array.' }
        $Rows = @($Report.results)
        $Paths = @($Rows | ForEach-Object { ([string]$_.path).Replace('\', '/') })
        if ($Rows.Count -eq 0) { $Errors.Add('Template evidence contains no results.') }
        if (@($Paths | Sort-Object -Unique).Count -ne $Paths.Count) { $Errors.Add('Template evidence contains duplicate paths.') }
        $RootFullPath = [IO.Path]::GetFullPath($EvidenceRoot).TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
        $EvidenceRootItem = Get-Item -LiteralPath $EvidenceRoot -Force -ErrorAction Stop
        if (-not $EvidenceRootItem.PSIsContainer -or ($EvidenceRootItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw 'Isolated template evidence root must be a plain directory.' }
        foreach ($Row in $Rows) {
            if ($Row -isnot [System.Collections.IDictionary] -or $Row.path -isnot [string]) { $Errors.Add('Template evidence row or path is invalid.'); continue }
            $Path = ([string]$Row.path).Replace('\', '/')
            if ($Path -notin $Expected) { $Errors.Add("Unexpected template evidence path: $Path"); continue }
            $Contract = $ContractByPath[$Path]
            $Method = [string]$Contract.method_id
            $MetricNames = @(([string]$Contract.required_metrics) -split ';' | Where-Object { $_ })
            if ($Row -isnot [System.Collections.IDictionary] -or $Row.commit -isnot [string] -or $Row.commit -cne $ExpectedCommit -or $Row.runId -isnot [string] -or $Row.runId -cne $ExpectedRunId -or $Row.methodId -isnot [string] -or $Row.methodId -cne $Method -or $Row.tool -isnot [string] -or [string]::IsNullOrWhiteSpace($Row.tool) -or $Row.toolVersion -isnot [string] -or [string]::IsNullOrWhiteSpace($Row.toolVersion) -or $Row.result -isnot [string] -or $Row.result -cne 'pass') { $Errors.Add("Missing, mismatched, or failed template evidence: $Path"); continue }
            if ($Row.metrics -isnot [System.Collections.IDictionary] -or $Row.metrics.Count -ne $MetricNames.Count -or @(Compare-Object @($MetricNames | Sort-Object) @($Row.metrics.Keys | ForEach-Object { [string]$_ } | Sort-Object)).Count -ne 0) { $Errors.Add("Template evidence metrics do not exactly match the contract: $Path"); continue }
            $InvalidMetric = $false
            foreach ($MetricName in $MetricNames) {
                $MetricValue = $Row.metrics[$MetricName]
                if (($MetricValue -isnot [int] -and $MetricValue -isnot [long]) -or $MetricValue -is [bool] -or $MetricValue -lt 0) { $Errors.Add("Template evidence metric is not a nonnegative integer: $Path/$MetricName"); $InvalidMetric = $true }
            }
            if ($InvalidMetric) { continue }
            switch ($Method) {
                'application-quality' {
                    if ($Row.metrics.testsDiscovered -le 0 -or $Row.metrics.testsRun -ne $Row.metrics.testsDiscovered -or $Row.metrics.testsPassed -ne $Row.metrics.testsRun -or $Row.metrics.testsFailed -ne 0) { $Errors.Add("Template tests are incomplete or failed: $Path") }
                    $CoveragePrefixes = @(
                        'instructions','lines','methods','coverageStatements','coverageInstructions',
                        'coverageLines','coverageBranches','coverageMethods','coverageFunctions'
                    ) | Where-Object { $MetricNames -ccontains "${_}Covered" -or $MetricNames -ccontains "${_}Total" }
                    foreach ($Metric in $CoveragePrefixes) {
                        $Covered = $Row.metrics["${Metric}Covered"]
                        $Total = $Row.metrics["${Metric}Total"]
                        if ($Total -le 0 -or $Covered -ne $Total) { $Errors.Add("Template coverage is not exactly 100 percent: $Path/$Metric") }
                    }
                }
                'consumer-configuration' { if ($Row.metrics.syntaxParsePassed -ne 1 -or $Row.metrics.consumerLoadPassed -ne 1 -or $Row.metrics.consumerAssertionsPassed -le 0 -or $Row.metrics.consumerAssertionsFailed -ne 0) { $Errors.Add("Consumer configuration verification failed: $Path") } }
                'markdown-reference' { if ($Row.metrics.markdownParsed -ne 1 -or $Row.metrics.markdownHeadingsFound -le 0 -or $Row.metrics.localLinksBroken -ne 0) { $Errors.Add("Markdown reference verification failed: $Path") } }
                'ignore-semantics' { if ($Row.metrics.ignoredPathsExpected -le 0 -or $Row.metrics.ignoredPathsObserved -ne $Row.metrics.ignoredPathsExpected -or $Row.metrics.retainedPathsExpected -le 0 -or $Row.metrics.retainedPathsObserved -ne $Row.metrics.retainedPathsExpected -or $Row.metrics.unexpectedTrackedPaths -ne 0) { $Errors.Add("Ignore semantics verification failed: $Path") } }
                'fixture-consumer' { if ($Row.metrics.consumerLoaded -ne 1 -or $Row.metrics.consumerAssertionsPassed -le 0 -or $Row.metrics.consumerAssertionsFailed -ne 0) { $Errors.Add("Fixture consumer verification failed: $Path") } }
                default { $Errors.Add("Template evidence uses an unknown verification method: $Path") }
            }
            if ($Row.rawReport -isnot [System.Collections.IDictionary] -or $Row.rawReport.path -isnot [string] -or $Row.rawReport.sha256 -isnot [string] -or [string]$Row.rawReport.path -notmatch '^[A-Za-z0-9._/-]+\.json$' -or [string]$Row.rawReport.path -match '(^/|(^|/)\.\.?(/|$))' -or [string]$Row.rawReport.sha256 -notmatch '^[0-9a-f]{64}$') { $Errors.Add("Raw report reference is missing or unsafe: $Path"); continue }
            $RawPath = [IO.Path]::GetFullPath((Join-Path $EvidenceRoot ([string]$Row.rawReport.path)))
            if (-not $RawPath.StartsWith($RootFullPath, [StringComparison]::OrdinalIgnoreCase) -or -not (Test-Path -LiteralPath $RawPath -PathType Leaf)) { $Errors.Add("Raw report is missing or escapes isolated evidence directory: $Path"); continue }
            $RawAncestor = [IO.Path]::GetDirectoryName($RawPath)
            $UnsafeRawPath = $false
            while ($RawAncestor.StartsWith($RootFullPath, [StringComparison]::OrdinalIgnoreCase)) {
                $RawAncestorItem = Get-Item -LiteralPath $RawAncestor -Force -ErrorAction Stop
                if (($RawAncestorItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { $UnsafeRawPath = $true; break }
                $RawAncestor = [IO.Path]::GetDirectoryName($RawAncestor.TrimEnd([IO.Path]::DirectorySeparatorChar))
            }
            $RawFileItem = Get-Item -LiteralPath $RawPath -Force -ErrorAction Stop
            if ($UnsafeRawPath -or ($RawFileItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { $Errors.Add("Raw report path contains a reparse point: $Path"); continue }
            $ActualHash = (Get-FileHash -LiteralPath $RawPath -Algorithm SHA256).Hash.ToLowerInvariant()
            if ($ActualHash -cne [string]$Row.rawReport.sha256) { $Errors.Add("Raw report SHA-256 does not match: $Path"); continue }
            $Raw = Get-Content -LiteralPath $RawPath -Raw -Encoding UTF8 | ConvertFrom-Json -AsHashtable -ErrorAction Stop
            if ($Raw -isnot [System.Collections.IDictionary] -or $Raw.path -isnot [string] -or $Raw.path -cne $Path -or $Raw.commit -isnot [string] -or $Raw.commit -cne $ExpectedCommit -or $Raw.runId -isnot [string] -or $Raw.runId -cne $ExpectedRunId -or $Raw.methodId -isnot [string] -or $Raw.methodId -cne $Method -or $Raw.tool -isnot [string] -or $Raw.tool -cne $Row.tool -or $Raw.toolVersion -isnot [string] -or $Raw.toolVersion -cne $Row.toolVersion -or $Raw.result -isnot [string] -or $Raw.result -cne $Row.result -or $Raw.metrics -isnot [System.Collections.IDictionary] -or (ConvertTo-Json -InputObject $Raw.metrics -Compress -Depth 10) -cne (ConvertTo-Json -InputObject $Row.metrics -Compress -Depth 10)) { $Errors.Add("Raw report content does not correspond to evidence row: $Path") }
        }
        foreach ($Path in $Expected) { if ($Path -notin $Paths) { $Errors.Add("Template evidence is missing: $Path") } }
        return [pscustomobject]@{ IsValid = ($Errors.Count -eq 0); Errors = @($Errors); VerifiedCount = $(if ($Errors.Count -eq 0) { $Expected.Count } else { 0 }) }
    }
    catch { return [pscustomobject]@{ IsValid = $false; Errors = @("Template evidence is malformed: $($_.Exception.Message) at $($_.InvocationInfo.ScriptLineNumber)"); VerifiedCount = 0 } }
}

function Get-PythonTestReportValidation {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$ReportPath, [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$RequiredTests, [Parameter(Mandatory)][string]$ExpectedCommit)
    $Errors = [Collections.Generic.List[string]]::new()
    if (-not (Test-Path -LiteralPath $ReportPath -PathType Leaf)) { return [pscustomobject]@{ IsValid = $false; Errors = @('Python test report is missing.'); Passed = 0; Failed = 0; Skipped = 0 } }
    try {
        $Report = Get-Content -LiteralPath $ReportPath -Raw -Encoding UTF8 | ConvertFrom-Json -AsHashtable -ErrorAction Stop
        if ($Report -isnot [System.Collections.IDictionary]) { throw 'Python test report root must be a JSON object.' }
        if (($Report.schemaVersion -isnot [int] -and $Report.schemaVersion -isnot [long]) -or $Report.schemaVersion -ne 1 -or $Report.commit -isnot [string] -or $Report.commit -cne $ExpectedCommit -or $ExpectedCommit -notmatch '^[0-9a-f]{40}$') { $Errors.Add('Python test report schema or target commit is invalid.') }
        if ($Report.discovered -isnot [System.Collections.IList] -or $Report.discovered.Count -eq 0 -or @($Report.discovered | Where-Object { $_ -isnot [string] -or [string]::IsNullOrWhiteSpace($_) }).Count -gt 0) {
            $Errors.Add('Python test report discovered identifiers are missing or invalid.')
            $Discovered = @()
        } else { $Discovered = @($Report.discovered) }
        if ($Discovered.Count -eq 0 -or @($Discovered | Sort-Object -Unique).Count -ne $Discovered.Count) { $Errors.Add('Python test report has no tests or duplicate test identifiers.') }
        if ($RequiredTests.Count -eq 0 -or @($RequiredTests | Where-Object { $_ -isnot [string] -or [string]::IsNullOrWhiteSpace($_) }).Count -gt 0 -or @($RequiredTests | Sort-Object -Unique).Count -ne $RequiredTests.Count) { $Errors.Add('Required Python test manifest is empty, malformed, or duplicated.') }
        elseif (Compare-Object @($RequiredTests | Sort-Object) @($Discovered | Sort-Object)) { $Errors.Add('Python discovered tests do not match the required manifest.') }
        $CounterNames = @('testsRun','failures','errors','skipped','expectedFailures','unexpectedSuccesses')
        foreach ($Name in $CounterNames) {
            $Value = $Report[$Name]
            if (($Value -isnot [int] -and $Value -isnot [long]) -or $Value -is [bool] -or $Value -lt 0) { $Errors.Add("Python test counter is invalid: $Name") }
        }
        if ($Report.testsRun -is [int] -or $Report.testsRun -is [long]) {
            if ($Report.testsRun -ne $Discovered.Count -or $Report.testsRun -le 0) { $Errors.Add('Python test report discovered and executed counts differ.') }
        }
        if ($Report.manifestErrors -isnot [System.Collections.IList] -or @($Report.manifestErrors | Where-Object { $_ -isnot [string] -or [string]::IsNullOrWhiteSpace($_) }).Count -gt 0) { $Errors.Add('Python test manifest errors are missing or malformed.') }
        elseif ($Report.manifestErrors.Count -gt 0) { $Errors.Add('Python test report contains manifest errors.') }
        foreach ($Name in @('failures','errors','skipped','expectedFailures','unexpectedSuccesses')) {
            if (($Report[$Name] -is [int] -or $Report[$Name] -is [long]) -and $Report[$Name] -ne 0) { $Errors.Add('Python test report contains failures, skips, or unexpected results.') }
        }
        return [pscustomobject]@{ IsValid = ($Errors.Count -eq 0); Errors = @($Errors); Passed = if ($Report.testsRun -is [int] -or $Report.testsRun -is [long]) { [int]$Report.testsRun - [int]$Report.failures - [int]$Report.errors } else { 0 }; Failed = if (($Report.failures -is [int] -or $Report.failures -is [long]) -and ($Report.errors -is [int] -or $Report.errors -is [long])) { [int]$Report.failures + [int]$Report.errors } else { 0 }; Skipped = if ($Report.skipped -is [int] -or $Report.skipped -is [long]) { [int]$Report.skipped } else { 0 } }
    }
    catch { return [pscustomobject]@{ IsValid = $false; Errors = @("Python test report is malformed: $($_.Exception.Message)"); Passed = 0; Failed = 0; Skipped = 0 } }
}

Export-ModuleMember -Function Get-PesterReportValidation, Get-CoverageReportValidation, Get-PythonCoverageReportValidation, Get-PythonTestReportValidation, Get-CodeInventoryValidation, Get-TemplateInventoryValidation, Get-TemplateEvidenceValidation, Get-TrackedFileInventoryValidation, Get-TrackedFileTextClassification
