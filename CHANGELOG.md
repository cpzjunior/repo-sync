# Changelog

All notable changes to this project are documented here.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/)
and the project uses [Semantic Versioning](https://semver.org/).

## [0.1.0] - Unreleased

### Added
- `Get-RepoStatus`: branch, ahead/behind, staged, modified, untracked and conflicted counts for every repository, with optional `-Fetch`.
- `Sync-Repo`: fast-forward-only pull in bulk, with `-SkipDirty`, `-AllowMerge`, `-WhatIf` and a colored summary.
- `Get-RepoChanges`: list uncommitted files by state, and `-SuggestIgnore` to separate build output from forgotten files.
- Parallel processing on Windows PowerShell 5.1 and PowerShell 7, folder search with `-Depth`, `-Include`, `-Exclude` and `$env:REPOSYNC_PATH`.
