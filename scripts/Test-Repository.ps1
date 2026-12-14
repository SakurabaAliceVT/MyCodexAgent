[CmdletBinding()]
param(
    [Parameter()][string]$RepositoryRoot,
    [Parameter()][ValidateSet('Both', 'Console', 'Json')][string]$Format = 'Both'
)

if (-not $PSBoundParameters.ContainsKey('RepositoryRoot')) { $RepositoryRoot = Split-Path -Parent $PSScriptRoot }
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$findings = [Collections.Generic.List[object]]::new()
Import-Module (Join-Path $PSScriptRoot 'ParserRuntime.psm1') -Force
Import-Module (Join-Path $PSScriptRoot 'QualityGate.psm1') -Force

function Add-Finding {
    param([ValidateSet('pass', 'fail', 'notRun', 'notApplicable')][string]$Status, [string]$TestId, [string]$Path, [string]$Message)
    $findings.Add([pscustomobject]@{ status = $Status; testId = $TestId; path = $Path; message = $Message })
}

function Complete-RepositoryValidation {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Status)

    if ($Status -ne 'pass') { throw 'Repository validation did not pass.' }
}

$root = [IO.Path]::GetFullPath($RepositoryRoot)
if (-not (Test-Path -LiteralPath (Join-Path $root '.git'))) { throw 'RepositoryRoot must be a Git working tree.' }
$tracked = @(& git -C $root ls-files -z)
if ($tracked.Count -eq 0) { throw 'Git returned no tracked files.' }
$trackedPaths = $tracked -join '' -split "`0" | Where-Object { $_ }
$trackedSet = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
foreach ($path in $trackedPaths) { $null = $trackedSet.Add($path.Replace('\', '/')) }
Add-Finding -Status 'pass' -TestId 'V01' -Path 'Git index' -Message "Enumerated $($trackedPaths.Count) tracked files from git ls-files."
$trackedInventoryResult = Get-TrackedFileInventoryValidation -RepositoryRoot $root
foreach ($inventoryError in $trackedInventoryResult.Errors) { Add-Finding -Status 'fail' -TestId 'V01,V14' -Path 'docs/trackedFileInventory.csv' -Message $inventoryError }
if ($trackedInventoryResult.IsValid) { Add-Finding -Status 'pass' -TestId 'V01,V14' -Path 'docs/trackedFileInventory.csv' -Message "Matched $($trackedInventoryResult.TrackedCount) tracked paths to unique classified inventory rows." }
$codeInventoryResult = Get-CodeInventoryValidation -RepositoryRoot $root
foreach ($inventoryError in $codeInventoryResult.Errors) { Add-Finding -Status 'fail' -TestId 'V14' -Path 'docs/verification/codeInventory.csv' -Message $inventoryError }
if ($codeInventoryResult.IsValid) { Add-Finding -Status 'pass' -TestId 'V14' -Path 'docs/verification/codeInventory.csv' -Message "Mapped $($codeInventoryResult.ProductCodeCount) product-code files and $($codeInventoryResult.TemplateCodeCount) executable/configuration templates." }
$templateInventoryResult = Get-TemplateInventoryValidation -RepositoryRoot $root
foreach ($inventoryError in $templateInventoryResult.Errors) { Add-Finding -Status 'fail' -TestId 'V14' -Path 'docs/verification/templateInventory.csv' -Message $inventoryError }
if ($templateInventoryResult.IsValid) { Add-Finding -Status 'pass' -TestId 'V14' -Path 'docs/verification/templateInventory.csv' -Message "Assigned verification categories and methods to $($templateInventoryResult.TemplateCount) tracked templates and verification samples." }

$pythonExecutable = $env:MYCODEXAGENT_PYTHON
$parserRuntime = Resolve-ParserRuntime -PythonExecutable $pythonExecutable
if (-not $parserRuntime.IsAvailable) {
    Add-Finding -Status 'notRun' -TestId 'V02,V04' -Path 'scripts/ParseFormats.py' -Message $parserRuntime.Error
}
else {
        Add-Finding -Status 'pass' -TestId 'V02' -Path 'scripts/ParseFormats.py' -Message "Using Python $($parserRuntime.PythonVersion) with PyYAML $($parserRuntime.YamlVersion)."
        $formatOutput = & $parserRuntime.Command @($parserRuntime.Prefix) (Join-Path $PSScriptRoot 'ParseFormats.py') $root 2>&1 | Out-String
        $parserExitCode = $LASTEXITCODE
        try { $parserResult = ConvertFrom-Json -InputObject $formatOutput -AsHashtable -Depth 16 -ErrorAction Stop }
        catch { Add-Finding -Status 'fail' -TestId 'V02,V04' -Path 'scripts/ParseFormats.py' -Message 'Format parser returned invalid JSON.'; $parserResult = $null }
        if ($null -ne $parserResult -and -not $parserResult.available) {
            Add-Finding -Status 'notRun' -TestId 'V02' -Path 'scripts/ParseFormats.py' -Message $parserResult.error
        }
        elseif ($null -ne $parserResult) {
            foreach ($item in $parserResult.results) {
                $status = if ($item.status -eq 'pass') { 'pass' } else { 'fail' }
                $message = if ($item.status -eq 'pass') { "Parsed as $($item.parser)." } else { "Parser rejected input: $($item.error)" }
                Add-Finding -Status $status -TestId 'V02,V04' -Path $item.path -Message $message
            }
            if ($parserExitCode -ne 0 -and -not ($parserResult.results | Where-Object status -eq 'fail')) {
                Add-Finding -Status 'fail' -TestId 'V02' -Path 'scripts/ParseFormats.py' -Message 'Format parser exited unsuccessfully.'
            }
        }
}

$commonPolicyFiles = @(
    'authority.md', 'workflow.md', 'subAgents.md', 'git.md', 'coding.md', 'dependencies.md', 'architecture.md',
    'testing.md', 'documentation.md', 'security.md', 'continuity.md', 'build.md', 'api.md', 'database.md', 'release.md',
    'ui.md', 'governance.md', 'oauth.md', 'deployment.md', 'monitoring.md', 'infrastructureSecurity.md', 'backup.md',
    'disasterRecovery.md', 'sandbox.md', 'mcp.md', 'skills.md', 'sessionManagement.md', 'commonConfiguration.md', 'streamingTools.md'
)
$agents = @(Get-ChildItem -LiteralPath (Join-Path $root 'agents') -Filter '*.toml' -File | Sort-Object Name)
$skills = @(Get-ChildItem -LiteralPath (Join-Path $root 'skills') -Directory | Sort-Object Name)
if ($agents.Count -ne 13) { Add-Finding -Status 'fail' -TestId 'V02,V03' -Path 'agents/' -Message "Expected 13 agents; found $($agents.Count)." }
else { Add-Finding -Status 'pass' -TestId 'V02,V03' -Path 'agents/' -Message 'Found 13 agent definitions.' }
if ($skills.Count -ne 13) { Add-Finding -Status 'fail' -TestId 'V02,V03' -Path 'skills/' -Message "Expected 13 skills; found $($skills.Count)." }
else { Add-Finding -Status 'pass' -TestId 'V02,V03' -Path 'skills/' -Message 'Found 13 skill directories.' }

$agentsInstruction = [IO.File]::ReadAllText((Join-Path $root 'AGENTS.md'), [Text.UTF8Encoding]::new($false, $true))
foreach ($relative in $commonPolicyFiles) {
    $policyPath = "policies/$relative"
    if (-not $trackedSet.Contains($policyPath) -or -not (Test-Path -LiteralPath (Join-Path $root $policyPath) -PathType Leaf)) {
        Add-Finding -Status 'fail' -TestId 'V03' -Path 'AGENTS.md' -Message "Required common policy is missing or not tracked: $policyPath"
    }
    if ($agentsInstruction -notmatch [regex]::Escape($relative)) {
        Add-Finding -Status 'fail' -TestId 'V03' -Path 'AGENTS.md' -Message "Required common policy is not referenced by AGENTS.md: $policyPath"
    }
}
if ($trackedSet.Contains('DRAFT.md')) { Add-Finding -Status 'pass' -TestId 'V03' -Path 'DRAFT.md' -Message 'DRAFT remains a tracking document, not a rules source.' }

$markdown = $trackedPaths | Where-Object { $_ -match '\.md$' }
foreach ($relative in $markdown) {
    $markdownPath = Join-Path $root $relative
    if (-not (Test-Path -LiteralPath $markdownPath -PathType Leaf)) {
        Add-Finding -Status 'fail' -TestId 'V03' -Path $relative -Message 'Tracked Markdown file is missing from the working tree.'
        continue
    }
    $content = [IO.File]::ReadAllText($markdownPath, [Text.UTF8Encoding]::new($false, $true))
    foreach ($match in [regex]::Matches($content, '(?<!\!)\[[^\]]*\]\(([^)#]+\.md)(?:#[^)]*)?\)')) {
        $target = [uri]::UnescapeDataString($match.Groups[1].Value).Replace('/', [IO.Path]::DirectorySeparatorChar)
        if ([IO.Path]::IsPathRooted($target)) { continue }
        $resolved = [IO.Path]::GetFullPath((Join-Path (Split-Path -Parent (Join-Path $root $relative)) $target))
        $resolvedRelative = [IO.Path]::GetRelativePath($root, $resolved).Replace('\', '/')
        if (-not $resolved.StartsWith($root + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase) -or -not (Test-Path -LiteralPath $resolved -PathType Leaf) -or -not $trackedSet.Contains($resolvedRelative)) {
            Add-Finding -Status 'fail' -TestId 'V03' -Path $relative -Message "Markdown reference is missing or escapes the repository: $($match.Groups[1].Value)"
        }
    }
}
Add-Finding -Status 'pass' -TestId 'V03' -Path 'Markdown files' -Message "Checked local Markdown links in $($markdown.Count) tracked documents."

$templatePaths = $trackedPaths | Where-Object { $_ -like 'templates/*' }
$variables = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
foreach ($relative in $templatePaths) {
    $path = Join-Path $root $relative
    $templateClassification = Get-TrackedFileTextClassification -Path $relative -Bytes ([IO.File]::ReadAllBytes($path))
    if (-not $templateClassification.IsText -or $null -eq $templateClassification.Content) { continue }
    $content = $templateClassification.Content
    foreach ($match in [regex]::Matches($content, '@([A-Za-z][A-Za-z0-9_]*)@')) { $null = $variables.Add($match.Groups[1].Value) }
}
$variableCatalog = Join-Path $root 'templates/variables.json'
if (Test-Path -LiteralPath $variableCatalog -PathType Leaf) {
    try {
        $catalog = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($variableCatalog, [Text.UTF8Encoding]::new($false, $true))) -AsHashtable -Depth 16 -ErrorAction Stop
        $defined = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        foreach ($entry in $catalog.variables) { if ($entry.name -is [string]) { $null = $defined.Add($entry.name) } }
        foreach ($name in $variables) {
            if (-not $defined.Contains($name)) { Add-Finding -Status 'fail' -TestId 'V04,V13' -Path 'templates/variables.json' -Message "Template variable is not declared: @$name@" }
        }
        Add-Finding -Status 'pass' -TestId 'V04' -Path 'templates/variables.json' -Message "Validated $($variables.Count) distinct template variables against the catalog."
    }
    catch { Add-Finding -Status 'fail' -TestId 'V04,V13' -Path 'templates/variables.json' -Message 'Variable catalog is invalid JSON or has an invalid structure.' }
}
elseif ($variables.Count -gt 0) { Add-Finding -Status 'fail' -TestId 'V04,V13' -Path 'templates/' -Message 'Template variables exist but templates/variables.json is missing.' }
$textFileCount = 0
$binaryFileCount = 0
foreach ($relative in $trackedPaths) {
    $path = Join-Path $root $relative
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        Add-Finding -Status 'fail' -TestId 'V04' -Path $relative -Message 'Tracked file is missing from the working tree; content checks could not run.'
        continue
    }
    $bytes = [IO.File]::ReadAllBytes($path)
    $classification = Get-TrackedFileTextClassification -Path $relative -Bytes $bytes
    foreach ($classificationError in $classification.Errors) { Add-Finding -Status 'fail' -TestId 'V04' -Path $relative -Message $classificationError }
    if (-not $classification.IsText) {
        $binaryFileCount++
        Add-Finding -Status 'notApplicable' -TestId 'V04' -Path $relative -Message "Classified as binary by recognized file type ($($classification.Encoding)); credential scan remains enabled."
    }
    else {
        $textFileCount++
        $content = $classification.Content
        if ($null -ne $content) {
            if ($content.Length -gt 0 -and -not $content.EndsWith("`n", [StringComparison]::Ordinal)) {
                Add-Finding -Status 'fail' -TestId 'V04' -Path $relative -Message 'Text file must end with a newline.'
            }
            $extension = [IO.Path]::GetExtension($relative).ToLowerInvariant()
            $leaf = [IO.Path]::GetFileName($relative)
            $expectsLf = $extension -in @('.go', '.sh', '.bash') -or $leaf -in @('Makefile', 'Dockerfile')
            $wrongLineEndings = if ($expectsLf) { $content.Contains("`r") } else { $content -match '(?<!\r)\n|\r(?!\n)' }
            if ($wrongLineEndings) {
                $expected = if ($expectsLf) { 'LF' } else { 'CRLF' }
                Add-Finding -Status 'fail' -TestId 'V04' -Path $relative -Message "Mixed or nonstandard line endings; expected $expected in the Windows worktree."
            }
        }
    }
    if ($classification.SecretScanContent -match '(?i)-----BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY-----|\b(?:sk-[A-Za-z0-9]{20,}|gh[pousr]_[A-Za-z0-9_]{30,})\b') {
        Add-Finding -Status 'fail' -TestId 'V04' -Path $relative -Message 'Potential credential pattern found; value omitted.'
    }
}
Add-Finding -Status 'pass' -TestId 'V04' -Path 'Git worktree' -Message "Checked $textFileCount tracked text files for UTF-8/BOM, final newline, policy line endings and high-confidence credential patterns; $binaryFileCount binary files excluded. Checked $($variables.Count) distinct template placeholders."

$agentNames = $agents.BaseName
$skillNames = $skills.Name
foreach ($agent in $agents) {
    $text = [IO.File]::ReadAllText($agent.FullName, [Text.UTF8Encoding]::new($false, $true))
    if ($text -notmatch '(?m)^name\s*=\s*"[^"]+"' -or $text -notmatch '(?m)^description\s*=\s*"[^"]+"' -or $text -notmatch '(?m)^model\s*=\s*"gpt-6-luna"' -or $text -notmatch '(?m)^model_reasoning_effort\s*=\s*"(low|medium|high)"' -or $text -notmatch '(?m)^developer_instructions\s*=\s*"""') {
        Add-Finding -Status 'fail' -TestId 'V06' -Path "agents/$($agent.Name)" -Message 'Required approved agent fields are missing or invalid.'
    }
}
if (($agentNames | Sort-Object -Unique).Count -ne 13) { Add-Finding -Status 'fail' -TestId 'V03,V06' -Path 'agents/' -Message 'Agent filenames are not unique.' }
if (($skillNames | Sort-Object -Unique).Count -ne 13) { Add-Finding -Status 'fail' -TestId 'V03,V07' -Path 'skills/' -Message 'Skill directory names are not unique.' }

$configPath = Join-Path $root 'config.toml'
$configText = [IO.File]::ReadAllText($configPath, [Text.UTF8Encoding]::new($false, $true))
foreach ($required in @('approval_policy = "on-request"', 'sandbox_mode = "workspace-write"', 'network_access = true', 'max_concurrent_threads_per_session = 6', 'https://developers.openai.com/mcp')) {
    if ($configText -notmatch [regex]::Escape($required)) { Add-Finding -Status 'fail' -TestId 'V05,V08' -Path 'config.toml' -Message "Required configuration entry is missing: $required" }
}
if ($configText -match '(?m)^model\s*=|(?m)^model_reasoning_effort\s*=') { Add-Finding -Status 'fail' -TestId 'V05' -Path 'config.toml' -Message 'Main-agent model or reasoning must remain user-selected.' }
else { Add-Finding -Status 'pass' -TestId 'V05' -Path 'config.toml' -Message 'Main-agent model and reasoning are not pinned.' }

$failed = @($findings | Where-Object status -eq 'fail')
$notRun = @($findings | Where-Object status -eq 'notRun')
$result = [pscustomobject]@{
    schemaVersion = 1
    createdAt = [DateTimeOffset]::UtcNow.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", [Globalization.CultureInfo]::InvariantCulture)
    repository = $root
    trackedFileCount = $trackedPaths.Count
    templateFileCount = $templatePaths.Count
    status = if ($failed.Count) { 'fail' } elseif ($notRun.Count) { 'notRun' } else { 'pass' }
    findings = @($findings)
}

if ($Format -in @('Both', 'Console')) {
    foreach ($finding in $findings) { Write-Output ("[{0}] {1} {2}: {3}" -f $finding.status.ToUpperInvariant(), $finding.testId, $finding.path, $finding.message) }
    Write-Output ("Overall: {0}; tracked files: {1}; templates: {2}" -f $result.status, $result.trackedFileCount, $result.templateFileCount)
}
if ($Format -in @('Both', 'Json')) { Write-Output ('JSON: ' + (ConvertTo-Json -InputObject $result -Depth 12 -Compress)) }
if ($MyInvocation.InvocationName -eq '.') { return $result }
Complete-RepositoryValidation -Status $result.status
