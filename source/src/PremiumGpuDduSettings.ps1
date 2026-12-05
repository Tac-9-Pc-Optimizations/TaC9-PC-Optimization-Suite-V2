# DDU 18.1.5.7 loads CommonApplicationData\DisplayDriverUninstaller\Settings.xml
# before the portable Settings\Settings.xml, then sets UseRoamingConfig from
# the file it loaded. Do not infer the effective file from that XML checkbox.
# Verified against Wagnard/display-drivers-uninstaller commit
# ef48ce6a0571019b73a226e18eb2ab131d3a6a48: AppPaths.vb and AppSettings.vb.
# PreventWinUpdate is also a DDU UI reflection of Windows driver-search state;
# verifying XML alone does not prove Windows Update is currently blocked.
# The Suite's separately owned temporary update pause remains responsible for
# that protection. This helper does not change Windows registry settings.

function Get-TaC9AutoDduManagedSettingNames {
    @('RemoveNvidiaDirs','RemoveGFE','RemoveNVBROADCAST','RemoveNVCP','SaveLogs','PreventWinUpdate')
}

function Get-TaC9AutoDduRoamingSettingsPath {
    $common = [Environment]::GetFolderPath([Environment+SpecialFolder]::CommonApplicationData)
    if ([string]::IsNullOrWhiteSpace($common)) { throw 'The DDU shared settings location could not be determined.' }
    Join-Path $common 'DisplayDriverUninstaller\Settings.xml'
}

function Get-TaC9AutoDduEffectiveSettingsPath {
    param([Parameter(Mandatory=$true)][string]$ExecutablePath)
    $roaming = Get-TaC9AutoDduRoamingSettingsPath
    # Inspect with Get-Item rather than silently treating access denied as absent.
    $readError=@()
    $item = Get-Item -LiteralPath $roaming -Force -ErrorAction SilentlyContinue -ErrorVariable readError
    if ($readError -and @($readError | Where-Object { $_.CategoryInfo.Category -ne 'ObjectNotFound' }).Count) {
        throw 'The DDU shared settings location could not be inspected.'
    }
    if ($item) {
        if ($item.PSIsContainer) { throw 'The DDU shared settings path is a directory, not a settings file.' }
        return $item.FullName
    }
    $portable = Join-Path (Split-Path -Parent ([IO.Path]::GetFullPath($ExecutablePath))) 'settings\Settings.xml'
    $item = Get-Item -LiteralPath $portable -Force -ErrorAction Stop
    if ($item.PSIsContainer) { throw 'The DDU portable settings path is a directory, not a settings file.' }
    return $item.FullName
}

