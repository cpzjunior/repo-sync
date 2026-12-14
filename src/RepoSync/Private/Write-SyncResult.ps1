function Write-SyncResult {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        $Result,

        [int]$NameWidth = 30
    )

    $label, $color = switch ($Result.Status) {
        'Updated'  { 'UPDATED', 'Green' }
        'UpToDate' { 'OK', 'DarkGray' }
        'Skipped'  { 'SKIPPED', 'Yellow' }
        default    { 'FAILED', 'Red' }
    }

    $name = [string]$Result.Repo
    if ($name.Length -gt $NameWidth) { $name = $name.Substring(0, $NameWidth - 1) + '~' }
    $branch = if ($Result.Branch) { [string]$Result.Branch } else { '-' }

    $line = "{0,-8} {1} {2,-20} {3}" -f $label, $name.PadRight($NameWidth), $branch, $Result.Message
    Write-Host $line -ForegroundColor $color
}
