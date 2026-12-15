# RepoSync - manage all your Git repositories at once.

$privateFiles = @(Get-ChildItem -Path (Join-Path $PSScriptRoot 'Private') -Filter '*.ps1' -ErrorAction Stop)
$publicFiles = @(Get-ChildItem -Path (Join-Path $PSScriptRoot 'Public') -Filter '*.ps1' -ErrorAction Stop)

foreach ($file in @($privateFiles + $publicFiles)) {
    try {
        . $file.FullName
    }
    catch {
        throw "RepoSync: failed to load $($file.Name): $_"
    }
}

if (-not (Get-Command -Name git -CommandType Application -ErrorAction SilentlyContinue)) {
    Write-Warning 'RepoSync: git was not found in PATH. Install Git (https://git-scm.com) before using this module.'
}

Export-ModuleMember -Function $publicFiles.BaseName -Alias 'rs', 'rsp', 'rsc'
