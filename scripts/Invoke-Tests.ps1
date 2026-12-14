[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
Import-Module -Name (Join-Path $PSScriptRoot 'TestRunner.psm1') -Force

function Invoke-TestsEntryPoint {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][scriptblock]$Runner,
        [string]$InvocationName = 'process',
        [switch]$ReturnExitCode,
        [scriptblock]$ExitAction
    )

    if ($InvocationName -eq '.') { return }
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

$runner = { param($scriptsDirectory) Invoke-RepositoryTestRunner -ScriptsDirectory $scriptsDirectory }
Invoke-TestsEntryPoint -Runner $runner -InvocationName $MyInvocation.InvocationName -ExitAction { param($code) exit $code }
