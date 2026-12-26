---
name: repos
description: Checks, updates and cleans up many local Git repositories at once with the RepoSync PowerShell module (Get-RepoStatus, Sync-Repo, Get-RepoChanges). Use when the user asks for the status of all their repos, which repos are behind or have local changes, to pull, sync or update every repository, what they forgot to commit or push, or what belongs in .gitignore across repos. Also in Portuguese, such as "status dos meus repositórios", "atualiza todos os repos" or "o que eu esqueci de commitar".
---

# RepoSync

RepoSync is a PowerShell module that finds the Git repositories below one or more folders and runs Git on all of them in parallel. Its commands return objects. Use it instead of looping over repositories with `git` yourself.

## Setup

1. **Pick a PowerShell.** Prefer `pwsh` (PowerShell 7). On Windows without it, use `powershell` (Windows PowerShell 5.1). Use a PowerShell tool if one is available. From a POSIX shell such as Git Bash, wrap the script in single quotes, as in `pwsh -Command '...'`, so the shell does not expand `$_`.
2. **Check that the module is installed** with `Get-Module -ListAvailable RepoSync`. If it is missing, tell the user to install it from a [GitHub release](https://github.com/cpzjunior/repo-sync/releases), as described in the README. Git 2.11 or later must be on `PATH`.
3. **Keep the profile.** Do not pass `-NoProfile`, because users usually set `$env:REPOSYNC_PATH` in `$PROFILE`. When `REPOSYNC_PATH` is empty and the current folder is not the one that holds the repositories, ask which folders to use and pass them with `-Path`.

## Read results as JSON

The default output is formatted for people, and `Sync-Repo` writes its lines with `Write-Host`. Ask for objects and serialize them:

```powershell
ConvertTo-Json -Depth 3 -InputObject @(Get-RepoStatus -Fetch)
ConvertTo-Json -Depth 3 -InputObject @(Sync-Repo -PassThru -Quiet)
ConvertTo-Json -Depth 3 -InputObject @(Get-RepoChanges)
```

- `-InputObject @(...)` keeps a single result as an array.
- The `Output` property of `Sync-Repo` results holds raw Git output. Leave it out with `Select-Object -ExcludeProperty Output` unless a repository failed.
- In Windows PowerShell 5.1, `LastCommit` serializes as `/Date(...)/`. Format it first: `Select-Object *, @{n='LastCommit';e={ if ($_.LastCommit) { $_.LastCommit.ToString('yyyy-MM-dd HH:mm') } }} -ExcludeProperty LastCommit`.

## Commands

All commands take `-Path` (folders or repositories; defaults to `REPOSYNC_PATH`, then the current folder), `-Depth` (folder levels searched, default 1), `-Include` and `-Exclude` (wildcards on the repository name) and `-ThrottleLimit` (default 8).

| Command (alias) | What it does | Fields |
|---|---|---|
| `Get-RepoStatus` (`rs`) | Reads each repository's state. `-Fetch` runs `git fetch --prune` first so `Behind` is current. | `Repo`, `Branch`, `Upstream`, `Ahead`, `Behind`, `Staged`, `Modified`, `Untracked`, `Conflicts`, `Clean`, `LastCommit`, `Error`, `Path` |
| `Sync-Repo` (`rsp`) | `git pull --ff-only` in each repository. Skips detached HEAD, repositories without commits and branches without upstream. `-SkipDirty` also skips repositories with staged, modified or conflicted files. Supports `-WhatIf`. | `Repo`, `Branch`, `Status` (`Updated`, `UpToDate`, `Skipped`, `Failed`), `Commits`, `Message`, `Output`, `Path` |
| `Get-RepoChanges` (`rsc`) | Lists uncommitted files. `-Staged`, `-Modified`, `-Untracked`, `-Conflicts` filter by state. `-ExpandDirectories` lists the files inside untracked folders. | `Repo`, `State`, `Change`, `File`, `OriginalFile`, `Path` |
| `Get-RepoChanges -SuggestIgnore` | Sorts untracked files into `Ignore` (matches a fixed list of build, cache, IDE and local-config patterns) and `Review` (everything else). | `Repo`, `Suggestion`, `Pattern`, `Count`, `Files`, `Path` |

`Get-RepoStatus` output can be piped into `Sync-Repo`: `Get-RepoStatus -Fetch | Where-Object Behind -gt 0 | Sync-Repo -PassThru -Quiet`.

## Safety rules

- `Get-RepoStatus` and `Get-RepoChanges` change nothing in the working trees; run them freely. `-Fetch` only updates remote-tracking branches.
- A request to update, pull or sync the repositories is enough to run `Sync-Repo`, because it only fast-forwards. When the request is vague about which repositories, run it with `-WhatIf` first and confirm the list.
- Never add `-AllowMerge` unless the user explicitly asks for pulls that merge or rebase.
- Never resolve a failed pull on your own: no merge, rebase, reset, stash or checkout without the user's approval.
- Never delete untracked files and never run `git clean`.
- Never edit a `.gitignore`, commit or push without approval. Show the exact lines for each repository first.

## Workflows

### Overview

Run `Get-RepoStatus -Fetch`. Report only what needs attention, grouped:

- **Behind**: new commits on the remote; can be pulled.
- **Ahead**: local commits not pushed yet.
- **Local changes**: staged, modified or conflicted files.
- **No upstream** or **detached HEAD**.
- **Error**: fetch failures and timeouts, with the message.

End with how many repositories are clean and up to date. Do not list them one by one.

### Update everything

Run `Sync-Repo -PassThru -Quiet`, adding `-SkipDirty` when the user wants repositories with local changes left alone. Summarize what was updated (with commit counts), what was skipped and why, and what failed. For each failure, read `Message` and `Output`:

- **"Not possible to fast-forward"**: the branch diverged. Show both sides with `git -C <Path> log --oneline --left-right HEAD...@{u}`, explain the options (rebase, merge or leave it) and wait for the user.
- **Local changes would be overwritten**: name the files from `Output` and offer to commit or stash them; wait for the user.
- **Authentication errors or timeouts**: Git runs without prompts, so credentials that need a prompt fail. Tell the user to run `git pull` in that repository themselves.

### Forgotten work

Run `Get-RepoChanges` for uncommitted files and `Get-RepoStatus` for repositories with `Ahead` greater than 0 (commits not pushed). Add `-ExpandDirectories` when an untracked folder hides what is inside it. Present the result per repository, with the oldest `LastCommit` first.

### .gitignore cleanup

Run `Get-RepoChanges -SuggestIgnore`.

- **Ignore** entries come with a suggested pattern. Accept them unless a file is clearly source code.
- **Review** entries need judgment. For each one, look at the name, extension, size and, for small text files, the first lines (read only). Classify it as work to commit (source, docs, scripts, configuration that belongs in the repository), local or generated (outputs not in the fixed list, logs, data dumps, editor files) or unclear.
- Flag anything that looks like a secret, such as `.env` variants, `*.pem`, `*.key`, credential files or connection strings. Recommend ignoring it and never suggest committing it.

Propose the lines to add to each repository's `.gitignore`. After approval, append only the patterns that are not there yet, keeping a line break before them:

```powershell
$gi = Join-Path $repoPath '.gitignore'
$existing = if (Test-Path $gi) { @(Get-Content $gi) } else { @() }
$new = @($patterns | Where-Object { $existing -notcontains $_ })
if ($new.Count -gt 0) {
    if ((Test-Path $gi) -and -not ((Get-Content $gi -Raw) -match "\n$")) { Add-Content -Path $gi -Value '' }
    Add-Content -Path $gi -Value $new
}
```

`.gitignore` does not affect files that are already tracked. If one of them should be ignored, tell the user that it must be removed from the index with `git rm --cached`, and ask before doing it.

## Reporting

Answer in the user's language. Keep the report short: one small table or list per group, repository names rather than full paths, and full paths only where the user needs them to act.
