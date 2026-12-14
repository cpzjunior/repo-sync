<#
.SYNOPSIS
    Installs test dependencies, runs PSScriptAnalyzer and Pester.
    Used by CI; also works locally:  ./build/test.ps1
#>
param(
    [switch]$SkipAnalyzer
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot

if ($PSVersionTable.PSEdition -ne 'Core') {
    # Windows PowerShell 5.1 needs TLS 1.2 and the NuGet provider to install modules.
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    if (-not (Get-PackageProvider -Name NuGet -ListAvailable -ErrorAction SilentlyContinue)) {
        Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Force -Scope CurrentUser | Out-Null
    }
}

if (-not (Get-Module -ListAvailable -Name Pester | Where-Object { $_.Version -ge [version]'5.5.0' })) {
    Install-Module -Name Pester -MinimumVersion 5.5.0 -Force -Scope CurrentUser -SkipPublisherCheck -AllowClobber
}
Import-Module Pester -MinimumVersion 5.5.0

if (-not $SkipAnalyzer) {
    if (-not (Get-Module -ListAvailable -Name PSScriptAnalyzer)) {
        Install-Module -Name PSScriptAnalyzer -Force -Scope CurrentUser
    }
    $issues = Invoke-ScriptAnalyzer -Path (Join-Path $repoRoot 'src' | Join-Path -ChildPath 'RepoSync') -Recurse `
        -Settings (Join-Path $repoRoot 'PSScriptAnalyzerSettings.psd1')
    if ($issues) {
        $issues | Format-Table -AutoSize | Out-String | Write-Host
        $errors = @($issues | Where-Object { $_.Severity -in 'Error', 'ParseError' })
        if ($errors.Count -gt 0) { throw "PSScriptAnalyzer found $($errors.Count) error(s)." }
    }
    else {
        Write-Host 'PSScriptAnalyzer: no issues.' -ForegroundColor Green
    }
}

# Tests call git with 2>&1; 'Stop' would turn its progress messages into errors on 5.1.
$ErrorActionPreference = 'Continue'

$config = New-PesterConfiguration
$config.Run.Path = Join-Path $repoRoot 'tests'
$config.Run.Exit = $true
$config.Output.Verbosity = 'Detailed'
$config.TestResult.Enabled = $true
$config.TestResult.OutputPath = Join-Path $repoRoot 'TestResults' | Join-Path -ChildPath 'pester.xml'
Invoke-Pester -Configuration $config
