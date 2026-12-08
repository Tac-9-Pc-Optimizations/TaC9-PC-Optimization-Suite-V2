function Get-TaC9WindowsFreeActionIdentity {
    param([string]$Action)
    switch -Exact ($Action) {
        { $_ -in @('query-personal-tweaks','apply-personal-tweak','reset-personal-tweak','undo-personal-tweak',
                'query-startup-apps','set-startup-app','query-scheduled-tasks','set-scheduled-task',
                'query-preferences','set-preference','query-cleanup-scan','cleanup-selected','cleanup-open-folder',
                'query-nic-game-session','query-nic-gaming','apply-nic-gaming','restore-nic-gaming','query-nic-connection',
                'query-nic-path-test','enable-nic-teredo','restore-nic-teredo','launch-mw4') } {
            return ('windows_free_' + $Action.ToLowerInvariant())
        }
    }
    return ''
}
