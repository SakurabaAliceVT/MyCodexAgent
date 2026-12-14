[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
Import-Module -Name (Join-Path $PSScriptRoot 'TestRunner.psm1') -Force
$exitCode = Invoke-RepositoryTestRunner -ScriptsDirectory $PSScriptRoot
exit $exitCode
