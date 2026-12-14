@{
    Severity     = @('Error', 'Warning')
    ExcludeRules = @(
        # Get-RepoChanges reads better than Get-RepoChange.
        'PSUseSingularNouns',
        # Sync-Repo prints a colored report on purpose (objects via -PassThru).
        'PSAvoidUsingWriteHost'
    )
}
