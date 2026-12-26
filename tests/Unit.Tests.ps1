# InModuleScope below needs the module loaded during discovery too.
BeforeDiscovery {
    Import-Module ([System.IO.Path]::Combine($PSScriptRoot, '..', 'src', 'RepoSync', 'RepoSync.psd1')) -Force
}

BeforeAll {
    Import-Module ([System.IO.Path]::Combine($PSScriptRoot, '..', 'src', 'RepoSync', 'RepoSync.psd1')) -Force
}

AfterAll {
    Remove-Module RepoSync -ErrorAction SilentlyContinue
}

Describe 'Module' {
    It 'exports exactly the public commands' {
        $commands = (Get-Command -Module RepoSync -CommandType Function).Name | Sort-Object
        $commands | Should -Be @('Get-RepoChanges', 'Get-RepoStatus', 'Sync-Repo')
    }

    It 'exports short aliases for the commands' {
        (Get-Alias -Name rs).ResolvedCommandName | Should -Be 'Get-RepoStatus'
        (Get-Alias -Name rsp).ResolvedCommandName | Should -Be 'Sync-Repo'
        (Get-Alias -Name rsc).ResolvedCommandName | Should -Be 'Get-RepoChanges'
    }

    It 'has one-letter aliases for common parameters' {
        $status = (Get-Command Get-RepoStatus).Parameters
        $status['Fetch'].Aliases | Should -Contain 'f'
        $status['Depth'].Aliases | Should -Contain 'd'
        $sync = (Get-Command Sync-Repo).Parameters
        $sync['Depth'].Aliases | Should -Contain 'd'
        $sync['SkipDirty'].Aliases | Should -Contain 's'
        $sync['Quiet'].Aliases | Should -Contain 'q'

        foreach ($name in 'Get-RepoStatus', 'Sync-Repo', 'Get-RepoChanges') {
            (Get-Command $name).Parameters['Exclude'].Aliases | Should -Contain 'x'
        }

        $changes = (Get-Command Get-RepoChanges).Parameters
        $changes['Staged'].Aliases | Should -Contain 's'
        $changes['Modified'].Aliases | Should -Contain 'm'
        $changes['Untracked'].Aliases | Should -Contain 'u'
        $changes['Conflicts'].Aliases | Should -Contain 'c'
        $changes['ExpandDirectories'].Aliases | Should -Contain 'e'
        $changes['SuggestIgnore'].Aliases | Should -Contain 'i'
    }

    It 'has a valid manifest' {
        $manifest = Test-ModuleManifest -Path ([System.IO.Path]::Combine($PSScriptRoot, '..', 'src', 'RepoSync', 'RepoSync.psd1'))
        $manifest.Name | Should -Be 'RepoSync'
    }

    It 'has help for every public command' {
        foreach ($name in 'Get-RepoStatus', 'Sync-Repo', 'Get-RepoChanges') {
            (Get-Help $name).Synopsis | Should -Not -BeNullOrEmpty
        }
    }
}

