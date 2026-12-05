param([Parameter(Mandatory)][string]$Source)
# The retained remover is shared with manual Debloat. Only Personal Settings supplies a verified inventory.
$first=$Source.IndexOf('function Remove-TaC9AppxPackage {',[StringComparison]::Ordinal)
$end=$Source.IndexOf('function ',$first+10,[StringComparison]::Ordinal)
if($first -lt 0 -or $end -le $first){throw 'The retained AppX remover could not be located.'}
$body=$Source.Substring($first,$end-$first)
$old='$pkgs = @(Get-AppxPackage -AllUsers -ErrorAction SilentlyContinue | Where-Object {'
$new='$pkgs = @(Get-TaC9PremiumRemovalPackages -App $App | Where-Object {'
if($body.Contains($new)){return $Source}
if($body.IndexOf($old,[StringComparison]::Ordinal) -lt 0 -or $body.IndexOf($old) -ne $body.LastIndexOf($old)){throw 'Expected exactly one installed-package read in the retained AppX remover.'}
$Source.Substring(0,$first)+$body.Replace($old,$new)+$Source.Substring($end)
