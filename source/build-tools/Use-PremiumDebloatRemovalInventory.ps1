param([Parameter(Mandatory)][string]$Source)

function Set-RetainedDebloatText {
    param([string]$FunctionName,[string]$Original,[string]$Replacement)
    $marker='function '+$FunctionName+' {'
    $start=$script:Source.IndexOf($marker,[StringComparison]::Ordinal)
    if ($start -lt 0) { throw "Missing retained function $FunctionName." }
    $end=$script:Source.IndexOf('function ',$start+$marker.Length,[StringComparison]::Ordinal)
    if ($end -lt 0) { throw "Missing boundary for $FunctionName." }
    $body=$script:Source.Substring($start,$end-$start)
    if ($body.Contains($Replacement)) { return }
    if ($body.IndexOf($Original,[StringComparison]::Ordinal) -lt 0 -or $body.IndexOf($Original) -ne $body.LastIndexOf($Original)) {
        throw "Expected a unique staging anchor in $FunctionName."
    }
    $script:Source=$script:Source.Substring(0,$start)+$body.Replace($Original,$Replacement)+$script:Source.Substring($end)
}

Set-RetainedDebloatText 'Remove-TaC9AppxPackage' '$pkgs = @(Get-AppxPackage -AllUsers -ErrorAction SilentlyContinue | Where-Object {' '$pkgs = @(Get-TaC9PremiumRemovalPackages -App $App | Where-Object {'
Set-RetainedDebloatText 'Remove-TaC9AppxPackage' '$provPkgs = @(Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue | Where-Object {' '$provPkgs = @(Get-TaC9PremiumRemovalProvisionedPackages -App $App | Where-Object {'
Set-RetainedDebloatText 'Invoke-TaC9UninstallCommand' 'param([string]$CommandLine, [string]$AppName)' 'param([string]$CommandLine, [string]$AppName, [ref]$ExitCode)'
Set-RetainedDebloatText 'Invoke-TaC9UninstallCommand' '        return $true' ('        if ($null -ne $ExitCode) { $ExitCode.Value = $p.ExitCode }'+[Environment]::NewLine+'        return ($p.ExitCode -in @(0,1641,3010))')
Set-RetainedDebloatText 'Remove-TaC9Win32App' 'param($App, [bool]$DeepClean = $false)' 'param($App, [bool]$DeepClean = $false, [ref]$ExitCode)'
Set-RetainedDebloatText 'Remove-TaC9Win32App' '$removed = Invoke-TaC9UninstallCommand -CommandLine $cmd -AppName $name' ('$processExit = $null'+[Environment]::NewLine+'    $removed = Invoke-TaC9UninstallCommand -CommandLine $cmd -AppName $name -ExitCode ([ref]$processExit)'+[Environment]::NewLine+'    if ($null -ne $ExitCode) { $ExitCode.Value = $processExit }')
Set-RetainedDebloatText 'Get-TaC9Win32InstalledApps' 'RegistryKey = [string]$key.PSPath' ('RegistryKey = [string]$key.PSPath'+[Environment]::NewLine+'                        Publisher = $publisher'+[Environment]::NewLine+'                        DisplayVersion = $version')
$Source
