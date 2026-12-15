@{
    RootModule           = 'RepoSync.psm1'
    ModuleVersion        = '0.1.0'
    GUID                 = 'f44bb76d-0191-4caa-8e69-8079a72a629b'
    Author               = 'Carlos Zanoveli'
    Copyright            = '(c) 2026 Carlos Zanoveli. Licensed under the MIT License.'
    Description          = 'PowerShell module for managing multiple Git repositories at once: status overview, safe bulk pull (fast-forward only, in parallel) and detection of untracked files. No dependencies besides git.'
    PowerShellVersion    = '5.1'
    CompatiblePSEditions = @('Desktop', 'Core')
    FormatsToProcess     = @('RepoSync.Format.ps1xml')
    FunctionsToExport    = @('Get-RepoStatus', 'Sync-Repo', 'Get-RepoChanges')
    CmdletsToExport      = @()
    VariablesToExport    = @()
    AliasesToExport      = @('rs', 'rsp', 'rsc')
    PrivateData          = @{
        PSData = @{
            Tags         = @('git', 'repository', 'multi-repo', 'pull', 'sync', 'status', 'untracked', 'gitignore',
                             'productivity', 'devtools', 'Windows', 'Linux', 'MacOS', 'PSEdition_Desktop', 'PSEdition_Core')
            LicenseUri   = 'https://github.com/cpzjunior/repo-sync/blob/main/LICENSE'
            ProjectUri   = 'https://github.com/cpzjunior/repo-sync'
            ReleaseNotes = 'https://github.com/cpzjunior/repo-sync/releases'
        }
    }
}
