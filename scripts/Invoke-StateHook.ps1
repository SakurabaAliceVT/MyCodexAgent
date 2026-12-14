[CmdletBinding()]
param()

function Invoke-StateHookConsole {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][scriptblock]$ReadInput,
        [Parameter(Mandatory)][scriptblock]$WriteOutput
    )

    Import-Module -Name (Join-Path $PSScriptRoot 'StateHook.psm1') -ErrorAction Stop
    $null = Invoke-StateHookProtocol -ReadInput $ReadInput -WriteOutput $WriteOutput
    return 0
}

function Invoke-StateHookEntry {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$InvocationName,
        [Parameter()][scriptblock]$ReadInput = { [Console]::In.ReadToEnd() },
        [Parameter()][scriptblock]$WriteOutput = { param($line) [Console]::Out.WriteLine($line) }
    )

    if ($InvocationName -eq '.') { return 0 }
    $ErrorActionPreference = 'Stop'
    $exitCode = Invoke-StateHookConsole -ReadInput $ReadInput -WriteOutput $WriteOutput
    return $exitCode
}

$null = Invoke-StateHookEntry -InvocationName $MyInvocation.InvocationName
