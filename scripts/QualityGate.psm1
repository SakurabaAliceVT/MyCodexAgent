Set-StrictMode -Version Latest

function Get-PesterReportValidation {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$ReportPath,
        [Parameter(Mandatory)][string]$RequiredTestsPath
    )

    $Errors = [Collections.Generic.List[string]]::new()
    if (-not (Test-Path -LiteralPath $ReportPath -PathType Leaf) -or -not (Test-Path -LiteralPath $RequiredTestsPath -PathType Leaf)) {
        return [pscustomobject]@{ IsValid = $false; Errors = @('Test result or required-test manifest is missing.'); Total = 0; Executed = 0 }
    }
    try {
        [xml]$Report = [IO.File]::ReadAllText($ReportPath)
        $Root = $Report.SelectSingleNode('/test-results')
        if ($null -eq $Root) { throw 'NUnit root element is missing.' }
        $DeclaredTotal = [int]$Root.GetAttribute('total')
        $TestCases = @($Report.SelectNodes('/test-results//test-case'))
        $Names = @($TestCases | ForEach-Object { $_.GetAttribute('name') })
        $RequiredNames = @([IO.File]::ReadAllLines($RequiredTestsPath) | ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith('#') })
        if ($DeclaredTotal -le 0 -or $TestCases.Count -ne $DeclaredTotal) { $Errors.Add('Test case count is zero or does not match the report total.') }
        foreach ($Attribute in @('errors', 'failures', 'not-run', 'inconclusive', 'ignored', 'skipped', 'invalid')) {
            if ([int]$Root.GetAttribute($Attribute) -ne 0) { $Errors.Add("Test report contains $Attribute cases.") }
        }
        if (@($Names | Sort-Object -Unique).Count -ne $Names.Count) { $Errors.Add('Test result contains duplicate test names.') }
        $Missing = @($RequiredNames | Where-Object { $_ -notin $Names })
        $Unexpected = @($Names | Where-Object { $_ -notin $RequiredNames })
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
        [Parameter(Mandatory)][AllowEmptyCollection()][string[]]$ExpectedFiles
    )

    $Errors = [Collections.Generic.List[string]]::new()
    $Metrics = [Collections.Generic.List[object]]::new()
    if (-not (Test-Path -LiteralPath $ReportPath -PathType Leaf) -or $ExpectedFiles.Count -eq 0) {
        return [pscustomobject]@{ IsValid = $false; Errors = @('Coverage report is missing or expected target set is empty.'); Metrics = @() }
    }
    try {
        [xml]$Report = [IO.File]::ReadAllText($ReportPath)
        $Classes = @($Report.SelectNodes('/report/package/class'))
        $ActualNames = @($Classes | ForEach-Object { [IO.Path]::GetFileName($_.GetAttribute('sourcefilename')) })
        $ExpectedNames = @($ExpectedFiles | ForEach-Object { [IO.Path]::GetFileName($_) })
        if ($Classes.Count -eq 0) { $Errors.Add('Coverage report contains no source files.') }
        if (@($ActualNames | Sort-Object -Unique).Count -ne $ActualNames.Count) { $Errors.Add('Coverage report contains duplicate source files.') }
        foreach ($Name in $ExpectedNames) { if ($Name -notin $ActualNames) { $Errors.Add("Coverage target is absent from report: $Name") } }
        foreach ($Name in $ActualNames) { if ($Name -notin $ExpectedNames) { $Errors.Add("Coverage report contains an unregistered source file: $Name") } }
        foreach ($Class in $Classes) {
            $Name = [IO.Path]::GetFileName($Class.GetAttribute('sourcefilename'))
            foreach ($Type in @('INSTRUCTION', 'LINE', 'METHOD')) {
                $Counters = @($Class.SelectNodes("./method/counter[@type='$Type']"))
                if ($Counters.Count -eq 0) { $Errors.Add("Coverage metric $Type is missing for $Name."); continue }
                $Missed = 0
                $Covered = 0
                foreach ($Counter in $Counters) { $Missed += [int]$Counter.GetAttribute('missed'); $Covered += [int]$Counter.GetAttribute('covered') }
                $Total = $Missed + $Covered
                if ($Total -eq 0) { $Errors.Add("Coverage metric $Type has no measurable items for $Name.") }
                if ($Missed -ne 0) { $Errors.Add("Coverage metric $Type has $Missed missed items for $Name.") }
                $Metrics.Add([pscustomobject]@{ File = $Name; Metric = $Type; Covered = $Covered; Total = $Total; Percent = if ($Total -gt 0) { 100.0 * $Covered / $Total } else { 0.0 } })
            }
        }
        return [pscustomobject]@{ IsValid = ($Errors.Count -eq 0); Errors = @($Errors); Metrics = @($Metrics) }
    }
    catch {
        return [pscustomobject]@{ IsValid = $false; Errors = @("Coverage report is malformed: $($_.Exception.Message)"); Metrics = @() }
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
        $Tracked = @(& git -C $RepositoryRoot ls-files)
        $ProductFiles = @($Tracked | Where-Object { $_ -match '^scripts/.*\.(ps1|psm1|psd1|py)$' } | ForEach-Object { $_.Replace('\', '/') } | Sort-Object)
        $TemplateFiles = @($Tracked | Where-Object { $_ -match '^templates/.*\.(ps1|psm1|psd1|py|js|jsx|ts|tsx|c|cc|cpp|h|hpp|cs|java|kt|rs|go|lua|sh|bash)$' } | ForEach-Object { $_.Replace('\', '/') } | Sort-Object)
        $ProductRows = @($Rows | Where-Object kind -eq 'product-code')
        $TemplateRows = @($Rows | Where-Object kind -in @('executable-template', 'configuration-template'))
        $Paths = @($Rows | ForEach-Object path)
        $ProductPaths = @($ProductRows | ForEach-Object path)
        $TemplatePaths = @($TemplateRows | ForEach-Object path)
        if (@($Paths | Sort-Object -Unique).Count -ne $Paths.Count) { $Errors.Add('Code inventory contains duplicate paths.') }
        foreach ($Row in $Rows) {
            if ([string]::IsNullOrWhiteSpace($Row.path) -or [string]::IsNullOrWhiteSpace($Row.kind) -or [string]::IsNullOrWhiteSpace($Row.language) -or [string]::IsNullOrWhiteSpace($Row.verification_system) -or [string]::IsNullOrWhiteSpace($Row.coverage_status)) {
                $Errors.Add('Code inventory contains an incomplete classification row.')
            }
            if ($Row.coverage_status -eq 'excluded' -and [string]::IsNullOrWhiteSpace($Row.exclusion_reason)) {
                $Errors.Add("Excluded code has no reason: $($Row.path)")
            }
        }
        foreach ($Path in $ProductFiles) { if ($Path -notin $ProductPaths) { $Errors.Add("Product code is absent from inventory: $Path") } }
        foreach ($Path in $ProductPaths) { if ($Path -notin $ProductFiles) { $Errors.Add("Inventory product code is not tracked: $Path") } }
        foreach ($Path in $TemplateFiles) { if ($Path -notin $TemplatePaths) { $Errors.Add("Executable or configuration template is absent from inventory: $Path") } }
        foreach ($Path in $TemplatePaths) { if ($Path -notin $TemplateFiles) { $Errors.Add("Inventory template is not tracked as executable/configuration content: $Path") } }
        $Pending = @($Rows | Where-Object coverage_status -ne 'measured')
        return [pscustomobject]@{
            IsValid = ($Errors.Count -eq 0)
            IsCoverageComplete = ($Errors.Count -eq 0 -and $Pending.Count -eq 0)
            Errors = @($Errors)
            Pending = @($Pending | ForEach-Object path)
            ProductCodeCount = $ProductFiles.Count
            TemplateCodeCount = $TemplateFiles.Count
        }
    }
    catch {
        return [pscustomobject]@{ IsValid = $false; IsCoverageComplete = $false; Errors = @("Code inventory is malformed: $($_.Exception.Message)"); ProductCodeCount = 0; TemplateCodeCount = 0 }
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
        $Tracked = @(& git -C $RepositoryRoot ls-files -z) -join '' -split "`0" | Where-Object { $_ }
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
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][byte[]]$Bytes)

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

Export-ModuleMember -Function Get-PesterReportValidation, Get-CoverageReportValidation, Get-CodeInventoryValidation, Get-TrackedFileInventoryValidation, Get-TrackedFileTextClassification
