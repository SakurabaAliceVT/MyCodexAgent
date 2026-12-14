Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot 'StateStore.psm1') -Force

function ConvertTo-StateHookResponse {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][bool]$Continue,
        [Parameter(Mandatory)][string]$Message
    )

    return [ordered]@{
        continue = $Continue
        stopReason = $Message
        systemMessage = $Message
    }
}

function Test-StateHookStatePath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Repository,
        [Parameter(Mandatory)][string]$StateRoot
    )

    $relativeStateRoot = [IO.Path]::GetRelativePath([IO.Path]::GetFullPath($Repository), [IO.Path]::GetFullPath($StateRoot))
    return ($relativeStateRoot -replace '\\', '/') -ceq '.codex/state'
}

function Assert-StateHookStatePath {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Repository,
        [Parameter(Mandatory)][string]$StateRoot
    )

    if (-not (Test-StateHookStatePath -Repository $Repository -StateRoot $StateRoot)) {
        throw 'State path escaped the repository.'
    }
}

function Invoke-StateHookValidation {
    [CmdletBinding()]
    param([Parameter(Mandatory)][System.Collections.IDictionary]$HookEvent)

    try {
        foreach ($key in @('session_id', 'cwd', 'hook_event_name')) {
            if ([string]::IsNullOrWhiteSpace([string]$HookEvent[$key])) {
                throw "Hook input is missing $key."
            }
        }

        $workId = [string]$HookEvent.session_id
        if ($workId -notmatch '^[A-Za-z0-9_-]{1,128}$') {
            throw 'Session ID has an unsupported format.'
        }

        $repositoryLines = @(& git -C ([string]$HookEvent.cwd) rev-parse --show-toplevel 2>$null)
        $repository = $repositoryLines | Select-Object -First 1
        if ([string]::IsNullOrWhiteSpace($repository)) {
            throw 'Cannot resolve repository root using read-only Git inspection.'
        }

        $repository = [IO.Path]::GetFullPath($repository.Trim())
        $stateRoot = Join-Path $repository '.codex/state'
        $source = if ($HookEvent.Contains('source')) { [string]$HookEvent['source'] } else { '' }
        $isFreshStartup = $HookEvent.hook_event_name -ceq 'SessionStart' -and $source -ceq 'startup'
        Assert-StateHookStatePath -Repository $repository -StateRoot $stateRoot

        $trackedState = @(& git -C $repository ls-files -- '.codex/state/' 2>$null)
        if ($trackedState.Count -gt 0) {
            throw 'State directory must not be tracked by Git.'
        }

        & git -C $repository check-ignore --quiet --no-index -- (".codex/state/$workId.json")
        if ($LASTEXITCODE -ne 0) {
            throw 'State files must be ignored by Git before the hook can inspect them.'
        }

        if (-not (Test-Path -LiteralPath $stateRoot -PathType Container)) {
            if (-not $isFreshStartup) {
                throw 'State directory is missing. Resume and compaction events require explicit state recovery.'
            }

            $stateRoot = Initialize-StateStore -RepositoryRoot $repository -Confirm:$false
        }

        $status = Test-WorkState -StateRoot $stateRoot -WorkId $workId
        if (-not $status.IsValid -and $isFreshStartup -and $status.Error -ceq 'Current state is missing.' -and -not (Test-Path -LiteralPath (Join-Path $stateRoot "$workId.previous.json"))) {
            $branchLines = @(& git -C $repository branch --show-current 2>$null)
            $branchExitCode = $LASTEXITCODE
            $branch = $branchLines | Select-Object -First 1
            $commitLines = @(& git -C $repository rev-parse HEAD 2>$null)
            $commitExitCode = $LASTEXITCODE
            $commit = $commitLines | Select-Object -First 1
            if ($branchExitCode -ne 0 -or $commitExitCode -ne 0 -or [string]::IsNullOrWhiteSpace($branch) -or [string]::IsNullOrWhiteSpace($commit)) {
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

        if (-not $status.IsValid) {
            throw $status.Error
        }
        if ($status.Source -eq 'previous') {
            throw 'Current state is damaged; previous generation is readable. Verify working files and Git, then request explicit restoration.'
        }

        return ConvertTo-StateHookResponse -Continue $true -Message 'Work state structure and schema are valid.'
    }
    catch {
        return ConvertTo-StateHookResponse -Continue $false -Message ("Work state check failed: " + $_.Exception.Message)
    }
}

function Invoke-StateHookProtocol {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][scriptblock]$ReadInput,
        [Parameter(Mandatory)][scriptblock]$WriteOutput
    )

    try {
        $rawInput = & $ReadInput
        $hookEvent = ConvertFrom-Json -InputObject $rawInput -AsHashtable -Depth 16 -ErrorAction Stop
        if ($hookEvent -isnot [System.Collections.IDictionary]) {
            throw 'Hook input must be a JSON object.'
        }

        $response = Invoke-StateHookValidation -HookEvent $hookEvent
    }
    catch {
        $response = ConvertTo-StateHookResponse -Continue $false -Message ("Work state check failed: " + $_.Exception.Message)
    }

    & $WriteOutput ($response | ConvertTo-Json -Compress)
    return 0
}

Export-ModuleMember -Function Invoke-StateHookValidation, Invoke-StateHookProtocol, ConvertTo-StateHookResponse
