function Get-RepoStatus {
    <#
    .SYNOPSIS
        Shows the state of every Git repository in a folder.

    .DESCRIPTION
        For each repository: current branch, commits ahead/behind its upstream,
        and how many files are staged, modified (not staged), untracked
        (neither added nor ignored) or in conflict. Nothing is changed.

        Use -Fetch to update remote-tracking branches first, so that "Behind"
        reflects what is on the server right now.

    .PARAMETER Path
        Folder(s) containing repositories, or repositories themselves.
        Defaults to $env:REPOSYNC_PATH, or the current folder.

    .PARAMETER Depth
        How many folder levels to search below Path. Default 1 (direct subfolders).

    .PARAMETER Include
        Only repositories whose name matches one of these wildcards.

    .PARAMETER Exclude
        Skip repositories whose name matches one of these wildcards.

    .PARAMETER Fetch
        Run `git fetch --prune` in each repository before reading its status.

    .PARAMETER ThrottleLimit
        How many repositories to process at the same time. Default 8.

    .PARAMETER TimeoutSeconds
        Abort a fetch that takes longer than this. 0 = no limit. Default 120.

    .EXAMPLE
        Get-RepoStatus

        Status of every repository below the current folder.

    .EXAMPLE
        rs -f

        Same as Get-RepoStatus -Fetch, using the command and parameter aliases.

    .EXAMPLE
        Get-RepoStatus -Fetch | Where-Object Behind -gt 0

        Repositories that have new commits on the server.

    .EXAMPLE
        Get-RepoStatus | Where-Object { -not $_.Clean }

        Repositories with any local change, including untracked files.
    #>
    [CmdletBinding()]
    [Alias('rs')]
    [OutputType('RepoSync.Status')]
    param(
        [Parameter(Position = 0, ValueFromPipeline, ValueFromPipelineByPropertyName)]
        [Alias('FullName')]
        [string[]]$Path,

        [Alias('d')]
        [ValidateRange(0, 10)]
        [int]$Depth = 1,

        [string[]]$Include,

        [Alias('x')]
        [string[]]$Exclude,

        [Alias('f')]
        [switch]$Fetch,

        [ValidateRange(1, 64)]
        [int]$ThrottleLimit = 8,

        [ValidateRange(0, 3600)]
        [int]$TimeoutSeconds = 120
    )

    begin {
        $paths = New-Object System.Collections.Generic.List[string]
    }

    process {
        foreach ($p in $Path) { if ($p) { $paths.Add($p) } }
    }

    end {
        if ($paths.Count -eq 0) { $paths.AddRange([string[]]@(Get-DefaultRepoPath)) }

        $repos = @(Find-GitRepository -Path $paths -Depth $Depth -Include $Include -Exclude $Exclude)
        if ($repos.Count -eq 0) {
            Write-Warning "No Git repositories found in: $($paths -join ', ')"
            return
        }

        $options = @{
            Fetch          = [bool]$Fetch
            TimeoutSeconds = $TimeoutSeconds
        }
        Invoke-RepoParallel -InputObject $repos -ScriptBlock $script:StatusWorker -Options $options `
            -ThrottleLimit $ThrottleLimit -FunctionName $script:WorkerFunctions
    }
}
