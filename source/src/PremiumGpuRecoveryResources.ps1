function Get-TaC9NvidiaPublicVersion {
    param([Parameter(Mandatory)][string]$WindowsVersion)
    if ($WindowsVersion -notmatch '^\d+\.\d+\.(\d+)\.(\d+)$') { throw 'Unrecognized NVIDIA driver version.' }
    $number=(([int]$Matches[1] % 10)*10000)+[int]$Matches[2]
    '{0}.{1:00}' -f [int][math]::Floor($number/100),($number % 100)
}

function Assert-TaC9NvidiaInstallerSignature {
    param([Parameter(Mandatory)][string]$Path)
    $signature=Get-AuthenticodeSignature -LiteralPath $Path -ErrorAction Stop
    if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch '(^|,\s*)O=NVIDIA Corporation(,|$)') {
        throw 'The original driver installer does not have a valid NVIDIA signature.'
    }
}

function Test-TaC9GpuRecoveryResourceContents {
    param([Parameter(Mandatory)]$Inventory,[Parameter(Mandatory)][string]$ExpandedPath)
    $versions=@($Inventory.gpu.DriverVersion | Sort-Object -Unique)
    if ($versions.Count -ne 1) { throw 'Mixed installed GPU driver versions require separate recovery support.' }
    $publicVersion=Get-TaC9NvidiaPublicVersion $versions[0]
    $matchesFound=@()
    foreach ($gpu in $Inventory.gpu) {
        $binding=@($Inventory.devices | Where-Object DeviceID -EQ $gpu.PNPDeviceID)
        if ($binding.Count -ne 1) { throw 'The original GPU driver binding is ambiguous.' }
        $package=@($Inventory.driverPackages | Where-Object Driver -EQ $binding[0].InfName)
        if ($package.Count -ne 1) { throw 'The original GPU package is missing.' }
        $infName=[IO.Path]::GetFileName($package[0].OriginalFileName)
        $inf=Join-Path $ExpandedPath ('Display.Driver\'+$infName)
        $text=[IO.File]::ReadAllText($inf)
        $versionMatch=[regex]::Match($text,'(?im)^\s*DriverVer\s*=\s*[^,]+,\s*([0-9.]+)\s*$')
        if (-not $versionMatch.Success -or $versionMatch.Groups[1].Value -ne $gpu.DriverVersion) { throw 'The recovery installer has a different driver version.' }
        $exactInf=(Get-FileHash -LiteralPath $inf -Algorithm SHA256).Hash -eq (Get-FileHash -LiteralPath $package[0].OriginalFileName -Algorithm SHA256).Hash
        $matchesFound+=[pscustomobject]@{device=$gpu.PNPDeviceID;inf=$infName;version=$gpu.DriverVersion;installerInfMatches=$exactInf;requiresExportedDriver=(-not $exactInf)}
    }
    # Companion installers must match, not merely be the latest available.
    $components=@()
    foreach ($program in $Inventory.programs) {
        switch -Regex ($program.name) {
            '^NVIDIA Graphics Driver ' { $expected=$publicVersion; $component='Display.Driver' }
            '^NVIDIA PhysX System Software' {
                $nvi=[xml][IO.File]::ReadAllText((Join-Path $ExpandedPath 'PhysX\PhysX.nvi'))
                $expected=[string]$nvi.SelectSingleNode('/nvi/strings/string[@name="version"]').value
                $component='PhysX'
            }
            '^NVIDIA Install Application$' {
                $expected=[Diagnostics.FileVersionInfo]::GetVersionInfo((Join-Path $ExpandedPath 'NVI2\NVI2.dll')).FileVersion
                $component='NVI2'
            }
            default { throw ('No exact recovery installer is available for '+$program.name+'. GPU cleanup is blocked.') }
        }
        if (-not $expected -or $expected -ne $program.version) { throw ('The recovery component version does not match '+$program.name+'.') }
        $components+=[pscustomobject]@{name=$program.name;version=$expected;component=$component}
    }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $apps=@()
    foreach ($app in $Inventory.storeApps) {
        $candidates=@()
        foreach ($file in @(Get-ChildItem -LiteralPath (Join-Path $ExpandedPath 'Display.Driver\NVCPL') -Filter '*.appx' -File -ErrorAction Stop)) {
            $archive=[IO.Compression.ZipFile]::OpenRead($file.FullName)
            try {
                $entry=$archive.GetEntry('AppxManifest.xml')
                if (-not $entry) { throw 'The Control Panel installer has no package manifest.' }
                $reader=[IO.StreamReader]::new($entry.Open())
                try { $xml=[xml]$reader.ReadToEnd() } finally { $reader.Dispose() }
                $identity=$xml.Package.Identity
                if ($identity.Name -eq $app.Name -and $identity.Version -eq $app.Version -and $identity.ProcessorArchitecture -eq 'x64') {
                    $signature=Get-AuthenticodeSignature -LiteralPath $file.FullName
                    if ($signature.Status -ne 'Valid') { throw 'The Control Panel package signature is invalid.' }
                    $license=Join-Path $file.DirectoryName ($file.BaseName+'_License1.xml')
                    if (-not (Test-Path -LiteralPath $license -PathType Leaf)) { throw 'The offline Control Panel license is missing.' }
                    $candidates+=[pscustomobject]@{name=$app.Name;version=$app.Version;file=('Display.Driver\NVCPL\'+$file.Name);license=('Display.Driver\NVCPL\'+[IO.Path]::GetFileName($license))}
                }
            } finally { $archive.Dispose() }
        }
        if ($candidates.Count -ne 1) { throw ('The original Store package is not available offline: '+$app.Name+' '+$app.Version) }
        $apps+=$candidates[0]
    }
    $exactInstaller=@($matchesFound | Where-Object requiresExportedDriver).Count -eq 0
    [pscustomobject]@{schemaVersion=1;driverVersion=$versions[0];publicVersion=$publicVersion;drivers=$matchesFound;components=$components;storeApps=$apps;companionResourcesMatched=$true;originalDriverInstallerMatched=$exactInstaller;canRestore=$false}
}

function Export-TaC9GpuRecoveryResources {
    param([Parameter(Mandatory)]$Inventory,[Parameter(Mandatory)][string]$Destination,[string]$Extractor,[string]$NpiExecutable,[string]$SourceInstaller)
    if (-not $Extractor) {
        if (-not $NpiExecutable) { throw 'The bundled recovery extractor could not be located.' }
        if (Get-Command TaC9-FindRoot -ErrorAction SilentlyContinue) {
            $suiteRoot=TaC9-FindRoot -Start (Split-Path $NpiExecutable -Parent)
            $Extractor=Join-Path $suiteRoot 'Update\Extractor\7z.exe'
        }
        if (-not $Extractor -or -not (Test-Path -LiteralPath $Extractor -PathType Leaf)) {
            $suiteRoot=Split-Path $NpiExecutable -Parent
            foreach ($level in 1..4) { $suiteRoot=Split-Path $suiteRoot -Parent }
            $Extractor=Join-Path $suiteRoot 'Update\Extractor\7z.exe'
        }
    }
    if (-not (Test-Path -LiteralPath $Extractor -PathType Leaf)) { throw 'The bundled recovery extractor is missing.' }
    if (Test-Path -LiteralPath $Destination) { throw 'Recovery resource destination must be new.' }
    [void](New-Item -ItemType Directory -Path $Destination -ErrorAction Stop)
    $versions=@($Inventory.gpu.DriverVersion | Sort-Object -Unique)
    if ($versions.Count -ne 1) { throw 'Mixed GPU versions are not supported.' }
    $version=Get-TaC9NvidiaPublicVersion $versions[0]
    $name=$version+'-desktop-win10-win11-64bit-international-dch-whql.exe'
    $installer=Join-Path $Destination 'original-driver.exe'
    $url='https://us.download.nvidia.com/Windows/'+$version+'/'+$name
    if ($SourceInstaller) { Copy-Item -LiteralPath $SourceInstaller -Destination $installer -ErrorAction Stop }
    else {
        $previousProtocol=[Net.ServicePointManager]::SecurityProtocol
        try {
            [Net.ServicePointManager]::SecurityProtocol=$previousProtocol -bor [Net.SecurityProtocolType]::Tls12
            Invoke-WebRequest -Uri $url -OutFile $installer -UseBasicParsing -TimeoutSec 600 -ErrorAction Stop
        } finally { [Net.ServicePointManager]::SecurityProtocol=$previousProtocol }
    }
    Assert-TaC9NvidiaInstallerSignature $installer
    $expanded=Join-Path $Destination 'expanded'
    # Extract data with the bundled archive tool; never launch the installer.
    & $Extractor x $installer ('-o'+$expanded) -y -bso0 -bsp0
    if ($LASTEXITCODE -ne 0) { throw 'The original driver installer could not be extracted.' }
    $result=Test-TaC9GpuRecoveryResourceContents -Inventory $Inventory -ExpandedPath $expanded
    $result | Add-Member NoteProperty installerSha256 (Get-FileHash -LiteralPath $installer -Algorithm SHA256).Hash
    $result | Add-Member NoteProperty sourceUrl $url
    Write-TaC9GpuBackupJson (Join-Path $Destination 'resources.json') $result
    $result
}
