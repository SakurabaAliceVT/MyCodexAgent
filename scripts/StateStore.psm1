Set-StrictMode -Version Latest

$script:StateSchemaVersion = 1

function Get-StatePath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$StateRoot,
        [Parameter(Mandatory)][ValidatePattern('^[A-Za-z0-9_-]{1,128}$')][string]$WorkId
    )

    $root = [IO.Path]::GetFullPath($StateRoot)
    if (-not (Test-Path -LiteralPath $root -PathType Container)) {
        throw "State root does not exist: $root"
    }

    $rootItem = Get-Item -LiteralPath $root -Force
    if (($rootItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
        throw 'State root must not be a symbolic link or junction.'
    }
    if ($rootItem.Name -cne 'state' -or $rootItem.Parent.Name -cne '.codex') {
        throw 'State files may only be stored in the repository .codex/state directory.'
    }
    if (($rootItem.Parent.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
        throw 'The .codex state parent must not be a symbolic link or junction.'
    }

    return [pscustomobject]@{
        Root = $root
        Current = Join-Path $root "$WorkId.json"
        Previous = Join-Path $root "$WorkId.previous.json"
        Lock = Join-Path $root "$WorkId.lock"
    }
}

function ConvertFrom-WorkState {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$WorkId)

    $item = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
        throw "State file must not be a symbolic link or junction: $Path"
    }

    $json = [IO.File]::ReadAllText($Path, [Text.UTF8Encoding]::new($false, $true))
    $state = ConvertFrom-Json -InputObject $json -AsHashtable -Depth 32 -ErrorAction Stop
    if ($state -isnot [System.Collections.IDictionary]) { throw 'State root must be a JSON object.' }
    if (($state.schemaVersion -isnot [int] -and $state.schemaVersion -isnot [long]) -or $state.schemaVersion -ne $script:StateSchemaVersion) {
        throw "Unsupported or missing schemaVersion; expected $($script:StateSchemaVersion)."
    }
    if ($state.workId -cne $WorkId) { throw 'State workId does not match the requested work item.' }
    if ($state.updatedAt -is [DateTime]) {
        if ($state.updatedAt.Kind -ne [DateTimeKind]::Utc) { throw 'updatedAt must be UTC.' }
    }
    else {
        if ($state.updatedAt -isnot [string] -or $state.updatedAt -notmatch '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d{1,7})?Z$') {
            throw 'updatedAt must be a UTC ISO 8601 timestamp.'
        }
        $parsedTime = [DateTimeOffset]::MinValue
        if (-not [DateTimeOffset]::TryParseExact($state.updatedAt, @("yyyy-MM-dd'T'HH:mm:ss'Z'", "yyyy-MM-dd'T'HH:mm:ss.FFFFFFF'Z'"), [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AssumeUniversal, [ref]$parsedTime)) {
            throw 'updatedAt is not a valid UTC timestamp.'
        }
    }
    foreach ($required in @('branch', 'commit', 'policyRevision', 'phase', 'tasks', 'nextAction', 'approvals')) {
        if (-not $state.Contains($required)) { throw "State is missing required field: $required" }
    }
    foreach ($requiredText in @('branch', 'commit', 'policyRevision', 'phase', 'nextAction')) {
        if ($state[$requiredText] -isnot [string] -or [string]::IsNullOrWhiteSpace($state[$requiredText])) {
            throw "State field must be a nonempty string: $requiredText"
        }
    }
    if ($state.tasks -isnot [array]) { throw 'tasks must be an array.' }
    if ($state.approvals -isnot [array]) { throw 'approvals must be an array; approvals are never inferred.' }
    return $state
}

function Test-WorkState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$StateRoot,
        [Parameter(Mandatory)][ValidatePattern('^[A-Za-z0-9_-]{1,128}$')][string]$WorkId
    )

    $paths = Get-StatePath -StateRoot $StateRoot -WorkId $WorkId
    if (-not (Test-Path -LiteralPath $paths.Current -PathType Leaf)) {
        if (Test-Path -LiteralPath $paths.Previous -PathType Leaf) {
            try {
                $previousState = ConvertFrom-WorkState -Path $paths.Previous -WorkId $WorkId
                return [pscustomobject]@{ IsValid = $true; Source = 'previous'; State = $previousState; Error = 'Current state is missing.' }
            }
            catch {
                return [pscustomobject]@{ IsValid = $false; Source = $null; State = $null; Error = "Current state is missing and previous state is invalid: $($_.Exception.Message)" }
            }
        }
        return [pscustomobject]@{ IsValid = $false; Source = $null; State = $null; Error = 'Current state is missing.' }
    }
    try {
        $state = ConvertFrom-WorkState -Path $paths.Current -WorkId $WorkId
        return [pscustomobject]@{ IsValid = $true; Source = 'current'; State = $state; Error = $null }
    }
    catch {
        $currentError = $_.Exception.Message
        if (Test-Path -LiteralPath $paths.Previous -PathType Leaf) {
            try {
                $state = ConvertFrom-WorkState -Path $paths.Previous -WorkId $WorkId
                return [pscustomobject]@{ IsValid = $true; Source = 'previous'; State = $state; Error = "Current state is invalid: $currentError" }
            }
            catch {
                return [pscustomobject]@{ IsValid = $false; Source = $null; State = $null; Error = "Current and previous state are invalid. Current: $currentError Previous: $($_.Exception.Message)" }
            }
        }
        return [pscustomobject]@{ IsValid = $false; Source = $null; State = $null; Error = "Current state is invalid and no previous generation exists: $currentError" }
    }
}

