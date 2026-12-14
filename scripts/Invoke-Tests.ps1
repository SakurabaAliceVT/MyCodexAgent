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
    if ($ExitAction) {
        & $ExitAction $exitCode
    }
    else {
        exit $exitCode
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    $runner = { param($scriptsDirectory) Invoke-RepositoryTestRunner -ScriptsDirectory $scriptsDirectory }
    Invoke-TestsEntryPoint -Runner $runner -ExitAction { param($code) exit $code }
}
