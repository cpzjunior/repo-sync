| 🇺🇸 [en](README.md) | 🇧🇷 [pt-BR](README.pt-BR.md) |
|---|---|

# Repo Sync

A PowerShell module for managing multiple Git repositories at once: status overview, safe bulk pull, and detection of files that were neither committed nor ignored.

The module locates the Git repositories in one or more folders and runs the corresponding Git operations in each of them, in parallel. Every command returns PowerShell objects, which can be filtered, sorted, exported, or passed to other commands through the pipeline.

The module has no dependencies besides Git and runs on Windows PowerShell 5.1 and PowerShell 7 on Windows, Linux, and macOS.

## Requirements

- Windows PowerShell 5.1 or PowerShell 7+.
- [Git](https://git-scm.com) 2.11 or later, available in `PATH`.

## Installation

The module can be installed from the PowerShell Gallery, from a GitHub release, or from the source code. When installed from the PowerShell Gallery or from a release, the module is loaded automatically on the first use of any of its commands or aliases, without `Import-Module`.

### PowerShell Gallery

```powershell
Install-Module RepoSync -Scope CurrentUser
```

Later versions are installed with `Update-Module RepoSync`.

### GitHub Release

Each [release](https://github.com/cpzjunior/repo-sync/releases) includes a `RepoSync-v<version>.zip` file containing the module. The file must be extracted into a `RepoSync/<version>` folder inside the user module folder, where `<version>` matches the release version without the `v` prefix:

```powershell
$zip = "$HOME\Downloads\RepoSync-v1.0.0.zip"
Unblock-File $zip   # Windows only: removes the mark of files downloaded from the internet
$modules = ($env:PSModulePath -split [System.IO.Path]::PathSeparator)[0]
Expand-Archive $zip -DestinationPath (Join-Path $modules 'RepoSync/1.0.0')
```

The first entry of `PSModulePath` is the user module folder of the running PowerShell edition. Windows PowerShell 5.1 and PowerShell 7 use different folders, so the installation must be repeated in each edition in use.

### Source Code

```powershell
git clone https://github.com/cpzjunior/repo-sync.git
Import-Module ./repo-sync/src/RepoSync
```

In this mode, the module must be imported in every session.

### Execution Policy

On Windows, the default execution policy may prevent the module from loading. The `RemoteSigned` policy allows local scripts and modules installed from the PowerShell Gallery or unblocked with `Unblock-File`:

```powershell
Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned
```

### Uninstallation

- **PowerShell Gallery:** `Uninstall-Module RepoSync`.
- **GitHub release:** removal of the `RepoSync` folder from the user module folder:

```powershell
$modules = ($env:PSModulePath -split [System.IO.Path]::PathSeparator)[0]
Remove-Item -Recurse (Join-Path $modules 'RepoSync')
```

## Repository Discovery

All commands share the same discovery rules:

- A folder that is itself a Git repository is processed directly.
- Otherwise, its subfolders are searched down to the depth defined by `-Depth`.
- The search does not enter repositories, so nested repositories and submodules are not processed separately.

When `-Path` is omitted, the module uses the folders defined in the `REPOSYNC_PATH` environment variable or, if it is not set, the current folder. Multiple folders are separated by `;` on Windows and `:` on Linux and macOS.

Configuration example in the PowerShell profile (`$PROFILE`):

```powershell
$env:REPOSYNC_PATH = "$HOME\source\repos"
```

### Common Parameters

| Parameter | Description | Default |
|---|---|---|
| `-Path` | Folders to search, or the repositories themselves. Accepts pipeline input. | `REPOSYNC_PATH` or the current folder |
| `-Depth` | Number of folder levels searched below `-Path`. | `1` |
| `-Include` | Wildcard patterns; only repositories whose name matches are processed. | none |
| `-Exclude` | Wildcard patterns; repositories whose name matches are ignored. | none |
| `-ThrottleLimit` | Number of repositories processed simultaneously. | `8` |

### Aliases

Every command has a short alias, and the most frequent parameters have one-letter aliases:

| Alias | Command |
|---|---|
| `rs` | `Get-RepoStatus` |
| `rsp` | `Sync-Repo` |
| `rsc` | `Get-RepoChanges` |

| Alias | Parameter | Commands |
|---|---|---|
| `-d` | `-Depth` | all |
| `-f` | `-Fetch` | `Get-RepoStatus` |
| `-s` / `-m` / `-u` / `-c` | `-Staged` / `-Modified` / `-Untracked` / `-Conflicts` | `Get-RepoChanges` |
| `-e` | `-ExpandDirectories` | `Get-RepoChanges` |
| `-i` | `-SuggestIgnore` | `Get-RepoChanges` |

Combined with `REPOSYNC_PATH`, the daily commands are reduced to:

```powershell
rs -f        # Get-RepoStatus -Fetch
rsp          # Sync-Repo
rsc -u       # Get-RepoChanges -Untracked
rsc -i       # Get-RepoChanges -SuggestIgnore
```

## Commands

### `Get-RepoStatus`

Retrieves the state of each repository without changing it.

- **Additional parameters:** `-Fetch` runs `git fetch --prune` before reading the status, so that `Behind` reflects the current state of the remote. `-TimeoutSeconds` limits the duration of the fetch (default `120`).
- **Output:** `RepoSync.Status` objects containing `Repo`, `Branch`, `Upstream`, `Ahead`, `Behind`, `Staged`, `Modified`, `Untracked`, `Conflicts`, `Clean`, `LastCommit`, `Error`, and `Path`.

```
PS> Get-RepoStatus -Fetch

Repo          Branch   Ahead Behind Staged Modified Untracked LastCommit       Notes
----          ------   ----- ------ ------ -------- --------- ----------       -----
api-orders    main         0      2      0        1         3 2026-12-11 17:42
shop-site     develop      1      0      2        0         0 2026-12-14 09:10
utils         main         -      -      0        0        12 2026-10-02 11:05 no upstream
```

`Ahead` and `Behind` are empty when the branch has no upstream. `Untracked` counts entries as reported by `git status`: an untracked folder counts as a single entry.

Usage examples:

```powershell
Get-RepoStatus | Where-Object Behind -gt 0          # repositories with new commits on the remote
Get-RepoStatus | Where-Object { -not $_.Clean }     # repositories with any local change
Get-RepoStatus | Export-Csv status.csv              # status report
```

### `Sync-Repo`

Runs `git pull --ff-only` in each repository.

Only fast-forward updates are performed. A repository whose local branch has diverged from the remote is reported as `Failed` and remains unchanged, so no merge commit is created automatically.

The following repositories are skipped and reported as `Skipped`:

- Repositories in detached HEAD state.
- Repositories without commits.
- Branches without an upstream.
- Repositories with staged, modified, or conflicted files, when `-SkipDirty` is specified.

- **Additional parameters:** `-SkipDirty`, `-AllowMerge` (runs a regular `git pull`, which may merge or rebase according to the Git configuration), `-TimeoutSeconds` (default `300`), `-PassThru` (returns the result objects), `-Quiet` (suppresses the console output), and `-WhatIf`/`-Confirm`.
- **Output:** one line per repository and a summary in the console. With `-PassThru`, `RepoSync.SyncResult` objects containing `Repo`, `Branch`, `Status` (`Updated`, `UpToDate`, `Skipped`, or `Failed`), `Commits`, `Message`, `Output`, and `Path`.

```
UPDATED  api-orders   main                 2 new commit(s)
OK       shop-site    develop              up to date
SKIPPED  utils        main                 no upstream branch
FAILED   legacy-app   master               fatal: Not possible to fast-forward, aborting.

4 repositories: 1 updated, 1 up to date, 1 skipped, 1 failed
```

Usage examples:

```powershell
Sync-Repo -WhatIf                                                # lists the repositories that would be updated
Sync-Repo -Exclude 'legacy-*' -SkipDirty
Get-RepoStatus -Fetch | Where-Object Behind -gt 0 | Sync-Repo    # updates only repositories that are behind
```

### `Get-RepoChanges`

Lists the uncommitted files of each repository, grouped by repository.

- **Additional parameters:** `-Staged`, `-Modified`, `-Untracked`, and `-Conflicts` filter by state and can be combined; without them, all states are listed. `-ExpandDirectories` lists the files inside untracked folders instead of the folder itself.
- **Output:** `RepoSync.Change` objects containing `Repo`, `State`, `Change`, `File`, `OriginalFile`, and `Path`. A file that is staged and modified again afterwards is listed once for each state.

```
PS> Get-RepoChanges -Untracked

   Repo: utils

State     Change      File
-----     ------      ----
Untracked New         bin/
Untracked New         scripts/backup.ps1
Untracked New         utils.csproj.user
```

#### Ignore Suggestions

With `-SuggestIgnore`, untracked files are classified into two groups:

- **Ignore:** files that match common patterns of build output, caches, IDE state, and local configuration, such as `bin/`, `obj/`, `.vs/`, `node_modules/`, `*.user`, and `.env`. The suggested `.gitignore` pattern is returned with each group.
- **Review:** the remaining files, which are probably missing from a commit.

```
PS> Get-RepoChanges -SuggestIgnore

   Repo: utils

Suggestion Pattern          Files
---------- -------          -----
Ignore     bin/             bin/
Ignore     *.user           utils.csproj.user
Review                      scripts/backup.ps1
```

The output is composed of `RepoSync.IgnoreSuggestion` objects containing `Repo`, `Suggestion`, `Pattern`, `Count`, `Files`, and `Path`. The suggestions are not applied automatically. Example of adding them to the `.gitignore` of each repository:

```powershell
Get-RepoChanges -SuggestIgnore | Where-Object Suggestion -eq Ignore |
    ForEach-Object { Add-Content -Path (Join-Path $_.Path '.gitignore') -Value $_.Pattern }
```

## Execution Behavior

- **Parallelism:** repositories are processed in a runspace pool, with the same behavior on Windows PowerShell 5.1 and PowerShell 7. Results are returned in alphabetical order.
- **Credentials:** Git is executed without interactive prompts. Repositories that require credentials fail instead of blocking the execution.
- **Timeouts:** network operations (`fetch` and `pull`) are terminated after the time defined by `-TimeoutSeconds`.

The complete documentation of each command is available through `Get-Help <command> -Full`.

## Claude Code Plugin

The repository is also a [Claude Code](https://code.claude.com) plugin marketplace. The `reposync` plugin teaches Claude to use the module: it reads the status of every repository, pulls them with the same fast-forward-only rules, explains failed pulls before touching anything and reviews untracked files to suggest `.gitignore` entries. The module must be installed as described above.

In a Claude Code session:

```
/plugin marketplace add cpzjunior/repo-sync
/plugin install reposync@cpzjunior
```

After that, requests such as "which of my repos are behind?", "update all my repositories" or "what did I forget to commit?" use the module. The skill can also be called directly with `/reposync:repos`.

Claude asks before merging, rebasing, editing a `.gitignore`, committing or pushing. On machines without a GitHub SSH key, set `CLAUDE_CODE_PLUGIN_PREFER_HTTPS=1` before adding the marketplace. Updates are received with `/plugin marketplace update cpzjunior`, or automatically when auto-update is turned on for the marketplace under **Marketplaces** in `/plugin`.

## Running the Tests

Run the static analysis (PSScriptAnalyzer) and the tests (Pester) from the repository root:

```powershell
./build/test.ps1
```

## Releases

Versions are published by creating a tag that matches the `ModuleVersion` field of `src/RepoSync/RepoSync.psd1`:

```bash
git tag v1.0.0
git push origin v1.0.0
```

The release workflow runs the tests, publishes the module to the PowerShell Gallery, and creates the corresponding GitHub release. Publishing to the PowerShell Gallery requires the `PSGALLERY_API_KEY` repository secret.

## Roadmap

- `Invoke-RepoCommand`: execution of arbitrary Git commands in every repository.
- `Switch-RepoBranch`: switching every repository to its default branch.
- `Remove-MergedBranches`: removal of local branches that have already been merged.
- `Export-RepoManifest` / `Import-RepoManifest`: export of the repository list and cloning of all repositories on another machine.

## Contributing

Contributions are welcome!

To contribute to this project:

1. Fork the repository.
2. Create a branch for your changes.
3. Implement your changes and ensure that the static analysis reports no errors.
4. Run the existing tests and add new tests when applicable.
5. Submit a Pull Request describing your changes.

To report bugs, request features, or ask questions, open an issue. See [CONTRIBUTING.md](CONTRIBUTING.md) for details.

By contributing, you agree that your contributions will be licensed under the same license as this project.

## License

This project is licensed under the MIT License.
