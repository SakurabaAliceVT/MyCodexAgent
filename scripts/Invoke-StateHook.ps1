[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$modulePath = Join-Path $PSScriptRoot 'StateStore.psm1'
Import-Module -Name $modulePath -Force

function Write-HookResult {
    param([bool]$Continue, [string]$Message)
    $result = [ordered]@{ continue = $Continue; stopReason = $Message; systemMessage = $Message }
    [Console]::Out.WriteLine((ConvertTo-Json -InputObject $result -Compress))
}

try {
    $rawInput = [Console]::In.ReadToEnd()
    $hookEvent = ConvertFrom-Json -InputObject $rawInput -AsHashtable -Depth 16 -ErrorAction Stop
    if ($hookEvent -isnot [System.Collections.IDictionary]) { throw 'Hook input must be a JSON object.' }
    foreach ($key in @('session_id', 'cwd', 'hook_event_name')) {
        if ([string]::IsNullOrWhiteSpace([string]$hookEvent[$key])) { throw "Hook input is missing $key." }
    }
    $workId = [string]$hookEvent.session_id
    if ($workId -notmatch '^[A-Za-z0-9_-]{1,128}$') { throw 'Session ID has an unsupported format.' }

    $repositoryLines = @(& git -C ([string]$hookEvent.cwd) rev-parse --show-toplevel 2>$null)
    $repository = $repositoryLines | Select-Object -First 1
    if ([string]::IsNullOrWhiteSpace($repository)) { throw 'Cannot resolve repository root using read-only Git inspection.' }
    $repository = [IO.Path]::GetFullPath($repository.Trim())
    $stateRoot = Join-Path $repository '.codex/state'
    $isFreshStartup = $hookEvent.hook_event_name -ceq 'SessionStart' -and [string]$hookEvent.source -ceq 'startup'
    $relativeStateRoot = [IO.Path]::GetRelativePath($repository, [IO.Path]::GetFullPath($stateRoot))
    if (($relativeStateRoot -replace '\\', '/') -cne '.codex/state') { throw 'State path escaped the repository.' }

    $trackedState = @(& git -C $repository ls-files -- '.codex/state/' 2>$null)
    if ($trackedState.Count -gt 0) {
        throw 'State directory must not be tracked by Git.'
    }
    & git -C $repository check-ignore --quiet --no-index -- (".codex/state/$workId.json")
    if ($LASTEXITCODE -ne 0) { throw 'State files must be ignored by Git before the hook can inspect them.' }
    if (-not (Test-Path -LiteralPath $stateRoot -PathType Container)) {
        if (-not $isFreshStartup) { throw 'State directory is missing. Resume and compaction events require explicit state recovery.' }
        $stateRoot = Initialize-StateStore -RepositoryRoot $repository -Confirm:$false
    }

    $status = Test-WorkState -StateRoot $stateRoot -WorkId $workId
    if (-not $status.IsValid -and $isFreshStartup -and $status.Error -ceq 'Current state is missing.' -and -not (Test-Path -LiteralPath (Join-Path $stateRoot "$workId.previous.json"))) {
        $branch = @(& git -C $repository branch --show-current 2>$null) | Select-Object -First 1
        $commit = @(& git -C $repository rev-parse HEAD 2>$null) | Select-Object -First 1
        if ([string]::IsNullOrWhiteSpace($branch) -or [string]::IsNullOrWhiteSpace($commit)) {
            throw 'A new session needs an attached Git branch and commit before its initial state can be recorded.'
        }
        $initialState = [ordered]@{
            workId = $workId
            branch = $branch.Trim()
            commit = $commit.Trim()
            policyRevision = $commit.Trim()
            phase = 'initialized'
            tasks = @()
            nextAction = 'Record the task, constraints, and verified approvals before work.'
            approvals = @()
        }
        Save-WorkState -StateRoot $stateRoot -WorkId $workId -State $initialState -Confirm:$false
        $status = Test-WorkState -StateRoot $stateRoot -WorkId $workId
    }
    if (-not $status.IsValid) { throw $status.Error }
    if ($status.Source -eq 'previous') {
        throw 'Current state is damaged; previous generation is readable. Verify working files and Git, then request explicit restoration.'
    }
    Write-HookResult -Continue $true -Message 'Work state structure and schema are valid.'
    exit 0
}
catch {
    Write-HookResult -Continue $false -Message ("Work state check failed: " + $_.Exception.Message)
    exit 0
}
