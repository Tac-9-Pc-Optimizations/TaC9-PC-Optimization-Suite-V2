function Get-TaC9WindowsFreeActionIdentity {
    param([string]$Action)
    switch -Exact ($Action) {
        { $_ -in @('query-personal-tweaks','apply-personal-tweak','undo-personal-tweak',
                'query-startup-apps','set-startup-app','query-scheduled-tasks','set-scheduled-task',
                'query-preferences','set-preference','query-cleanup-scan','cleanup-selected','cleanup-open-folder') } {
            return ('windows_free_' + $Action.ToLowerInvariant())
        }
    }
    return ''
}
