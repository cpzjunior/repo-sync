function Sync-Repo {
    <#
    .SYNOPSIS
        Runs `git pull` in every Git repository in a folder.

    .DESCRIPTION
        Pulls are fast-forward only by default (`git pull --ff-only`): a
        repository whose local branch has diverged from the server is reported
        as Failed and left untouched, so nothing is ever merged behind your back.

        Repositories in detached HEAD, without commits or without an upstream
        branch are skipped. git never prompts for credentials: a repository
        that needs them fails instead of hanging the run.

        Prints one colored line per repository and a summary. Use -PassThru to
        also get result objects, or -Quiet to print nothing.

    .PARAMETER Path
        Folder(s) containing repositories, or repositories themselves.
        Defaults to $env:REPOSYNC_PATH, or the current folder.
        Accepts output from Get-RepoStatus through the pipeline.

    .PARAMETER Depth
        How many folder levels to search below Path. Default 1 (direct subfolders).

    .PARAMETER Include
        Only repositories whose name matches one of these wildcards.

    .PARAMETER Exclude
        Skip repositories whose name matches one of these wildcards.

    .PARAMETER AllowMerge
        Use a plain `git pull` (may create merge commits or rebase, following
        your git configuration) instead of `git pull --ff-only`.

    .PARAMETER SkipDirty
        Skip repositories with staged, modified or conflicted files.
        Untracked files do not count.

    .PARAMETER ThrottleLimit
        How many repositories to pull at the same time. Default 8.

    .PARAMETER TimeoutSeconds
        Abort a pull that takes longer than this. 0 = no limit. Default 300.

    .PARAMETER PassThru
        Output a result object for each repository.

    .PARAMETER Quiet
        Do not print progress lines or the summary.

    .EXAMPLE
        Sync-Repo

        Pulls every repository below the current folder.

    .EXAMPLE
        rsp

        Same as Sync-Repo, using the command alias.

    .EXAMPLE
        rsp -s -x 'legacy-*'

        Same as Sync-Repo -SkipDirty -Exclude 'legacy-*', using the aliases.

    .EXAMPLE
        Get-RepoStatus -Fetch | Where-Object Behind -gt 0 | Sync-Repo

        Pulls only the repositories that are behind.

    .EXAMPLE
        Sync-Repo -Exclude 'legacy-*' -SkipDirty -WhatIf

        Shows which repositories would be pulled.
    #>
    [CmdletBinding(SupportsShouldProcess)]
    [Alias('rsp')]
    [OutputType('RepoSync.SyncResult')]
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

        [switch]$AllowMerge,

        [Alias('s')]
        [switch]$SkipDirty,

        [ValidateRange(1, 64)]
        [int]$ThrottleLimit = 8,

        [ValidateRange(0, 3600)]
        [int]$TimeoutSeconds = 300,

        [switch]$PassThru,

        [Alias('q')]
        [switch]$Quiet
    )

    begin {
        $paths = New-Object System.Collections.Generic.List[string]
    }

    process {
        foreach ($p in $Path) { if ($p) { $paths.Add($p) } }
    }

    end {
        if ($paths.Count -eq 0) { $paths.AddRange([string[]]@(Get-DefaultRepoPath)) }

        $found = @(Find-GitRepository -Path $paths -Depth $Depth -Include $Include -Exclude $Exclude)
        if ($found.Count -eq 0) {
            Write-Warning "No Git repositories found in: $($paths -join ', ')"
            return
        }

        $action = if ($AllowMerge) { 'git pull' } else { 'git pull --ff-only' }
        $repos = @($found | Where-Object { $PSCmdlet.ShouldProcess($_.Path, $action) })
        if ($repos.Count -eq 0) { return }

        $nameWidth = [Math]::Min(40, [Math]::Max(10, ($repos | ForEach-Object { $_.Name.Length } | Measure-Object -Maximum).Maximum))
        $counts = @{ Updated = 0; UpToDate = 0; Skipped = 0; Failed = 0 }
        $options = @{
            AllowMerge     = [bool]$AllowMerge
            SkipDirty      = [bool]$SkipDirty
            TimeoutSeconds = $TimeoutSeconds
        }

        Invoke-RepoParallel -InputObject $repos -ScriptBlock $script:SyncWorker -Options $options `
            -ThrottleLimit $ThrottleLimit -FunctionName $script:WorkerFunctions |
            ForEach-Object {
                $result = $_
                $counts[$result.Status]++
                foreach ($line in $result.Output) { Write-Verbose "[$($result.Repo)] $line" }
                if (-not $Quiet) { Write-SyncResult -Result $result -NameWidth $nameWidth }
                if ($PassThru) { $result }
            }

        if (-not $Quiet) {
            $summary = '{0} repositories: {1} updated, {2} up to date, {3} skipped, {4} failed' -f
                $repos.Count, $counts.Updated, $counts.UpToDate, $counts.Skipped, $counts.Failed
            $color = if ($counts.Failed -gt 0) { 'Red' } elseif ($counts.Skipped -gt 0) { 'Yellow' } else { 'Green' }
            Write-Host ''
            Write-Host $summary -ForegroundColor $color
        }
    }
}

