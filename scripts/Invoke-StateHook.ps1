[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
Import-Module -Name (Join-Path $PSScriptRoot 'StateStore.psm1') -Force
Import-Module -Name (Join-Path $PSScriptRoot 'StateHook.psm1') -Force

$null = Invoke-StateHookProtocol -ReadInput { [Console]::In.ReadToEnd() } -WriteOutput { param($line) [Console]::Out.WriteLine($line) }
exit 0
