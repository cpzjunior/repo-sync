function ConvertTo-ArgumentString {
    <#
    .SYNOPSIS
        Joins arguments into a single command line, quoting them the way
        Windows programs (and git) expect. Works on .NET Framework and .NET.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [AllowEmptyString()]
        [string[]]$Argument
    )

    $backslash = [char]92
    $quoted = foreach ($arg in $Argument) {
        if ($arg.Length -gt 0 -and $arg -notmatch '[\s"]') {
            $arg
            continue
        }

        $sb = New-Object System.Text.StringBuilder
        [void]$sb.Append('"')
        $pending = 0
        foreach ($ch in $arg.ToCharArray()) {
            if ($ch -eq $backslash) {
                $pending++
                continue
            }
            if ($ch -eq '"') {
                [void]$sb.Append($backslash, (2 * $pending) + 1)
            }
            elseif ($pending -gt 0) {
                [void]$sb.Append($backslash, $pending)
            }
            [void]$sb.Append($ch)
            $pending = 0
        }
        if ($pending -gt 0) {
            [void]$sb.Append($backslash, 2 * $pending)
        }
        [void]$sb.Append('"')
        $sb.ToString()
    }

    @($quoted) -join ' '
}

function Split-GitOutput {
    [CmdletBinding()]
    [OutputType([string[]])]
    param([AllowNull()][AllowEmptyString()][string]$Text)

    if ([string]::IsNullOrEmpty($Text)) { return }
    $Text -split "\r?\n" | Where-Object { $_ -ne '' }
}

function Invoke-Git {
    <#
    .SYNOPSIS
        Runs git in a folder and captures exit code, stdout and stderr.
    .DESCRIPTION
        git never prompts: stdin is closed, terminal prompts and the Git
        Credential Manager UI are disabled, so a repository that needs
        credentials fails instead of hanging the whole run. An optional
        timeout kills git if it takes too long (e.g. an SSH passphrase prompt).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter(Mandatory)]
        [string[]]$Argument,

        [int]$TimeoutSeconds = 0
    )

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = 'git'
    $psi.Arguments = ConvertTo-ArgumentString -Argument $Argument
    $psi.WorkingDirectory = $Path
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    $psi.StandardOutputEncoding = $utf8
    $psi.StandardErrorEncoding = $utf8
    $psi.EnvironmentVariables['GIT_TERMINAL_PROMPT'] = '0'
    $psi.EnvironmentVariables['GCM_INTERACTIVE'] = 'never'

    try {
        $process = [System.Diagnostics.Process]::Start($psi)
    }
    catch {
        return [pscustomobject]@{
            ExitCode = -1
            Output   = @()
            Error    = @("could not start git: $($_.Exception.Message)")
            TimedOut = $false
        }
    }

    try {
        $process.StandardInput.Close()
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()

        $timedOut = $false
        if ($TimeoutSeconds -gt 0) {
            if (-not $process.WaitForExit($TimeoutSeconds * 1000)) {
                $timedOut = $true
                # Kill(bool) kills child processes too, but only exists on .NET Core 3+.
                try { $process.Kill($true) } catch { try { $process.Kill() } catch { $null = $_ } }
            }
        }
        $process.WaitForExit()

        $outText = if ($stdout.Wait(5000)) { $stdout.Result } else { '' }
        $errText = if ($stderr.Wait(5000)) { $stderr.Result } else { '' }

        [pscustomobject]@{
            ExitCode = if ($timedOut) { -1 } else { $process.ExitCode }
            Output   = @(Split-GitOutput -Text $outText)
            Error    = @(Split-GitOutput -Text $errText)
            TimedOut = $timedOut
        }
    }
    finally {
        $process.Dispose()
    }
}

function Get-GitFailureMessage {
    <#
    .SYNOPSIS
        Picks the most useful line out of git's stderr.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([AllowNull()][AllowEmptyCollection()][string[]]$ErrorLine)

    $lines = @($ErrorLine | Where-Object { $_ -and $_.Trim() })
    if (-not $lines) { return 'git exited with an error' }
    $important = @($lines | Where-Object { $_ -match '^\s*(fatal|error):' })
    if ($important) { return $important[-1].Trim() }
    $lines[-1].Trim()
}
