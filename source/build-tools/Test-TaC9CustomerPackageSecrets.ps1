Set-StrictMode -Version 2.0

function Find-TaC9SecretSignatureInFile {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][object[]]$Signatures
    )
    $stream = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
    try {
        $buffer = New-Object byte[] (1024 * 1024)
        $carry = New-Object byte[] 0
        while (($read = $stream.Read($buffer, 0, $buffer.Length)) -gt 0) {
            $combined = New-Object byte[] ($carry.Length + $read)
            if ($carry.Length -gt 0) { [Array]::Copy($carry, 0, $combined, 0, $carry.Length) }
            [Array]::Copy($buffer, 0, $combined, $carry.Length, $read)
            $ascii = [Text.Encoding]::ASCII.GetString($combined)
            $unicode = [Text.Encoding]::Unicode.GetString($combined)
            foreach ($signature in $Signatures) {
                if ($ascii.IndexOf([string]$signature.Pattern, [StringComparison]::OrdinalIgnoreCase) -ge 0 -or
                    $unicode.IndexOf([string]$signature.Pattern, [StringComparison]::OrdinalIgnoreCase) -ge 0) {
                    return [string]$signature.Name
                }
            }
            foreach ($signature in $Signatures | Where-Object Regex) {
                if ([regex]::IsMatch($ascii, [string]$signature.Pattern, [Text.RegularExpressions.RegexOptions]::IgnoreCase)) {
                    return [string]$signature.Name
                }
            }
            $carryLength = [Math]::Min(4096, $combined.Length)
            $carry = New-Object byte[] $carryLength
            [Array]::Copy($combined, $combined.Length - $carryLength, $carry, 0, $carryLength)
        }
    } finally {
        $stream.Dispose()
    }
    return ''
}

function Assert-TaC9CustomerPackageSecretFree {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$PackageRoot,
        [string[]]$AdditionalPaths = @()
    )
    $root = [IO.Path]::GetFullPath($PackageRoot)
    if (-not (Test-Path -LiteralPath $root -PathType Container)) { throw "Secret scan root is missing: $root" }
    $textExtensions = @('.config','.css','.csv','.html','.ini','.js','.json','.log','.ps1','.psm1','.txt','.xml','.yaml','.yml')
    $files = @(Get-ChildItem -LiteralPath $root -Recurse -File | Where-Object {
        $_.Extension -in $textExtensions -or
        ($_.Extension -eq '.exe' -and ($_.Name -like 'TaC9*' -or $_.Name -like 'TaC-_-9s*'))
    })
    foreach ($path in $AdditionalPaths) {
        if (Test-Path -LiteralPath $path -PathType Leaf) { $files += Get-Item -LiteralPath $path }
    }
    $files = @($files | Sort-Object FullName -Unique)
    $signatures = @(
        [pscustomobject]@{ Name='Supabase secret key'; Pattern='sb_secret_'; Regex=$false },
        [pscustomobject]@{ Name='Supabase service-role key'; Pattern='SUPABASE_SERVICE_ROLE_KEY'; Regex=$false },
        [pscustomobject]@{ Name='Supabase access token'; Pattern='SUPABASE_ACCESS_TOKEN'; Regex=$false },
        [pscustomobject]@{ Name='Supabase JWT secret'; Pattern='SUPABASE_JWT_SECRET'; Regex=$false },
        [pscustomobject]@{ Name='Supabase service-role claim'; Pattern='"role":"service_role"'; Regex=$false },
        [pscustomobject]@{ Name='PostgreSQL credential URL'; Pattern='postgresql?://[^\s:@/]+:[^\s@/]+@'; Regex=$true },
        [pscustomobject]@{ Name='Private PEM key'; Pattern='-----BEGIN (?:RSA |EC |OPENSSH )?PRIVATE KEY-----'; Regex=$true },
        [pscustomobject]@{ Name='GitHub personal token'; Pattern='(?:github_pat_|ghp_)[A-Za-z0-9_]+'; Regex=$true },
        [pscustomobject]@{ Name='Stripe live secret'; Pattern='sk_live_[A-Za-z0-9]+'; Regex=$true },
        [pscustomobject]@{ Name='AWS access key'; Pattern='AKIA[0-9A-Z]{16}'; Regex=$true },
        [pscustomobject]@{ Name='Embedded JWT'; Pattern='eyJ[A-Za-z0-9_-]{12,}\.[A-Za-z0-9_-]{12,}\.[A-Za-z0-9_-]{12,}'; Regex=$true }
    )
    $findings = New-Object Collections.Generic.List[object]
    foreach ($file in $files) {
        $match = Find-TaC9SecretSignatureInFile -Path $file.FullName -Signatures $signatures
        if (-not [string]::IsNullOrWhiteSpace($match)) {
            $findings.Add([pscustomobject]@{ Path=$file.FullName; Signature=$match })
        }
    }
    if ($findings.Count -gt 0) {
        $detail = ($findings | ForEach-Object { "$($_.Signature): $($_.Path)" }) -join [Environment]::NewLine
        throw "Customer package secret scan failed.$([Environment]::NewLine)$detail"
    }
    return [pscustomobject]@{
        Passed = $true
        ScannedFiles = $files.Count
        PackageRoot = $root
    }
}
