# Free actions retain signed, expiring, single-use Suite runtime tickets.
# An NPI/status ticket cannot authorize driver installation or another action.
$taC9GuardTicket = Get-TaC9GuardArgument -Values @($args) -Name 'premium-ticket-file'
$taC9GuardAction = ([string](Get-TaC9GuardArgument -Values @($args) -Name 'premium-action')).Trim().ToLowerInvariant()
$taC9GuardApp = switch ($taC9GuardAction) {
    'npi' { 'gpu_npi_free' }
    'query-state' { 'gpu_state_free' }
    default { 'gpu_debloat' }
}
if (-not (Test-TaC9StableLauncherAuthorization -AppId $taC9GuardApp -TicketPath $taC9GuardTicket)) {
    if ([string]::IsNullOrWhiteSpace($taC9GuardAction)) {
        try {
            Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue
            [System.Windows.Forms.MessageBox]::Show(
                "Open TaC9 GPU Studio from the official protected TaC9 suite.",
                'TaC9 Protected Runtime',
                [System.Windows.Forms.MessageBoxButtons]::OK,
                [System.Windows.Forms.MessageBoxIcon]::Error) | Out-Null
        } catch {}
    }
    exit 66
}
