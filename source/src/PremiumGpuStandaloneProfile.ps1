# Standalone profile Apply is deliberately separate from driver-install finalizers.
# Only the bundled file is imported; no extra per-setting overrides are appended.
function Invoke-TaC9StandaloneNpiProfile {
    [CmdletBinding()]
    param()
    Assert-TaC9GpuProfileMutationReady
    if (-not (Test-Path -LiteralPath $NpiBundledProfile -PathType Leaf) -or
        -not (Test-Path -LiteralPath $NpiBundledExe -PathType Leaf)) {
        throw 'The bundled NVIDIA Profile Inspector or TaC9 profile is missing.'
    }
    $hash = (Get-FileHash -LiteralPath $NpiBundledProfile -Algorithm SHA256 -ErrorAction Stop).Hash
    $result = Invoke-TaC9NvidiaTextProfileImport -NpiExecutable $NpiBundledExe -ProfilePath $NpiBundledProfile -ProfileOnly
    if (-not $result -or $result.Success -ne $true) { throw 'NVIDIA did not confirm that the bundled profile was saved.' }
    $result | Add-Member -NotePropertyName ProfileHash -NotePropertyValue $hash -Force
    $result | Add-Member -NotePropertyName ProfileOnly -NotePropertyValue $true -Force
    return $result
}
