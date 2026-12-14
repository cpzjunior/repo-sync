function Invoke-RepoParallel {
    <#
    .SYNOPSIS
        Runs a worker script block once per repository, several at a time.
    .DESCRIPTION
        Uses a runspace pool, so it works the same on Windows PowerShell 5.1
        and PowerShell 7 (no ThreadJob module or ForEach-Object -Parallel
        needed). Results are emitted in input order, as soon as each one is
        ready. The worker receives (repository, options) and must return
        objects instead of writing to the host.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]]$InputObject,

        [Parameter(Mandatory)]
        [scriptblock]$ScriptBlock,

        [hashtable]$Options = @{},

        [int]$ThrottleLimit = 1,

        [string[]]$FunctionName = @()
    )

    if ($InputObject.Count -eq 0) { return }

    if ($ThrottleLimit -le 1 -or $InputObject.Count -eq 1) {
        foreach ($item in $InputObject) {
            & $ScriptBlock $item $Options
        }
        return
    }

    # Runspaces start empty: copy the module's helper functions into them.
    $sessionState = [System.Management.Automation.Runspaces.InitialSessionState]::CreateDefault()
    foreach ($name in $FunctionName) {
        $command = Get-Command -Name $name -CommandType Function -ErrorAction Stop
        $entry = New-Object System.Management.Automation.Runspaces.SessionStateFunctionEntry -ArgumentList $name, $command.Definition
        $sessionState.Commands.Add($entry)
    }

    $poolSize = [Math]::Min($ThrottleLimit, $InputObject.Count)
    $pool = [runspacefactory]::CreateRunspacePool(1, $poolSize, $sessionState, $Host)
    $pool.Open()
    $jobs = New-Object System.Collections.Generic.List[object]
    try {
        foreach ($item in $InputObject) {
            $ps = [powershell]::Create()
            $ps.RunspacePool = $pool
            [void]$ps.AddScript($ScriptBlock.ToString()).AddArgument($item).AddArgument($Options)
            $jobs.Add([pscustomobject]@{ PowerShell = $ps; Handle = $ps.BeginInvoke() })
        }

        foreach ($job in $jobs) {
            $job.PowerShell.EndInvoke($job.Handle)
        }
    }
    finally {
        foreach ($job in $jobs) {
            try {
                if ($job.PowerShell.InvocationStateInfo.State -eq 'Running') { $job.PowerShell.Stop() }
                $job.PowerShell.Dispose()
            }
            catch { $null = $_ }
        }
        $pool.Close()
        $pool.Dispose()
    }
}
