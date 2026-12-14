Set-StrictMode -Version Latest

function Test-ManualTestAclRuleIsUnsafe {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][Security.AccessControl.FileSystemAccessRule]$Rule,
        [Parameter(Mandatory)][Security.AccessControl.FileSystemRights]$RelevantRights
    )

    if ($Rule.AccessControlType -ne [Security.AccessControl.AccessControlType]::Allow) { return $false }
    if (($Rule.FileSystemRights -band $RelevantRights) -eq 0) { return $false }

    $inheritanceFlags = [Security.AccessControl.InheritanceFlags]::ContainerInherit -bor
        [Security.AccessControl.InheritanceFlags]::ObjectInherit
    $appliesToChildren = ($Rule.InheritanceFlags -band $inheritanceFlags) -ne 0
    $appliesToCurrentDirectory = ($Rule.PropagationFlags -band [Security.AccessControl.PropagationFlags]::InheritOnly) -eq 0

    return $appliesToCurrentDirectory -or $appliesToChildren
}

Export-ModuleMember -Function Test-ManualTestAclRuleIsUnsafe