function Read-TaC9AutoDduSettingsFile {
    param([Parameter(Mandatory=$true)][string]$Path)
    $attributes = [IO.File]::GetAttributes($Path)
    if (($attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw 'DDU settings cannot be a file link.' }
    $bytes = [IO.File]::ReadAllBytes($Path)
    if ($bytes.Length -gt 1048576) { throw 'The DDU settings file is unexpectedly large.' }
    $stream = $null; $reader = $null
    try {
        $stream = [IO.MemoryStream]::new($bytes, $false)
        $options = [Xml.XmlReaderSettings]::new()
        $options.DtdProcessing = [Xml.DtdProcessing]::Prohibit
        $options.XmlResolver = $null
        $reader = [Xml.XmlReader]::Create($stream, $options)
        $document = [Xml.XmlDocument]::new()
        $document.PreserveWhitespace = $true
        $document.XmlResolver = $null
        $document.Load($reader)
    } finally {
        if ($reader) { $reader.Dispose() }
        if ($stream) { $stream.Dispose() }
    }
    $root = $document.DocumentElement
    if (-not $root -or $root.Name -ine 'DisplayDriverUninstaller' -or $root.NamespaceURI) { throw 'The DDU settings root is not recognized.' }
    $versions = @($root.Attributes | Where-Object Name -ieq 'Version')
    $version=$null
    if ($versions.Count -ne 1 -or [string]$versions[0].Value -notmatch '^\d+\.\d+\.\d+\.\d+$' -or -not [version]::TryParse([string]$versions[0].Value,[ref]$version)) { throw 'The DDU settings version is missing or invalid.' }
    $children = @($root.ChildNodes | Where-Object NodeType -eq ([Xml.XmlNodeType]::Element))
    if ($children.Count -ne 1 -or $children[0].Name -ine 'Settings' -or $children[0].NamespaceURI) { throw 'The DDU settings layout is not recognized.' }
    $settings = $children[0]
    $names = @{}
    foreach ($node in @($settings.ChildNodes | Where-Object NodeType -eq ([Xml.XmlNodeType]::Element))) {
        if ($node.NamespaceURI -or $names.ContainsKey($node.Name) -or @($node.ChildNodes | Where-Object NodeType -eq ([Xml.XmlNodeType]::Element)).Count) {
            throw 'The DDU settings contain duplicate, nested, or namespaced entries.'
        }
        $names[$node.Name] = $node
    }
    [pscustomobject]@{ Path=$Path; Bytes=$bytes; Document=$document; Settings=$settings; Entries=$names; Attributes=$attributes }
}

function Assert-TaC9AutoDduManagedSettings {
    param([Parameter(Mandatory=$true)]$SettingsFile)
    foreach ($name in Get-TaC9AutoDduManagedSettingNames) {
        $entry = $SettingsFile.Entries[$name]
        if (-not $entry -or ([string]$entry.InnerText).Trim() -ine 'True') { throw ('DDU did not retain the required setting: ' + $name + '.') }
    }
}

function Save-TaC9AutoDduSettingsFile {
    param([Parameter(Mandatory=$true)]$SettingsFile)
    if (($SettingsFile.Attributes -band [IO.FileAttributes]::ReadOnly) -ne 0) { throw 'The DDU settings file is read-only.' }
    $path = [string]$SettingsFile.Path
    $temporary = $path + '.tac9-' + [guid]::NewGuid().ToString('N') + '.tmp'
    $writer = $null
    try {
        $options = [Xml.XmlWriterSettings]::new()
        $options.Encoding = [Text.UTF8Encoding]::new($false)
        $options.Indent = $false
        $options.NewLineHandling = [Xml.NewLineHandling]::None
        $writer = [Xml.XmlWriter]::Create($temporary, $options)
        $SettingsFile.Document.Save($writer)
        $writer.Dispose(); $writer = $null
        Assert-TaC9AutoDduManagedSettings (Read-TaC9AutoDduSettingsFile $temporary)
        $current = [IO.File]::ReadAllBytes($path)
        if ([Convert]::ToBase64String($current) -cne [Convert]::ToBase64String([byte[]]$SettingsFile.Bytes)) {
            throw 'DDU settings changed while they were being prepared. Close DDU and try again.'
        }
        # Replace an existing file atomically; never truncate it in place or
        # fall back to a non-atomic overwrite when permissions prevent repair.
        [IO.File]::Replace($temporary, $path, [NullString]::Value)
    } finally {
        if ($writer) { $writer.Dispose() }
        if ([IO.File]::Exists($temporary)) { [IO.File]::Delete($temporary) }
    }
}

function Confirm-TaC9AutoDduNvidiaRemovalSettings {
    try {
        $path = Get-TaC9AutoDduEffectiveSettingsPath -ExecutablePath $DduExe
        $file = Read-TaC9AutoDduSettingsFile -Path $path
        $changed = [Collections.Generic.List[string]]::new()
        foreach ($name in Get-TaC9AutoDduManagedSettingNames) {
            $node = $file.Entries[$name]
            if (-not $node) {
                $node = $file.Document.CreateElement($name)
                $null = $file.Settings.AppendChild($node)
                $file.Entries[$name] = $node
            }
            if ([string]$node.InnerText -cne 'True') {
                $node.InnerText = 'True'
                $changed.Add($name)
            }
        }
        if ($changed.Count) { Save-TaC9AutoDduSettingsFile -SettingsFile $file }
        # Always reread the effective file, including the no-change case.
        $effectivePath = Get-TaC9AutoDduEffectiveSettingsPath -ExecutablePath $DduExe
        if (-not [string]::Equals($path, $effectivePath, [StringComparison]::OrdinalIgnoreCase)) { throw 'The effective DDU settings location changed during preparation.' }
        Assert-TaC9AutoDduManagedSettings (Read-TaC9AutoDduSettingsFile -Path $path)
        if ($changed.Count) { Write-TaC9AutoLog ('DDU SETTINGS PREPARED: ' + ($changed -join ', ') + '=True in ' + $path + '. Unrelated options were preserved.') }
        Write-TaC9AutoLog ('DDU SETTINGS VERIFIED: ' + ((Get-TaC9AutoDduManagedSettingNames) -join '=True; ') + '=True. Effective settings: ' + $path + '. Windows Update protection is handled separately by this run.')
        return $true
    } catch {
        throw ('DDU settings could not be prepared and verified: ' + $_.Exception.Message + ' No cleanup was started.')
    }
}