InModuleScope RepoSync {
    Describe 'ConvertTo-ArgumentString' {
        It 'leaves simple arguments alone' {
            ConvertTo-ArgumentString -Argument @('status', '--porcelain=v2') | Should -Be 'status --porcelain=v2'
        }

        It 'quotes arguments with spaces' {
            ConvertTo-ArgumentString -Argument @('commit', '-m', 'hello world') | Should -Be 'commit -m "hello world"'
        }

        It 'escapes embedded quotes' {
            ConvertTo-ArgumentString -Argument @('say "hi"') | Should -Be '"say \"hi\""'
        }

        It 'doubles trailing backslashes inside quotes' {
            ConvertTo-ArgumentString -Argument @('C:\my dir\') | Should -Be '"C:\my dir\\"'
        }

        It 'quotes empty arguments' {
            ConvertTo-ArgumentString -Argument @('') | Should -Be '""'
        }
    }

    Describe 'ConvertFrom-GitQuotedPath' {
        It 'returns unquoted paths unchanged' {
            ConvertFrom-GitQuotedPath 'src/my file.txt' | Should -Be 'src/my file.txt'
        }

        It 'decodes octal UTF-8 escapes' {
            ConvertFrom-GitQuotedPath '"a\303\247\303\243o.txt"' | Should -Be "a$([char]0x00E7)$([char]0x00E3)o.txt"
        }

        It 'decodes C escapes' {
            ConvertFrom-GitQuotedPath '"tab\there \"q\" back\\slash"' | Should -Be "tab`there `"q`" back\slash"
        }
    }

    Describe 'ConvertFrom-GitPorcelainV2' {
        It 'reads branch, upstream and ahead/behind' {
            $info = ConvertFrom-GitPorcelainV2 -Line @(
                '# branch.oid 1234567890abcdef1234567890abcdef12345678'
                '# branch.head main'
                '# branch.upstream origin/main'
                '# branch.ab +2 -5'
            )
            $info.Branch | Should -Be 'main'
            $info.Upstream | Should -Be 'origin/main'
            $info.Ahead | Should -Be 2
            $info.Behind | Should -Be 5
            $info.Detached | Should -BeFalse
            $info.Entries.Count | Should -Be 0
        }

        It 'detects detached HEAD and missing upstream' {
            $info = ConvertFrom-GitPorcelainV2 -Line @(
                '# branch.oid 1234567890abcdef1234567890abcdef12345678'
                '# branch.head (detached)'
            )
            $info.Detached | Should -BeTrue
            $info.Branch | Should -BeNullOrEmpty
            $info.Upstream | Should -BeNullOrEmpty
            $info.Ahead | Should -BeNullOrEmpty
        }

        It 'splits a staged-and-modified file into two entries' {
            $info = ConvertFrom-GitPorcelainV2 -Line @(
                '1 MM N... 100644 100644 100644 aaaaaaa bbbbbbb src/my file.cs'
            )
            $info.Entries.Count | Should -Be 2
            $info.Entries[0].State | Should -Be 'Staged'
            $info.Entries[0].Change | Should -Be 'Modified'
            $info.Entries[0].File | Should -Be 'src/my file.cs'
            $info.Entries[1].State | Should -Be 'Modified'
        }

        It 'reads added, deleted, renamed, untracked and conflicted files' {
            $info = ConvertFrom-GitPorcelainV2 -Line @(
                '1 A. N... 000000 100644 100644 0000000 bbbbbbb new.txt'
                '1 .D N... 100644 100644 000000 aaaaaaa aaaaaaa gone.txt'
                "2 R. N... 100644 100644 100644 aaaaaaa aaaaaaa R100 new name.txt`told name.txt"
                'u UU N... 100644 100644 100644 100644 aaaaaaa bbbbbbb ccccccc both.txt'
                '? bin/'
                '? notes.txt'
                '! ignored.log'
            )
            $entries = $info.Entries
            $entries.Count | Should -Be 6

            ($entries | Where-Object File -eq 'new.txt').Change | Should -Be 'Added'
            ($entries | Where-Object File -eq 'gone.txt').State | Should -Be 'Modified'
            ($entries | Where-Object File -eq 'gone.txt').Change | Should -Be 'Deleted'

            $renamed = $entries | Where-Object File -eq 'new name.txt'
            $renamed.Change | Should -Be 'Renamed'
            $renamed.OriginalFile | Should -Be 'old name.txt'

            ($entries | Where-Object File -eq 'both.txt').State | Should -Be 'Conflict'
            @($entries | Where-Object State -eq 'Untracked').File | Should -Be @('bin/', 'notes.txt')
        }

        It 'ignores empty input' {
            $info = ConvertFrom-GitPorcelainV2 -Line @()
            $info.Entries.Count | Should -Be 0
        }
    }

    Describe 'Get-IgnoreSuggestion' {
        It 'suggests ignoring well-known build folders at any depth' {
            $result = @(Get-IgnoreSuggestion -File @('bin/', 'src/App/obj/', '.vs/'))
            $result.Suggestion | Should -Be @('Ignore', 'Ignore', 'Ignore')
            $result.Pattern | Should -Be @('bin/', 'obj/', '.vs/')
        }

        It 'suggests ignoring files inside build folders when directories are expanded' {
            $result = Get-IgnoreSuggestion -File @('bin/Debug/app.dll')
            $result.Suggestion | Should -Be 'Ignore'
            $result.Pattern | Should -Be 'bin/'
        }

        It 'suggests ignoring well-known file patterns' {
            $result = @(Get-IgnoreSuggestion -File @('App.csproj.user', 'logs/today.log', '.env'))
            $result.Pattern | Should -Be @('*.user', '*.log', '.env')
        }

        It 'keeps the folder casing in the pattern' {
            (Get-IgnoreSuggestion -File @('src/debug/')).Pattern | Should -Be 'debug/'
        }

        It 'asks to review everything else' {
            $result = @(Get-IgnoreSuggestion -File @('scripts/backup.ps1', 'docs/', 'binary.txt'))
            $result.Suggestion | Should -Be @('Review', 'Review', 'Review')
            foreach ($r in $result) { $r.Pattern | Should -BeNullOrEmpty }
        }
    }

    Describe 'Get-GitFailureMessage' {
        It 'prefers fatal/error lines' {
            Get-GitFailureMessage -ErrorLine @('hint: something', 'fatal: Not possible to fast-forward, aborting.', 'hint: more') |
                Should -Be 'fatal: Not possible to fast-forward, aborting.'
        }

        It 'falls back to the last line' {
            Get-GitFailureMessage -ErrorLine @('first', 'last') | Should -Be 'last'
        }

        It 'has a default message' {
            Get-GitFailureMessage -ErrorLine @() | Should -Not -BeNullOrEmpty
        }
    }
}
