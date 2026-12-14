Set-StrictMode -Version Latest

function Test-ManualTestAclRuleIsUnsafe {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][Security.AccessControl.FileSystemAccessRule]$Rule,
        [Parameter(Mandatory)][Security.AccessControl.FileSystemRights]$RelevantRights
    )

    if ($Rule.AccessControlType -ne [Security.AccessControl.AccessControlType]::Allow) { return $false }

    $inheritanceFlags = [Security.AccessControl.InheritanceFlags]::ContainerInherit -bor
        [Security.AccessControl.InheritanceFlags]::ObjectInherit
    $appliesToChildren = ($Rule.InheritanceFlags -band $inheritanceFlags) -ne 0
    $appliesToCurrentDirectory = ($Rule.PropagationFlags -band [Security.AccessControl.PropagationFlags]::InheritOnly) -eq 0
    if (-not $appliesToCurrentDirectory -and -not $appliesToChildren) { return $false }

    return ($Rule.FileSystemRights -band $RelevantRights) -ne 0
}

Export-ModuleMember -Function Test-ManualTestAclRuleIsUnsafe
