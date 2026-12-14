[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
Import-Module -Name (Join-Path $PSScriptRoot 'TestRunner.psm1') -Force

function Invoke-TestsEntryPoint {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][scriptblock]$Runner,
        [switch]$ReturnExitCode,
        [scriptblock]$ExitAction
    )

    $exitCode = & $Runner $PSScriptRoot
    if ($exitCode -isnot [int] -or $exitCode -lt 0) {
        throw 'The test runner must return a nonnegative integer exit code.'
    }
    if ($ReturnExitCode) {
        return $exitCode
    }
    if (-not $ExitAction) { throw 'An exit action is required when the entry point controls process termination.' }
    & $ExitAction $exitCode
}

function Invoke-TestsCli {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][scriptblock]$Runner,
        [switch]$ReturnExitCode,
        [scriptblock]$ExitAction
    )

    Invoke-TestsEntryPoint -Runner $Runner -ReturnExitCode:$ReturnExitCode -ExitAction $ExitAction
}

function Invoke-TestsMain {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$InvocationName,
        [scriptblock]$Runner,
        [switch]$ReturnExitCode,
        [scriptblock]$ExitAction
    )

    if ($InvocationName -eq '.') { return 0 }
    if (-not $Runner) { $Runner = { param($scriptsDirectory) Invoke-RepositoryTestRunner -ScriptsDirectory $scriptsDirectory } }
    if (-not $ExitAction -and -not $ReturnExitCode) { throw 'An exit action is required when the entry point controls process termination.' }
    Invoke-TestsCli -Runner $Runner -ReturnExitCode:$ReturnExitCode -ExitAction $ExitAction
}

function Request-TestsProcessExitCode {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateRange(0, 255)][int]$Code,
        [Parameter(Mandatory)][object]$HostAdapter
    )

    $HostAdapter.SetShouldExit($Code)
}

function Invoke-TestsFileEntry {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$InvocationName,
        [Parameter(Mandatory)][object]$HostAdapter,
        [scriptblock]$Runner
    )

    if ($InvocationName -eq '.') { return 0 }
    $parameters = @{ InvocationName = $InvocationName; ReturnExitCode = $true }
    if ($Runner) { $parameters.Runner = $Runner }
    $code = Invoke-TestsMain @parameters
    Request-TestsProcessExitCode -Code $code -HostAdapter $HostAdapter
    return $code
}

$null = Invoke-TestsFileEntry -InvocationName $MyInvocation.InvocationName -HostAdapter $Host
