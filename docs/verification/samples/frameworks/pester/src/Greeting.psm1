function Get-Greeting {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Name)

    if ([string]::IsNullOrWhiteSpace($Name)) {
        throw 'Name must contain a non-whitespace character.'
    }

    return "Hello, $Name"
}

Export-ModuleMember -Function Get-Greeting
