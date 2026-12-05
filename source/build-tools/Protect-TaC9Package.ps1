Set-StrictMode -Version 2.0

function ConvertTo-TaC9IntegrityBase64 {
    param([Parameter(Mandatory=$true)][string]$Value)
    return [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($Value))
}

function Get-TaC9IntegritySha256 {
    param([Parameter(Mandatory=$true)][string]$Path)
    $stream = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        return ([BitConverter]::ToString($sha.ComputeHash($stream))).Replace('-', '').ToUpperInvariant()
    } finally {
        $sha.Dispose()
        $stream.Dispose()
    }
}

function Get-TaC9IntegrityPublicKeyFingerprint {
    param([Parameter(Mandatory=$true)][string]$PublicKeyXml)
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        return ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($PublicKeyXml.Trim())))).Replace('-', '').ToUpperInvariant()
    } finally {
        $sha.Dispose()
    }
}

function Test-TaC9IntegrityProtectedFile {
    param([Parameter(Mandatory=$true)][string]$RelativePath)
    $normalized = $RelativePath.Replace('/', '\')
    $extension = [IO.Path]::GetExtension($normalized).ToLowerInvariant()
    if ($normalized.StartsWith('PremiumUI\', [StringComparison]::OrdinalIgnoreCase)) { return $true }
    if ($normalized.StartsWith('Assets\', [StringComparison]::OrdinalIgnoreCase)) { return $true }
    if ($normalized -match '(?i)^Apps\\[^\\]+\\Assets\\') { return $true }
    if ($extension -in @('.exe','.dll','.config','.json','.pow','.nip','.html','.png','.webp','.jpg','.jpeg','.ico')) { return $true }
    if ($normalized -in @(
        'Apps\GPU\Included Files\NVIDIA Profile Inspector\621.24.txt',
        'Apps\GPU\Included Files\NVIDIA Profile Inspector\Reference.xml',
        'Apps\GPU\Text Notes\04_NVCLEANSTALL_SETTINGS_TO_APPLY.txt'
    )) { return $true }
    return $false
}

function New-TaC9GeneratedIntegritySource {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)][string]$TemplatePath,
        [Parameter(Mandatory=$true)][string]$PublicKeyPath,
        [Parameter(Mandatory=$true)][string]$OutputPath
    )

    $template = [IO.File]::ReadAllText([IO.Path]::GetFullPath($TemplatePath))
    $publicKeyXml = [IO.File]::ReadAllText([IO.Path]::GetFullPath($PublicKeyPath)).Trim()
    if ($publicKeyXml -notmatch '^<RSAKeyValue>.*</RSAKeyValue>$') { throw 'The TaC9 integrity public key is invalid.' }
    $token = '__TAC9_PUBLIC_KEY_XML_BASE64__'
    if (($template.Split(@($token), [StringSplitOptions]::None).Count - 1) -ne 1) {
        throw 'The TaC9 integrity source template must contain exactly one public-key token.'
    }
    $generated = $template.Replace($token, (ConvertTo-TaC9IntegrityBase64 -Value $publicKeyXml))
    [IO.File]::WriteAllText([IO.Path]::GetFullPath($OutputPath), $generated, [Text.UTF8Encoding]::new($false))
    return [pscustomobject]@{
        Source = [IO.Path]::GetFullPath($OutputPath)
        PublicKeyFingerprint = Get-TaC9IntegrityPublicKeyFingerprint -PublicKeyXml $publicKeyXml
    }
}

function New-TaC9SignedIntegrityManifest {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)][string]$PackageRoot,
        [Parameter(Mandatory=$true)][string]$LauncherStub,
        [Parameter(Mandatory=$true)][string]$PrivateKeyPath,
        [Parameter(Mandatory=$true)][string]$PublicKeyPath,
        [Parameter(Mandatory=$true)][string]$Version,
        [string]$BuildId = ([Guid]::NewGuid().ToString('D'))
    )

    $PackageRoot = [IO.Path]::GetFullPath($PackageRoot).TrimEnd('\')
    $LauncherStub = [IO.Path]::GetFullPath($LauncherStub)
    $PrivateKeyPath = [IO.Path]::GetFullPath($PrivateKeyPath)
    $PublicKeyPath = [IO.Path]::GetFullPath($PublicKeyPath)
    foreach ($path in @($PackageRoot,$LauncherStub,$PrivateKeyPath,$PublicKeyPath)) {
        if (-not (Test-Path -LiteralPath $path)) { throw "TaC9 integrity input is missing: $path" }
    }

    $manifestPath = Join-Path $PackageRoot '.tac9-integrity.v1'
    $signaturePath = Join-Path $PackageRoot '.tac9-integrity.v1.sig'
    Remove-Item -LiteralPath $manifestPath,$signaturePath -Force -ErrorAction SilentlyContinue

    $publicKeyXml = [IO.File]::ReadAllText($PublicKeyPath).Trim()
    $privateKeyXml = [IO.File]::ReadAllText($PrivateKeyPath).Trim()
    if ($privateKeyXml -notmatch '<D>') { throw 'The TaC9 integrity private key does not contain private RSA parameters.' }
    if ($PackageRoot.StartsWith((Split-Path -Parent $PrivateKeyPath) + '\', [StringComparison]::OrdinalIgnoreCase)) {
        throw 'The private TaC9 signing key must never be stored inside the customer package.'
    }

    $metadata = [ordered]@{
        product = 'TaC9 PC Optimization Suite V2'
        issuer = 'TaC-_-9s PC Optimizations'
        version = $Version
        build_id = $BuildId
        built_at_utc = [DateTime]::UtcNow.ToString('o')
        public_key_sha256 = Get-TaC9IntegrityPublicKeyFingerprint -PublicKeyXml $publicKeyXml
        policy = 'signed-brand-and-engine-integrity-v1'
    }

    $lines = New-Object Collections.Generic.List[string]
    $lines.Add('TAC9-INTEGRITY-V1')
    foreach ($entry in $metadata.GetEnumerator()) {
        $lines.Add(('meta|{0}|{1}' -f $entry.Key,(ConvertTo-TaC9IntegrityBase64 -Value ([string]$entry.Value))))
    }

    $stubItem = Get-Item -LiteralPath $LauncherStub
    $lines.Add(('stub|{0}|{1}' -f $stubItem.Length,(Get-TaC9IntegritySha256 -Path $LauncherStub)))

    $protectedFiles = @(Get-ChildItem -LiteralPath $PackageRoot -Recurse -File | ForEach-Object {
        $relative = $_.FullName.Substring($PackageRoot.Length + 1)
        if (Test-TaC9IntegrityProtectedFile -RelativePath $relative) {
            [pscustomobject]@{ Item = $_; Relative = $relative.Replace('\','/') }
        }
    } | Sort-Object Relative)
    if ($protectedFiles.Count -lt 20) { throw 'The TaC9 integrity manifest selected too few protected files.' }

    foreach ($file in $protectedFiles) {
        $lines.Add(('file|{0}|{1}|{2}' -f
            $file.Item.Length,
            (Get-TaC9IntegritySha256 -Path $file.Item.FullName),
            (ConvertTo-TaC9IntegrityBase64 -Value $file.Relative)))
    }

    $manifestText = ($lines -join "`n") + "`n"
    $manifestBytes = [Text.UTF8Encoding]::new($false).GetBytes($manifestText)
    [IO.File]::WriteAllBytes($manifestPath, $manifestBytes)

    $rsa = New-Object Security.Cryptography.RSACryptoServiceProvider
    try {
        $rsa.PersistKeyInCsp = $false
        $rsa.FromXmlString($privateKeyXml)
        $derivedPublic = $rsa.ToXmlString($false)
        if (-not [string]::Equals($derivedPublic,$publicKeyXml,[StringComparison]::Ordinal)) {
            throw 'The TaC9 integrity public and private signing keys do not match.'
        }
        $signature = $rsa.SignData($manifestBytes, 'SHA256')
    } finally {
        $rsa.Dispose()
        $privateKeyXml = $null
    }
    [IO.File]::WriteAllText($signaturePath, [Convert]::ToBase64String($signature), [Text.Encoding]::ASCII)

    return [pscustomobject]@{
        BuildId = $BuildId
        Manifest = $manifestPath
        Signature = $signaturePath
        ProtectedFileCount = $protectedFiles.Count
        PublicKeyFingerprint = [string]$metadata.public_key_sha256
        LauncherStubSha256 = Get-TaC9IntegritySha256 -Path $LauncherStub
    }
}
