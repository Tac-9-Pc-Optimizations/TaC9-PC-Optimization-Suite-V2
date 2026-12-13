function Copy-TaC9NpiPackageToDesktop {
    param([string]$UpdatedFolderOverride = '',[switch]$SkipBroadCleanup)
    try {
        $bundledNpiFolder = Join-Path $ScriptRoot 'Included Files\NVIDIA Profile Inspector'
        $bundledExe = Join-Path $bundledNpiFolder 'nvidiaProfileInspector.exe'
        # Every apply route uses the profile supplied with this Suite build.
        # A separately updated Inspector engine must not bring an old TXT back.
        $profileSource = Join-Path $bundledNpiFolder '617.42.txt'
        if (-not (Test-Path -LiteralPath $profileSource -PathType Leaf)) { throw 'The bundled 617.42.txt NVIDIA profile is missing.' }
        [void](Stop-TaC9NpiInstances)
        $srcInfo = Get-TaC9LatestNpiSourceFolder -BundledFolder $bundledNpiFolder -UpdatedFolder $UpdatedFolderOverride
        $srcNpiFolder = [IO.Path]::GetFullPath([string]$srcInfo.Folder).TrimEnd('\')
        $srcExe = [string]$srcInfo.Exe
        $srcVersion = Get-TaC9NpiExecutableVersion $srcExe
        $bundledVersion = Get-TaC9NpiExecutableVersion $bundledExe
        if ($srcVersion -lt $bundledVersion) { throw "Refusing NVIDIA Profile Inspector $srcVersion because the bundled engine is $bundledVersion." }
        $srcHash = (Get-FileHash -LiteralPath $srcExe -Algorithm SHA256 -ErrorAction Stop).Hash
        $profileHash = (Get-FileHash -LiteralPath $profileSource -Algorithm SHA256 -ErrorAction Stop).Hash
        $desktopRoot = [IO.Path]::GetFullPath($NpiDesktopFolder).TrimEnd('\')
        [void](New-Item -ItemType Directory -Path $desktopRoot -Force)
        # Refresh only tool files. Do not delete the user's folder or other exports.
        foreach ($file in Get-ChildItem -LiteralPath $srcNpiFolder -Recurse -File -ErrorAction Stop) {
            if ($file.Extension -ieq '.nip' -or ($file.Extension -ieq '.txt' -and $file.Name -ine 'LICENSE.txt')) { continue }
            $relative = $file.FullName.Substring($srcNpiFolder.Length + 1)
            $destination = [IO.Path]::GetFullPath((Join-Path $desktopRoot $relative))
            if (-not $destination.StartsWith($desktopRoot + '\',[StringComparison]::OrdinalIgnoreCase)) { throw 'Unexpected NVIDIA tool destination.' }
            [void](New-Item -ItemType Directory -Path (Split-Path $destination -Parent) -Force)
            if ($file.FullName -ine $destination) { Copy-Item -LiteralPath $file.FullName -Destination $destination -Force -ErrorAction Stop }
        }
        $desktopExe = Join-Path $desktopRoot 'nvidiaProfileInspector.exe'
        $desktopVersion = Get-TaC9NpiExecutableVersion $desktopExe
        $desktopHash = (Get-FileHash -LiteralPath $desktopExe -Algorithm SHA256 -ErrorAction Stop).Hash
        if ($desktopVersion -ne $srcVersion -or $desktopHash -ne $srcHash) { throw 'NVIDIA Profile Inspector copy verification failed.' }
        $profileDestination = Join-Path $desktopRoot '617.42.txt'
        $existingHash = if (Test-Path -LiteralPath $profileDestination -PathType Leaf) {
            (Get-FileHash -LiteralPath $profileDestination -Algorithm SHA256 -ErrorAction Stop).Hash
        }
        if ($existingHash -ne $profileHash) {
            # This release reuses an older filename. Preserve a custom same-name
            # export atomically, and retire only the known original Suite bytes.
            $suffix = [guid]::NewGuid().ToString('N')
            $temporary = Join-Path $desktopRoot ("617.42-$suffix.tmp")
            try {
                [IO.File]::Copy($profileSource, $temporary)
                if ((Get-FileHash -LiteralPath $temporary -ErrorAction Stop).Hash -ne $profileHash) { throw 'NVIDIA profile staging failed.' }
                if ($existingHash) {
                    $preserved = Join-Path $desktopRoot ("617.42 - previous $suffix.txt")
                    [IO.File]::Replace($temporary, $profileDestination, $preserved)
                    if ((Get-FileHash -LiteralPath $preserved -ErrorAction Stop).Hash -eq '58B8859112FBA87B5923133B19F9A707D3C0E5C3649CA0387662D76BADF97D97') {
                        Remove-Item -LiteralPath $preserved -Force -ErrorAction Stop
                    }
                } else {
                    [IO.File]::Move($temporary, $profileDestination)
                }
            } finally {
                if ([IO.File]::Exists($temporary)) { [IO.File]::Delete($temporary) }
            }
        }
        if ((Get-FileHash -LiteralPath $profileDestination -Algorithm SHA256 -ErrorAction Stop).Hash -ne $profileHash) { throw 'NVIDIA profile copy verification failed.' }
        # Retire only byte-identical Suite exports after the replacement verifies.
        # Other user exports, including modified files with these names, stay intact.
        $retiredProfiles = @{
            '621.24.txt' = '865DA97C8EF232D6424CC69BA166F75D0BF0D047ACB6EC37A2D8B2674365434E'
            '621.14.txt' = '6C36D24C7395F6BE12AB37F4DB103CE2540189625F68E9264A939175CB2CBE9D'
            '620.21.txt' = '0A4D1558A5EDC7736D895AFC902BD666CBBD36617CCB139FB6D7F122C12CE8C8'
            '617.21.txt' = 'F1AE0B7B1DAF8744AA3E8A37B304B43A6DEB9F80F5533310FB7E6782A3F5E0FC'
            '617.14_.txt' = 'A104E72E6D21AE7EC5391AAEDB4868471B1510B29C6E6CBC9D37FC5E369F8F3E'
            '616.56.txt' = '30FEED3F1E10A1EE4723DC826A545F7B9177D4193143825E87E1D36DEE9A89B6'
            'best.txt' = '5F719CE4B7CF25718952E4360BD7CA7C89AC662F2B8F566C4BF8B99A292D7EFB'
        }
        foreach ($entry in $retiredProfiles.GetEnumerator()) {
            $retired = Join-Path $desktopRoot $entry.Key
            if ((Test-Path -LiteralPath $retired -PathType Leaf) -and (Get-FileHash -LiteralPath $retired).Hash -eq $entry.Value) {
                Remove-Item -LiteralPath $retired -Force -ErrorAction Stop
            }
        }
        @('TaC9 NVIDIA Profile Inspector', '', 'Suite profile: 617.42.txt', ('SHA-256: ' + $profileHash), '', 'Use Apply NVIDIA Profile Inspector in GPU Studio to apply this profile.', 'Opening Inspector by itself lets you review or edit the saved driver settings.') | Set-Content -LiteralPath (Join-Path $desktopRoot 'READ_ME_IMPORT_PROFILE.txt') -Encoding UTF8
        return [pscustomobject]@{Success=$true;Message='Copied and verified NVIDIA Profile Inspector and 617.42.txt.';Folder=$desktopRoot;Exe=$desktopExe;Profile=$profileDestination;Source=$srcInfo.Source;Version=$desktopVersion;Sha256=$desktopHash}
    } catch {
        return [pscustomobject]@{Success=$false;Message=$_.Exception.Message;Folder=$NpiDesktopFolder;Exe=$null;Profile=$NpiBundledProfile;Source='Error';Version=$null;Sha256=$null}
    }
}
