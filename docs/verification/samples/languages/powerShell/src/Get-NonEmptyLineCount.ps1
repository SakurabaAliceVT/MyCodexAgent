function Get-NonEmptyLineCount {
    [CmdletBinding()]
    [OutputType([int])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [AllowEmptyString()]
        [AllowNull()]
        [string[]]$Lines
    )

    $Count = 0
    foreach ($Line in $Lines) {
        if (-not [string]::IsNullOrWhiteSpace($Line)) {
            $Count++
        }
    }

    return $Count
}
