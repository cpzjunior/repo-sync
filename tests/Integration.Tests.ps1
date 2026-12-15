# End-to-end tests against real (temporary) Git repositories. Requires git >= 2.28.

BeforeAll {
    Import-Module ([System.IO.Path]::Combine($PSScriptRoot, '..', 'src', 'RepoSync', 'RepoSync.psd1')) -Force

    $env:GIT_AUTHOR_NAME = 'RepoSync Tests'
    $env:GIT_AUTHOR_EMAIL = 'tests@example.com'
    $env:GIT_COMMITTER_NAME = 'RepoSync Tests'
    $env:GIT_COMMITTER_EMAIL = 'tests@example.com'

    # Simple (non-advanced) function on purpose: git options such as -A or
    # --quiet must reach git through $args instead of being parsed by PowerShell.
    function Invoke-TestGit {
        $repoPath, $gitArgs = $args
        $output = & git -C $repoPath @gitArgs 2>&1
        if ($LASTEXITCODE -ne 0) { throw "git $($gitArgs -join ' ') failed in ${repoPath}: $output" }
        $output | ForEach-Object { "$_" }
    }

    function New-TestCommit {
        param([string]$Path, [string]$File, [string]$Content)
        Set-Content -LiteralPath (Join-Path $Path $File) -Value $Content
        Invoke-TestGit $Path add -A | Out-Null
        Invoke-TestGit $Path commit --quiet -m "change $File" | Out-Null
    }

    function New-TestRepo {
        param([string]$Path)
        New-Item -ItemType Directory -Path $Path -Force | Out-Null
        Invoke-TestGit $Path init --quiet -b main | Out-Null
        New-TestCommit -Path $Path -File 'README.md' -Content 'hello'
    }

    function New-TestClone {
        param([string]$Remote, [string]$Path)
        & git clone --quiet $Remote $Path 2>&1 | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "git clone failed: $Path" }
    }

    # Not $TestDrive: Pester deletes files created inside each Describe when it
    # ends, which would undo git fetches (refs, objects) between test blocks and
    # fails on the read-only files git creates on Windows.
    $base = Join-Path ([System.IO.Path]::GetTempPath()) ('reposync-tests-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $base | Out-Null

    $remote = Join-Path $base 'remote.git'
    $seed = Join-Path $base 'seed'
    $root = Join-Path $base 'repos'

    New-Item -ItemType Directory -Path $remote, $root | Out-Null
    Invoke-TestGit $remote init --quiet --bare -b main | Out-Null

    New-TestRepo -Path $seed
    Invoke-TestGit $seed remote add origin $remote | Out-Null
    Invoke-TestGit $seed push --quiet -u origin main 2>&1 | Out-Null

    # alpha: clean clone that will fall behind the remote.
    New-TestClone -Remote $remote -Path (Join-Path $root 'alpha')

    # beta: local-only repository (no upstream).
    New-TestRepo -Path (Join-Path $root 'beta')

    # gamma: local-only repository with every kind of uncommitted change.
    $gamma = Join-Path $root 'gamma'
    New-TestRepo -Path $gamma
    Set-Content -LiteralPath (Join-Path $gamma 'README.md') -Value 'changed'
    Set-Content -LiteralPath (Join-Path $gamma 'staged.txt') -Value 'staged'
    Invoke-TestGit $gamma add staged.txt | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $gamma 'bin') | Out-Null
    Set-Content -LiteralPath (Join-Path $gamma 'bin' | Join-Path -ChildPath 'app.dll') -Value 'binary'
    Set-Content -LiteralPath (Join-Path $gamma 'App.csproj.user') -Value '<xml/>'
    Set-Content -LiteralPath (Join-Path $gamma 'notes.txt') -Value 'todo'

    # group/delta: only found with -Depth 2.
    New-TestRepo -Path (Join-Path $root 'group' | Join-Path -ChildPath 'delta')

    # A folder that is not a repository.
    New-Item -ItemType Directory -Path (Join-Path $root 'not-a-repo') | Out-Null

    # New commit on the server: alpha is now 1 commit behind (after a fetch).
    New-TestCommit -Path $seed -File 'server.txt' -Content 'from server'
    Invoke-TestGit $seed push --quiet 2>&1 | Out-Null
}

