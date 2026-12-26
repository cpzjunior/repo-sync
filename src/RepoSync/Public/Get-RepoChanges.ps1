function Get-RepoChanges {
    <#
    .SYNOPSIS
        Lists uncommitted files in every Git repository in a folder.

    .DESCRIPTION
        Lists files that are staged, modified (not staged), untracked (neither
        added nor ignored) or in conflict. A file that is both staged and
        modified again afterwards appears twice, once for each state.

        With -SuggestIgnore, looks only at untracked files and sorts them in
        two groups: "Ignore" (looks like build output, caches or IDE files;
        the suggested .gitignore pattern is shown) and "Review" (probably a
        file you forgot to commit).

    .PARAMETER Path
        Folder(s) containing repositories, or repositories themselves.
        Defaults to $env:REPOSYNC_PATH, or the current folder.

    .PARAMETER Depth
        How many folder levels to search below Path. Default 1 (direct subfolders).

    .PARAMETER Include
        Only repositories whose name matches one of these wildcards.

    .PARAMETER Exclude
        Skip repositories whose name matches one of these wildcards.

    .PARAMETER Staged
        Show staged files (added to the next commit).

    .PARAMETER Modified
        Show modified files that are not staged.

    .PARAMETER Untracked
        Show untracked files (neither added nor ignored).

    .PARAMETER Conflicts
        Show files with merge conflicts.

    .PARAMETER ExpandDirectories
        List every file inside untracked folders instead of just the folder.

    .PARAMETER SuggestIgnore
        Classify untracked files into "Ignore" and "Review".

    .PARAMETER ThrottleLimit
        How many repositories to process at the same time. Default 8.

    .EXAMPLE
        Get-RepoChanges -Untracked

        Everything that was neither added nor ignored, in every repository.

    .EXAMPLE
        rsc -u

        Same as Get-RepoChanges -Untracked, using the command and parameter aliases.

    .EXAMPLE
        Get-RepoChanges -SuggestIgnore

        Which untracked files look like build output and which look like work.

    .EXAMPLE
        Get-RepoChanges -SuggestIgnore | Where-Object Suggestion -eq Ignore |
            ForEach-Object { Add-Content -Path (Join-Path $_.Path '.gitignore') -Value $_.Pattern }

        Appends the suggested patterns to each repository's .gitignore.
    #>
    [CmdletBinding(DefaultParameterSetName = 'List')]
    [Alias('rsc')]
    [OutputType('RepoSync.Change', ParameterSetName = 'List')]
    [OutputType('RepoSync.IgnoreSuggestion', ParameterSetName = 'Suggest')]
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

        [Parameter(ParameterSetName = 'List')]
        [Alias('s')]
        [switch]$Staged,

        [Parameter(ParameterSetName = 'List')]
        [Alias('m')]
        [switch]$Modified,

        [Parameter(ParameterSetName = 'List')]
        [Alias('u')]
        [switch]$Untracked,

        [Parameter(ParameterSetName = 'List')]
        [Alias('c')]
        [switch]$Conflicts,

        [Alias('e')]
        [switch]$ExpandDirectories,

        [Parameter(ParameterSetName = 'Suggest', Mandatory)]
        [Alias('i')]
        [switch]$SuggestIgnore,

        [ValidateRange(1, 64)]
        [int]$ThrottleLimit = 8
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

        $states = @()
        if ($SuggestIgnore) { $states = @('Untracked') }
        else {
            if ($Staged) { $states += 'Staged' }
            if ($Modified) { $states += 'Modified' }
            if ($Untracked) { $states += 'Untracked' }
            if ($Conflicts) { $states += 'Conflict' }
            if ($states.Count -eq 0) { $states = @('Staged', 'Modified', 'Untracked', 'Conflict') }
        }

        $options = @{ ExpandDirectories = [bool]$ExpandDirectories }
        Invoke-RepoParallel -InputObject $repos -ScriptBlock $script:ChangesWorker -Options $options `
            -ThrottleLimit $ThrottleLimit -FunctionName $script:WorkerFunctions |
            ForEach-Object {
                $repo = $_
                if ($repo.Error) {
                    Write-Error -Message "$($repo.Repo): $($repo.Error)" -TargetObject $repo.Path
                    return
                }

                $entries = @($repo.Entries | Where-Object { $states -contains $_.State })
                if ($entries.Count -eq 0) { return }

                if (-not $SuggestIgnore) {
                    foreach ($entry in $entries) {
                        New-RepoSyncObject -TypeName 'RepoSync.Change' -Property ([ordered]@{
                                Repo         = $repo.Repo
                                State        = $entry.State
                                Change       = $entry.Change
                                File         = $entry.File
                                OriginalFile = $entry.OriginalFile
                                Path         = $repo.Path
                            })
                    }
                    return
                }

                $suggestions = @(Get-IgnoreSuggestion -File ($entries | ForEach-Object { $_.File }))

                # One line per pattern for "Ignore", one line per file for "Review".
                $suggestions | Where-Object { $_.Suggestion -eq 'Ignore' } | Group-Object -Property Pattern |
                    ForEach-Object {
                        New-RepoSyncObject -TypeName 'RepoSync.IgnoreSuggestion' -Property ([ordered]@{
                                Repo       = $repo.Repo
                                Suggestion = 'Ignore'
                                Pattern    = $_.Name
                                Count      = $_.Count
                                Files      = @($_.Group | ForEach-Object { $_.File })
                                Path       = $repo.Path
                            })
                    }

                $suggestions | Where-Object { $_.Suggestion -eq 'Review' } | ForEach-Object {
                    New-RepoSyncObject -TypeName 'RepoSync.IgnoreSuggestion' -Property ([ordered]@{
                            Repo       = $repo.Repo
                            Suggestion = 'Review'
                            Pattern    = $null
                            Count      = 1
                            Files      = @($_.File)
                            Path       = $repo.Path
                        })
                }
            }
    }
}
