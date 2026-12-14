# Folder names that are almost always build output, caches or IDE state.
$script:IgnoreDirectoryNames = @(
    'bin', 'obj', '.vs', '.idea', 'node_modules', 'packages', 'TestResults',
    'Debug', 'Release', 'x64', 'x86',
    '__pycache__', '.pytest_cache', '.mypy_cache', '.ruff_cache', '.venv', 'venv',
    '.gradle', '.next', '.nuxt', '.terraform', '.sass-cache', 'coverage'
)

# File patterns that are almost always local, generated or temporary.
$script:IgnoreFilePatterns = @(
    '*.user', '*.suo', '*.userosscache', '*.sln.docstates', '*.pdb', '*.nupkg',
    '*.log', '*.tmp', '*.temp', '*.bak', '*.swp', '*~', '*.orig', '*.rej',
    '*.pyc', '*.pyo',
    '.DS_Store', 'Thumbs.db', 'desktop.ini',
    '.env', '.env.local', '.env.*.local'
)

function Get-IgnoreSuggestion {
    <#
    .SYNOPSIS
        Classifies untracked paths as "probably belongs in .gitignore"
        or "review: maybe it should be committed".
    .PARAMETER File
        Untracked paths relative to the repository root, using '/'.
        Folders end with '/', as reported by `git status`.
    #>
    [CmdletBinding()]
    param(
        [AllowEmptyCollection()]
        [string[]]$File,

        [string[]]$DirectoryName = $script:IgnoreDirectoryNames,

        [string[]]$FilePattern = $script:IgnoreFilePatterns
    )

    foreach ($f in $File) {
        if (-not $f) { continue }

        $isFolder = $f.EndsWith('/')
        $segments = @($f.TrimEnd('/') -split '/' | Where-Object { $_ })
        if ($segments.Count -eq 0) { continue }

        $folderSegments = if ($isFolder) { $segments } else { @($segments | Select-Object -SkipLast 1) }
        $leaf = $segments[-1]

        $pattern = $null
        foreach ($segment in $folderSegments) {
            if (@($DirectoryName | Where-Object { $_ -eq $segment }).Count -gt 0) {
                # Keep the folder's real casing: .gitignore is case-sensitive on Linux/macOS.
                $pattern = "$segment/"
                break
            }
        }

        if (-not $pattern -and -not $isFolder) {
            foreach ($glob in $FilePattern) {
                if ($leaf -like $glob) {
                    $pattern = $glob
                    break
                }
            }
        }

        [pscustomobject]@{
            File       = $f
            Suggestion = if ($pattern) { 'Ignore' } else { 'Review' }
            Pattern    = $pattern
        }
    }
}
