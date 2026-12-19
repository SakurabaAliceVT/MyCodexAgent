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

function ConvertTo-ManualTestFullPath {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)

    $fullPath = [IO.Path]::GetFullPath($Path)
    $pathRoot = [IO.Path]::GetPathRoot($fullPath)
    if ($fullPath.Length -gt $pathRoot.Length) {
        return $fullPath.TrimEnd([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar)
    }
    return $pathRoot
}

function Get-ManualTestBaseToken {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)

    $normalizedPath = (ConvertTo-ManualTestFullPath -Path $Path).ToUpperInvariant()
    $bytes = [Text.Encoding]::UTF8.GetBytes($normalizedPath)
    $hash = [Security.Cryptography.SHA256]::HashData($bytes)
    return [Convert]::ToHexString($hash).ToLowerInvariant()
}

Export-ModuleMember -Function Test-ManualTestAclRuleIsUnsafe, ConvertTo-ManualTestFullPath, Get-ManualTestBaseToken
