# Script blocks that do the per-repository work. They may run in separate
# runspaces (see Invoke-RepoParallel), so they only use the helper functions
# listed in $script:WorkerFunctions and return objects instead of writing
# to the host.

$script:WorkerFunctions = @(
    'ConvertTo-ArgumentString'
    'Split-GitOutput'
    'Invoke-Git'
    'Get-GitFailureMessage'
    'ConvertFrom-GitQuotedPath'
    'Get-GitChangeName'
    'New-GitStatusEntry'
    'ConvertFrom-GitPorcelainV2'
    'Get-GitStatusInfo'
    'New-RepoSyncObject'
)

function New-RepoSyncObject {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$TypeName,
        [Parameter(Mandatory)][System.Collections.IDictionary]$Property
    )

    $object = New-Object -TypeName PSObject -Property $Property
    $object.PSObject.TypeNames.Insert(0, $TypeName)
    $object
}

$script:StatusWorker = {
    param($Repo, $Options)

    $status = [ordered]@{
        Repo       = $Repo.Name
        Branch     = $null
        Upstream   = $null
        Ahead      = $null
        Behind     = $null
        Staged     = 0
        Modified   = 0
        Untracked  = 0
        Conflicts  = 0
        Clean      = $false
        LastCommit = $null
        Error      = $null
        Path       = $Repo.Path
    }

    try {
        if ($Options.Fetch) {
            $remotes = Invoke-Git -Path $Repo.Path -Argument @('remote')
            if ($remotes.ExitCode -eq 0 -and $remotes.Output.Count -gt 0) {
                $fetch = Invoke-Git -Path $Repo.Path -Argument @('fetch', '--quiet', '--prune') -TimeoutSeconds $Options.TimeoutSeconds
                if ($fetch.TimedOut) { $status.Error = "fetch timed out after $($Options.TimeoutSeconds)s" }
                elseif ($fetch.ExitCode -ne 0) { $status.Error = 'fetch failed: ' + (Get-GitFailureMessage -ErrorLine $fetch.Error) }
            }
        }

        $info = Get-GitStatusInfo -Path $Repo.Path
        $status.Branch = if ($info.Detached) { '(detached)' } else { $info.Branch }
        $status.Upstream = $info.Upstream
        $status.Ahead = $info.Ahead
        $status.Behind = $info.Behind
        $status.Staged = @($info.Entries | Where-Object { $_.State -eq 'Staged' }).Count
        $status.Modified = @($info.Entries | Where-Object { $_.State -eq 'Modified' }).Count
        $status.Untracked = @($info.Entries | Where-Object { $_.State -eq 'Untracked' }).Count
        $status.Conflicts = @($info.Entries | Where-Object { $_.State -eq 'Conflict' }).Count
        $status.Clean = $info.Entries.Count -eq 0

        if ($info.Oid -and $info.Oid -ne '(initial)') {
            $log = Invoke-Git -Path $Repo.Path -Argument @('log', '-1', '--format=%ct')
            if ($log.ExitCode -eq 0 -and $log.Output.Count -gt 0) {
                $status.LastCommit = [DateTimeOffset]::FromUnixTimeSeconds([long]$log.Output[0]).LocalDateTime
            }
        }
    }
    catch {
        $status.Error = $_.Exception.Message
    }

    New-RepoSyncObject -TypeName 'RepoSync.Status' -Property $status
}

$script:SyncWorker = {
    param($Repo, $Options)

    $result = [ordered]@{
        Repo    = $Repo.Name
        Branch  = $null
        Status  = 'Failed'
        Commits = 0
        Message = $null
        Output  = @()
        Path    = $Repo.Path
    }

    try {
        $info = Get-GitStatusInfo -Path $Repo.Path
        $result.Branch = if ($info.Detached) { '(detached)' } else { $info.Branch }
        $localChanges = @($info.Entries | Where-Object { $_.State -ne 'Untracked' }).Count

        if ($info.Detached) {
            $result.Status = 'Skipped'
            $result.Message = 'detached HEAD'
        }
        elseif ($info.Oid -eq '(initial)') {
            $result.Status = 'Skipped'
            $result.Message = 'no commits yet'
        }
        elseif (-not $info.Upstream) {
            $result.Status = 'Skipped'
            $result.Message = 'no upstream branch'
        }
        elseif ($Options.SkipDirty -and $localChanges -gt 0) {
            $result.Status = 'Skipped'
            $result.Message = "$localChanges local change(s)"
        }
        else {
            $before = (Invoke-Git -Path $Repo.Path -Argument @('rev-parse', 'HEAD')).Output | Select-Object -First 1

            $pullArgs = @('pull')
            if (-not $Options.AllowMerge) { $pullArgs += '--ff-only' }
            $pull = Invoke-Git -Path $Repo.Path -Argument $pullArgs -TimeoutSeconds $Options.TimeoutSeconds
            $result.Output = @($pull.Output) + @($pull.Error)

            if ($pull.TimedOut) {
                $result.Message = "timed out after $($Options.TimeoutSeconds)s"
            }
            elseif ($pull.ExitCode -ne 0) {
                $result.Message = Get-GitFailureMessage -ErrorLine $pull.Error
            }
            else {
                $after = (Invoke-Git -Path $Repo.Path -Argument @('rev-parse', 'HEAD')).Output | Select-Object -First 1
                if ($before -and $after -and $before -ne $after) {
                    $count = (Invoke-Git -Path $Repo.Path -Argument @('rev-list', '--count', "$before..$after")).Output | Select-Object -First 1
                    $result.Status = 'Updated'
                    $result.Commits = [int]$count
                    $result.Message = "$count new commit(s)"
                }
                else {
                    $result.Status = 'UpToDate'
                    $result.Message = 'up to date'
                }
            }
        }
    }
    catch {
        $result.Status = 'Failed'
        $result.Message = $_.Exception.Message
    }

    New-RepoSyncObject -TypeName 'RepoSync.SyncResult' -Property $result
}

$script:ChangesWorker = {
    param($Repo, $Options)

    # Plain variables and a literal [pscustomobject]: assigning an array to a
    # key of an [ordered] dictionary fails on Windows PowerShell 5.1 with
    # "Argument types do not match".
    $entries = @()
    $errorMessage = $null
    try {
        $info = Get-GitStatusInfo -Path $Repo.Path -ExpandDirectories:([bool]$Options.ExpandDirectories)
        $entries = $info.Entries.ToArray()
    }
    catch {
        $errorMessage = $_.Exception.Message
    }

    [pscustomobject]@{
        Repo    = $Repo.Name
        Path    = $Repo.Path
        Entries = $entries
        Error   = $errorMessage
    }
}