AfterAll {
    Remove-Module RepoSync -ErrorAction SilentlyContinue
    if ($base -and (Test-Path -LiteralPath $base)) {
        # git marks object files read-only on Windows; -Force removes them anyway.
        Remove-Item -LiteralPath $base -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Describe 'Repository discovery' {
    It 'finds repositories one level deep by default' {
        (Get-RepoStatus -Path $root).Repo | Should -Be @('alpha', 'beta', 'gamma')
    }

    It 'goes deeper with -Depth' {
        (Get-RepoStatus -Path $root -Depth 2).Repo | Should -Be @('alpha', 'beta', 'gamma', 'group/delta')
    }

    It 'filters with -Include and -Exclude' {
        (Get-RepoStatus -Path $root -Include 'a*').Repo | Should -Be 'alpha'
        (Get-RepoStatus -Path $root -Exclude 'a*', 'g*').Repo | Should -Be 'beta'
    }

    It 'accepts a repository itself as -Path' {
        (Get-RepoStatus -Path (Join-Path $root 'beta')).Repo | Should -Be 'beta'
    }

    It 'uses $env:REPOSYNC_PATH when no -Path is given' {
        $previous = $env:REPOSYNC_PATH
        try {
            $env:REPOSYNC_PATH = $root
            (Get-RepoStatus).Count | Should -Be 3
        }
        finally {
            $env:REPOSYNC_PATH = $previous
        }
    }

    It 'warns when nothing is found' {
        Get-RepoStatus -Path (Join-Path $root 'not-a-repo') -WarningVariable warnings -WarningAction SilentlyContinue
        $warnings | Should -Not -BeNullOrEmpty
    }
}

Describe 'Get-RepoStatus' {
    It 'counts staged, modified and untracked files' {
        $gamma = Get-RepoStatus -Path $root -Include 'gamma'
        $gamma.Staged | Should -Be 1
        $gamma.Modified | Should -Be 1
        $gamma.Untracked | Should -Be 3
        $gamma.Clean | Should -BeFalse
        $gamma.Branch | Should -Be 'main'
        $gamma.LastCommit | Should -BeOfType [datetime]
    }

    It 'reports clean repositories without upstream' {
        $beta = Get-RepoStatus -Path $root -Include 'beta'
        $beta.Clean | Should -BeTrue
        $beta.Upstream | Should -BeNullOrEmpty
        $beta.Behind | Should -BeNullOrEmpty
    }

    It 'sees new server commits only with -Fetch' {
        (Get-RepoStatus -Path $root -Include 'alpha').Behind | Should -Be 0
        (Get-RepoStatus -Path $root -Include 'alpha' -Fetch).Behind | Should -Be 1
    }

    It 'gives the same answer in parallel and sequentially' {
        $sequential = Get-RepoStatus -Path $root -Depth 2 -ThrottleLimit 1 | Select-Object Repo, Branch, Staged, Modified, Untracked, Behind
        $parallel = Get-RepoStatus -Path $root -Depth 2 -ThrottleLimit 4 | Select-Object Repo, Branch, Staged, Modified, Untracked, Behind
        ($parallel | ConvertTo-Json) | Should -Be ($sequential | ConvertTo-Json)
    }
}

Describe 'Get-RepoChanges' {
    It 'lists every uncommitted file' {
        $changes = Get-RepoChanges -Path $root -Include 'gamma'
        ($changes | Where-Object State -eq 'Staged').File | Should -Be 'staged.txt'
        ($changes | Where-Object State -eq 'Modified').File | Should -Be 'README.md'
        ($changes | Where-Object State -eq 'Untracked').File | Sort-Object | Should -Be @('App.csproj.user', 'bin/', 'notes.txt')
    }

    It 'filters by state' {
        $changes = Get-RepoChanges -Path $root -Untracked
        $changes.State | Select-Object -Unique | Should -Be 'Untracked'
        $changes.Repo | Select-Object -Unique | Should -Be 'gamma'
    }

    It 'works through the short aliases' {
        (rsc -Path $root -u).File | Sort-Object | Should -Be @('App.csproj.user', 'bin/', 'notes.txt')
        (rsc -Path $root -u -e).File | Should -Contain 'bin/app.dll'
        (rsc -Path $root -i | Where-Object Suggestion -eq 'Review').Files | Should -Be 'notes.txt'
        (rs -Path $root -d 2).Repo | Should -Contain 'group/delta'
    }

    It 'expands untracked folders on request' {
        $changes = Get-RepoChanges -Path $root -Untracked -ExpandDirectories
        $changes.File | Should -Contain 'bin/app.dll'
    }

    It 'separates build output from forgotten files' {
        $suggestions = Get-RepoChanges -Path $root -SuggestIgnore
        $ignore = $suggestions | Where-Object Suggestion -eq 'Ignore'
        $review = $suggestions | Where-Object Suggestion -eq 'Review'
        $ignore.Pattern | Sort-Object | Should -Be @('*.user', 'bin/')
        $review.Files | Should -Be 'notes.txt'
        $ignore[0].Path | Should -Be (Join-Path $root 'gamma')
    }
}

Describe 'Sync-Repo' {
    It 'changes nothing with -WhatIf' {
        Sync-Repo -Path $root -WhatIf
        (Get-RepoStatus -Path $root -Include 'alpha').Behind | Should -Be 1
    }

    It 'pulls repositories that are behind and skips the others' {
        $results = Sync-Repo -Path $root -PassThru -Quiet
        $alpha = $results | Where-Object Repo -eq 'alpha'
        $alpha.Status | Should -Be 'Updated'
        $alpha.Commits | Should -Be 1
        ($results | Where-Object Repo -eq 'beta').Status | Should -Be 'Skipped'
        ($results | Where-Object Repo -eq 'beta').Message | Should -Be 'no upstream branch'
        Test-Path (Join-Path $root 'alpha' | Join-Path -ChildPath 'server.txt') | Should -BeTrue
    }

    It 'reports up-to-date repositories' {
        (Sync-Repo -Path $root -Include 'alpha' -PassThru -Quiet).Status | Should -Be 'UpToDate'
    }

    It 'accepts Get-RepoStatus output from the pipeline' {
        $results = Get-RepoStatus -Path $root -Include 'alpha', 'beta' | Sync-Repo -PassThru -Quiet
        $results.Repo | Should -Be @('alpha', 'beta')
    }

    Context 'diverged and dirty repositories' {
        BeforeAll {
            $other = Join-Path $base 'other'
            New-Item -ItemType Directory -Path $other | Out-Null
            New-TestClone -Remote $remote -Path (Join-Path $other 'diverged')
            New-TestClone -Remote $remote -Path (Join-Path $other 'dirty')

            New-TestCommit -Path (Join-Path $other 'diverged') -File 'local.txt' -Content 'local work'
            Set-Content -LiteralPath (Join-Path $other 'dirty' | Join-Path -ChildPath 'README.md') -Value 'local edit'

            Invoke-TestGit $seed pull --quiet 2>&1 | Out-Null
            New-TestCommit -Path $seed -File 'server2.txt' -Content 'second'
            Invoke-TestGit $seed push --quiet 2>&1 | Out-Null
        }

        It 'never merges: a diverged repository fails and is left untouched' {
            $repo = Join-Path $other 'diverged'
            $before = Invoke-TestGit $repo rev-parse HEAD
            $result = Sync-Repo -Path $repo -PassThru -Quiet
            $result.Status | Should -Be 'Failed'
            $result.Message | Should -Not -BeNullOrEmpty
            Invoke-TestGit $repo rev-parse HEAD | Should -Be $before
        }

        It 'skips repositories with local changes when asked' {
            $result = Sync-Repo -Path (Join-Path $other 'dirty') -SkipDirty -PassThru -Quiet
            $result.Status | Should -Be 'Skipped'
            $result.Message | Should -Match 'local change'
        }

        It 'pulls dirty repositories by default when git allows it' {
            $result = Sync-Repo -Path (Join-Path $other 'dirty') -PassThru -Quiet
            $result.Status | Should -Be 'Updated'
        }
    }
}
