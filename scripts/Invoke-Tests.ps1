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

if ($MyInvocation.InvocationName -ne '.') {
    $runner = { param($scriptsDirectory) Invoke-RepositoryTestRunner -ScriptsDirectory $scriptsDirectory }
    Invoke-TestsCli -Runner $runner -ExitAction { param($code) exit $code }
}
