function Get-DefaultRepoPath {
    <#
    .SYNOPSIS
        Folder(s) to search when -Path is not given: $env:REPOSYNC_PATH if set
        (several folders separated by ';' on Windows or ':' elsewhere),
        otherwise the current folder.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param()

    if ($env:REPOSYNC_PATH) {
        return @($env:REPOSYNC_PATH -split [regex]::Escape([string][System.IO.Path]::PathSeparator) | Where-Object { $_ })
    }
    @((Get-Location -PSProvider FileSystem).ProviderPath)
}

function Test-GitRepository {
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][string]$Path)

    Test-Path -LiteralPath (Join-Path $Path '.git')
}

function Find-GitRepository {
    <#
    .SYNOPSIS
        Finds Git repositories in the given folders.
    .DESCRIPTION
        A folder that is itself a repository is returned as is. Otherwise its
        subfolders are searched down to -Depth levels. The search never goes
        inside a repository (nested repositories and submodules are skipped).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string[]]$Path,

        [int]$Depth = 1,

        [string[]]$Include,

        [string[]]$Exclude
    )

    $isWindows = $env:OS -eq 'Windows_NT'
    $comparer = if ($isWindows) { [System.StringComparer]::OrdinalIgnoreCase } else { [System.StringComparer]::Ordinal }
    $seen = New-Object 'System.Collections.Generic.HashSet[string]' -ArgumentList $comparer
    $found = New-Object System.Collections.Generic.List[object]

    foreach ($root in $Path) {
        $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($root)
        if (-not (Test-Path -LiteralPath $full -PathType Container)) {
            Write-Error -Message "Folder not found: $root" -Category ObjectNotFound -TargetObject $root
            continue
        }
        $full = (Get-Item -LiteralPath $full -Force).FullName.TrimEnd('\', '/')
        if ($full -eq '') { $full = [System.IO.Path]::GetPathRoot($root) }

        $queue = New-Object System.Collections.Generic.Queue[object]
        $queue.Enqueue([pscustomobject]@{ Path = $full; Level = 0 })

        while ($queue.Count -gt 0) {
            $item = $queue.Dequeue()

            if (Test-GitRepository -Path $item.Path) {
                $leaf = Split-Path -Path $item.Path -Leaf
                $relative = $item.Path.Substring($full.Length).TrimStart('\', '/') -replace '\\', '/'
                $name = if ($relative) { $relative } else { $leaf }

                $included = (-not $Include) -or @($Include | Where-Object { $leaf -like $_ -or $name -like $_ }).Count -gt 0
                $excluded = $Exclude -and @($Exclude | Where-Object { $leaf -like $_ -or $name -like $_ }).Count -gt 0

                if ($included -and -not $excluded -and $seen.Add($item.Path)) {
                    $found.Add([pscustomobject]@{ Name = $name; Path = $item.Path })
                }
                continue
            }

            if ($item.Level -ge $Depth) { continue }

            $children = Get-ChildItem -LiteralPath $item.Path -Directory -Force -ErrorAction SilentlyContinue |
                Sort-Object -Property Name
            foreach ($child in $children) {
                $queue.Enqueue([pscustomobject]@{ Path = $child.FullName; Level = $item.Level + 1 })
            }
        }
    }

    $found | Sort-Object -Property Name
}