function Enter-StateLock {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path, [int]$TimeoutSeconds = 10)

    $timer = [Diagnostics.Stopwatch]::StartNew()
    while ($timer.Elapsed.TotalSeconds -lt $TimeoutSeconds) {
        try { return [IO.File]::Open($Path, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None) }
        catch [IO.IOException] { Start-Sleep -Milliseconds 50 }
    }
    throw "Timed out waiting for the state lock: $Path"
}

function Set-WorkStateGeneration {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    param(
        [Parameter(Mandatory)][string]$CurrentPath,
        [Parameter(Mandatory)][string]$PreviousPath,
        [Parameter(Mandatory)][string]$TemporaryPath,
        [Parameter(Mandatory)][bool]$ReplaceSupported
    )

    if ($PSCmdlet.ShouldProcess($CurrentPath, 'Replace the current work-state generation')) {
        if ($ReplaceSupported) {
            [IO.File]::Replace($TemporaryPath, $CurrentPath, $PreviousPath, $true)
        }
        else {
            [IO.File]::Copy($CurrentPath, $PreviousPath, $true)
            [IO.File]::Move($TemporaryPath, $CurrentPath, $true)
        }
    }
}

function Initialize-StateStore {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Low')]
    param([Parameter(Mandatory)][string]$RepositoryRoot)

    $repository = [IO.Path]::GetFullPath($RepositoryRoot)
    if (-not (Test-Path -LiteralPath $repository -PathType Container)) { throw 'Repository root must already exist.' }
    $repoItem = Get-Item -LiteralPath $repository -Force
    if (($repoItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw 'Repository root must not be a symbolic link or junction.' }
    $gitRoot = @(& git -C $repository rev-parse --show-toplevel 2>$null) | Select-Object -First 1
    if ([string]::IsNullOrWhiteSpace($gitRoot) -or [IO.Path]::GetFullPath($gitRoot.Trim()) -ine $repository) {
        throw 'State must be initialized at the root of an existing Git working tree.'
    }
    $trackedState = @(& git -C $repository ls-files -- '.codex/state/' 2>$null)
    if ($trackedState.Count -gt 0) { throw 'Existing .codex/state files are tracked; do not remove them automatically.' }
    & git -C $repository check-ignore --quiet --no-index -- '.codex/state/.state-store-ignore-check'
    if ($LASTEXITCODE -ne 0) { throw 'Add .codex/state/ to the repository ignore rules before initializing work state.' }
    $codexRoot = Join-Path $repository '.codex'
    $stateRoot = Join-Path $codexRoot 'state'
    if (Test-Path -LiteralPath $codexRoot) {
        $codexItem = Get-Item -LiteralPath $codexRoot -Force
        if (($codexItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw 'The .codex directory must not be a symbolic link or junction.' }
    }

    if ($PSCmdlet.ShouldProcess($stateRoot, 'Create ignored Codex work-state directory')) {
        $null = New-Item -ItemType Directory -Path $stateRoot -Force
        $rootItem = Get-Item -LiteralPath $stateRoot -Force
        if (($rootItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw 'Created state directory is a symbolic link or junction.' }
    }
    return $stateRoot
}

function Save-WorkState {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'Medium')]
    param(
        [Parameter(Mandatory)][string]$StateRoot,
        [Parameter(Mandatory)][ValidatePattern('^[A-Za-z0-9_-]{1,128}$')][string]$WorkId,
        [Parameter(Mandatory)][System.Collections.IDictionary]$State
    )

    $paths = Get-StatePath -StateRoot $StateRoot -WorkId $WorkId
    if ($State.workId -cne $WorkId) { throw 'State workId does not match the requested work item.' }
    $State.schemaVersion = $script:StateSchemaVersion
    $State.updatedAt = [DateTimeOffset]::UtcNow.ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'", [Globalization.CultureInfo]::InvariantCulture)
    if (-not $State.Contains('approvals')) { $State.approvals = @() }
    if (-not $State.Contains('tasks')) { $State.tasks = @() }

    $lock = Enter-StateLock -Path $paths.Lock
    $temp = Join-Path $paths.Root (".$WorkId." + [guid]::NewGuid().ToString('N') + '.tmp')
    try {
        $null = ConvertFrom-Json -InputObject (ConvertTo-Json -InputObject $State -Depth 32 -Compress) -AsHashtable -ErrorAction Stop
        if ($PSCmdlet.ShouldProcess($paths.Current, 'Atomically save work state')) {
            $json = ConvertTo-Json -InputObject $State -Depth 32
            [IO.File]::WriteAllText($temp, $json + "`n", [Text.UTF8Encoding]::new($false))
            $null = ConvertFrom-WorkState -Path $temp -WorkId $WorkId
            $file = [IO.File]::Open($temp, [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
            try { $file.Flush($true) } finally { $file.Dispose() }
            if (Test-Path -LiteralPath $paths.Current -PathType Leaf) {
                $null = ConvertFrom-WorkState -Path $paths.Current -WorkId $WorkId
                Set-WorkStateGeneration -CurrentPath $paths.Current -PreviousPath $paths.Previous -TemporaryPath $temp -ReplaceSupported ([bool]$IsWindows) -Confirm:$false
            }
            else { [IO.File]::Move($temp, $paths.Current) }
        }
    }
    finally {
        $lock.Dispose()
        if (Test-Path -LiteralPath $temp -PathType Leaf) { Remove-Item -LiteralPath $temp -Force }
    }
}

function Restore-WorkState {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    param(
        [Parameter(Mandatory)][string]$StateRoot,
        [Parameter(Mandatory)][ValidatePattern('^[A-Za-z0-9_-]{1,128}$')][string]$WorkId,
        [Parameter(Mandatory)][string]$VerifiedBranch,
        [Parameter(Mandatory)][string]$VerifiedCommit
    )

    $paths = Get-StatePath -StateRoot $StateRoot -WorkId $WorkId
    if ([string]::IsNullOrWhiteSpace($VerifiedBranch) -or [string]::IsNullOrWhiteSpace($VerifiedCommit)) {
        throw 'Verified Git branch and commit are required before restoration.'
    }

    $repositoryRoot = Split-Path -Parent (Split-Path -Parent $paths.Root)
    $gitRoot = @(& git -C $repositoryRoot rev-parse --show-toplevel 2>$null) | Select-Object -First 1
    $gitBranch = @(& git -C $repositoryRoot branch --show-current 2>$null) | Select-Object -First 1
    $gitCommit = @(& git -C $repositoryRoot rev-parse HEAD 2>$null) | Select-Object -First 1
    if ([string]::IsNullOrWhiteSpace($gitRoot) -or [string]::IsNullOrWhiteSpace($gitBranch) -or [string]::IsNullOrWhiteSpace($gitCommit)) {
        throw 'A repository with an attached branch and commit is required for state restoration.'
    }
    if ([IO.Path]::GetFullPath($gitRoot.Trim()) -ine [IO.Path]::GetFullPath($repositoryRoot) -or $gitBranch.Trim() -cne $VerifiedBranch -or $gitCommit.Trim() -cne $VerifiedCommit) {
        throw 'Verified Git branch/commit do not match the current repository. Recheck working files and Git before restoration.'
    }

    $lock = Enter-StateLock -Path $paths.Lock
    try {
        $status = Test-WorkState -StateRoot $StateRoot -WorkId $WorkId
        if (-not $status.IsValid -or $status.Source -ne 'previous') { throw 'A valid previous generation is no longer available for restoration.' }
        $lockedBranch = @(& git -C $repositoryRoot branch --show-current 2>$null) | Select-Object -First 1
        $lockedCommit = @(& git -C $repositoryRoot rev-parse HEAD 2>$null) | Select-Object -First 1
        if ($lockedBranch.Trim() -cne $VerifiedBranch -or $lockedCommit.Trim() -cne $VerifiedCommit) {
            throw 'Git changed while acquiring the state lock. Recheck working files and Git before restoration.'
        }
        if ($PSCmdlet.ShouldProcess($paths.Current, 'Restore previous state after Git and file verification')) {
            $restored = [ordered]@{}
            foreach ($key in $status.State.Keys) { $restored[$key] = $status.State[$key] }
            $restored.branch = $VerifiedBranch
            $restored.commit = $VerifiedCommit
            $restored.updatedAt = [DateTimeOffset]::UtcNow.ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'", [Globalization.CultureInfo]::InvariantCulture)
            $temp = Join-Path $paths.Root (".$WorkId.restore." + [guid]::NewGuid().ToString('N') + '.tmp')
            try {
                [IO.File]::WriteAllText($temp, (ConvertTo-Json -InputObject $restored -Depth 32) + "`n", [Text.UTF8Encoding]::new($false))
                [IO.File]::Move($temp, $paths.Current, $true)
            }
            finally { if (Test-Path -LiteralPath $temp -PathType Leaf) { Remove-Item -LiteralPath $temp -Force } }
        }
    }
    finally { $lock.Dispose() }
}

Export-ModuleMember -Function Initialize-StateStore, Save-WorkState, Test-WorkState, Restore-WorkState
