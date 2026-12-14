function ConvertFrom-GitQuotedPath {
    <#
    .SYNOPSIS
        Undoes git's C-style quoting of paths ("a\tb", "\303\251" ...).
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()][AllowEmptyString()][string]$Path)

    if ([string]::IsNullOrEmpty($Path) -or $Path.Length -lt 2 -or
        $Path[0] -ne '"' -or $Path[$Path.Length - 1] -ne '"') {
        return $Path
    }

    $inner = $Path.Substring(1, $Path.Length - 2)
    $utf8 = [System.Text.Encoding]::UTF8
    $bytes = New-Object System.Collections.Generic.List[byte]
    $backslash = [char]92
    $i = 0
    while ($i -lt $inner.Length) {
        $next = $inner.IndexOf($backslash, $i)
        if ($next -lt 0) {
            $bytes.AddRange($utf8.GetBytes($inner.Substring($i)))
            break
        }
        if ($next -gt $i) {
            $bytes.AddRange($utf8.GetBytes($inner.Substring($i, $next - $i)))
        }
        $i = $next
        if ($i + 1 -ge $inner.Length) {
            $bytes.Add(92)
            break
        }

        $escape = [string]$inner[$i + 1]
        if ($escape -match '^[0-7]$' -and $i + 3 -lt $inner.Length -and
            $inner.Substring($i + 1, 3) -match '^[0-7]{3}$') {
            $bytes.Add([Convert]::ToByte($inner.Substring($i + 1, 3), 8))
            $i += 4
            continue
        }

        $text = switch -CaseSensitive ($escape) {
            'n' { "`n" }
            't' { "`t" }
            'r' { "`r" }
            'a' { [string][char]7 }
            'b' { [string][char]8 }
            'f' { [string][char]12 }
            'v' { [string][char]11 }
            default { $escape }
        }
        $bytes.AddRange($utf8.GetBytes($text))
        $i += 2
    }

    $utf8.GetString($bytes.ToArray())
}

function Get-GitChangeName {
    [CmdletBinding()]
    [OutputType([string])]
    param([string]$Code)

    switch -CaseSensitive ($Code) {
        'M' { 'Modified' }
        'T' { 'TypeChanged' }
        'A' { 'Added' }
        'D' { 'Deleted' }
        'R' { 'Renamed' }
        'C' { 'Copied' }
        'U' { 'Unmerged' }
        default { 'Changed' }
    }
}

function New-GitStatusEntry {
    [CmdletBinding()]
    param(
        [string]$State,
        [string]$Change,
        [string]$File,
        [AllowNull()][string]$OriginalFile
    )

    [pscustomobject]@{
        State        = $State
        Change       = $Change
        File         = $File
        OriginalFile = if ($OriginalFile) { $OriginalFile } else { $null }
    }
}

function ConvertFrom-GitPorcelainV2 {
    <#
    .SYNOPSIS
        Parses the output of `git status --porcelain=v2 --branch`.
    .OUTPUTS
        One object with branch information and an Entries list. A file that
        is both staged and modified yields two entries (State Staged and
        State Modified), mirroring the sections of `git status`.
    #>
    [CmdletBinding()]
    param(
        [AllowNull()]
        [AllowEmptyCollection()]
        [AllowEmptyString()]
        [string[]]$Line
    )

    $entries = New-Object System.Collections.Generic.List[object]
    $result = [pscustomobject]@{
        Oid      = $null
        Branch   = $null
        Detached = $false
        Upstream = $null
        Ahead    = $null
        Behind   = $null
        Entries  = $entries
    }

    foreach ($l in $Line) {
        if ([string]::IsNullOrEmpty($l)) { continue }

        if ($l.StartsWith('# ')) {
            $key, $value = $l.Substring(2) -split ' ', 2
            if ($key -eq 'branch.oid') {
                $result.Oid = $value
            }
            elseif ($key -eq 'branch.head') {
                if ($value -eq '(detached)') { $result.Detached = $true }
                else { $result.Branch = $value }
            }
            elseif ($key -eq 'branch.upstream') {
                $result.Upstream = $value
            }
            elseif ($key -eq 'branch.ab' -and $value -match '^\+(\d+) -(\d+)$') {
                $result.Ahead = [int]$Matches[1]
                $result.Behind = [int]$Matches[2]
            }
            continue
        }

        $xy = $null
        $file = $null
        $original = $null

        if ($l.StartsWith('1 ')) {
            # 1 <XY> <sub> <mH> <mI> <mW> <hH> <hI> <path>
            $fields = $l -split ' ', 9
            $xy = $fields[1]
            $file = ConvertFrom-GitQuotedPath $fields[8]
        }
        elseif ($l.StartsWith('2 ')) {
            # 2 <XY> <sub> <mH> <mI> <mW> <hH> <hI> <X><score> <path><TAB><origPath>
            $fields = $l -split ' ', 10
            $xy = $fields[1]
            $paths = $fields[9] -split "`t", 2
            $file = ConvertFrom-GitQuotedPath $paths[0]
            if ($paths.Count -gt 1) { $original = ConvertFrom-GitQuotedPath $paths[1] }
        }
        elseif ($l.StartsWith('u ')) {
            # u <XY> <sub> <m1> <m2> <m3> <mW> <h1> <h2> <h3> <path>
            $fields = $l -split ' ', 11
            $entries.Add((New-GitStatusEntry -State 'Conflict' -Change 'Unmerged' -File (ConvertFrom-GitQuotedPath $fields[10])))
            continue
        }
        elseif ($l.StartsWith('? ')) {
            $entries.Add((New-GitStatusEntry -State 'Untracked' -Change 'New' -File (ConvertFrom-GitQuotedPath $l.Substring(2))))
            continue
        }
        else {
            # '!' (ignored) or anything unknown.
            continue
        }

        $indexCode = [string]$xy[0]
        $workCode = [string]$xy[1]
        if ($indexCode -ne '.') {
            $entries.Add((New-GitStatusEntry -State 'Staged' -Change (Get-GitChangeName $indexCode) -File $file -OriginalFile $original))
        }
        if ($workCode -ne '.') {
            $entries.Add((New-GitStatusEntry -State 'Modified' -Change (Get-GitChangeName $workCode) -File $file))
        }
    }

    $result
}

function Get-GitStatusInfo {
    <#
    .SYNOPSIS
        Runs `git status --porcelain=v2 --branch` in a repository and parses it.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [switch]$ExpandDirectories
    )

    $untracked = if ($ExpandDirectories) { 'all' } else { 'normal' }
    $git = Invoke-Git -Path $Path -Argument @(
        '-c', 'core.quotePath=false',
        'status', '--porcelain=v2', '--branch', "--untracked-files=$untracked"
    )
    if ($git.ExitCode -ne 0) {
        throw (Get-GitFailureMessage -ErrorLine $git.Error)
    }
    ConvertFrom-GitPorcelainV2 -Line $git.Output
}
