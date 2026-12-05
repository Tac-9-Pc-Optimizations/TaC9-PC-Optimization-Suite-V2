function Expand-TaC9EmbeddedWindowsScripts {
    # Each payload has its own cache. An old release's marker cannot select an
    # old DISM/SFC script, and missing or modified repair files are refreshed.
    $expectedDirectory = Join-Path $RuntimeBase 'Scripts_v3___ARCHIVE_ID_SHORT__'
    if ([IO.Path]::GetFullPath($ScriptsDir) -ne [IO.Path]::GetFullPath($expectedDirectory)) {
        throw 'Windows repair cache path does not match this Suite payload.'
    }
    $marker=Join-Path $ScriptsDir '.tac9___ARCHIVE_ID__.marker'
    $expected=@{
__REPAIR_HASHES__
    }
    function Test-TaC9RepairCache {
        foreach ($item in $expected.GetEnumerator()) {
            $file=Join-Path $ScriptsDir $item.Key
            if (-not [IO.File]::Exists($file)) { return $false }
            if (([IO.File]::GetAttributes($file) -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw 'Windows repair cache contains a linked file.' }
            $sha=[Security.Cryptography.SHA256]::Create(); $stream=[IO.File]::OpenRead($file)
            try { $actual=[BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-','') }
            finally { $stream.Dispose(); $sha.Dispose() }
            if ($actual -ne $item.Value) { return $false }
        }
        return $true
    }
    if ([IO.Directory]::Exists($ScriptsDir) -and (([IO.File]::GetAttributes($ScriptsDir) -band [IO.FileAttributes]::ReparsePoint) -ne 0)) {
        throw 'Windows repair cache must be a regular directory.'
    }
    if ([IO.File]::Exists($marker) -and (Test-TaC9RepairCache)) { return }
    [void][IO.Directory]::CreateDirectory($ScriptsDir)
    $b64 = @'
__SCRIPT_ARCHIVE__
'@
    Add-Type -AssemblyName System.IO.Compression
    $memory=[IO.MemoryStream]::new([Convert]::FromBase64String($b64))
    $zip=[IO.Compression.ZipArchive]::new($memory)
    try {
        $root=[IO.Path]::GetFullPath($ScriptsDir).TrimEnd('\')+'\'
        foreach ($entry in $zip.Entries) {
            $target=[IO.Path]::GetFullPath((Join-Path $ScriptsDir $entry.FullName))
            if (-not $target.StartsWith($root,[StringComparison]::OrdinalIgnoreCase)) { throw 'Windows script archive contains an invalid path.' }
            # Refuse links anywhere below the designated runtime directory.
            $probe=$target
            while ($probe.Length -ge $root.Length) {
                if (([IO.File]::Exists($probe) -or [IO.Directory]::Exists($probe)) -and (([IO.File]::GetAttributes($probe) -band [IO.FileAttributes]::ReparsePoint) -ne 0)) { throw 'Windows script extraction encountered a linked path.' }
                $probe=[IO.Path]::GetDirectoryName($probe)
            }
            if ([string]::IsNullOrEmpty($entry.Name)) { [void][IO.Directory]::CreateDirectory($target); continue }
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target))
            $inputStream=$entry.Open(); $outputStream=[IO.File]::Open($target,[IO.FileMode]::Create,[IO.FileAccess]::Write)
            try { $inputStream.CopyTo($outputStream) } finally { $inputStream.Dispose(); $outputStream.Dispose() }
        }
    } finally { $zip.Dispose(); $memory.Dispose() }
    if (-not (Test-TaC9RepairCache)) { throw 'Windows repair scripts failed verification after extraction.' }
    # Retain the shared power-plan assets without deleting an existing runtime.
    $srcIncluded=Join-Path $AppRoot 'Included Files'
    $dstIncluded=Join-Path $RuntimeBase 'Included Files'
    if (Test-Path -LiteralPath $srcIncluded) {
        if ((Test-Path -LiteralPath $dstIncluded) -and (([IO.File]::GetAttributes($dstIncluded) -band [IO.FileAttributes]::ReparsePoint) -ne 0)) { throw 'Included Files cache must be a regular directory.' }
        Copy-Item -LiteralPath $srcIncluded -Destination $RuntimeBase -Recurse -Force -ErrorAction Stop
    }
    [IO.File]::WriteAllText($marker,'__ARCHIVE_ID__')
    try { [IO.File]::SetAttributes($ScriptsDir,([IO.File]::GetAttributes($ScriptsDir) -bor [IO.FileAttributes]::Hidden -bor [IO.FileAttributes]::System)) } catch {}
}
