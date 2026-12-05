Set-StrictMode -Version 2.0

function New-TaC9RandomBytes {
    param([Parameter(Mandatory=$true)][ValidateRange(1,4096)][int]$Length)

    $bytes = New-Object byte[] $Length
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try {
        $rng.GetBytes($bytes)
    } finally {
        $rng.Dispose()
    }
    Write-Output -NoEnumerate $bytes
}

function New-TaC9KeyShares {
    param([Parameter(Mandatory=$true)][byte[]]$Key)

    $first = [byte[]](New-TaC9RandomBytes -Length $Key.Length)
    $second = [byte[]](New-TaC9RandomBytes -Length $Key.Length)
    $third = [byte[]](New-TaC9RandomBytes -Length $Key.Length)
    $fourth = New-Object byte[] $Key.Length
    for ($index = 0; $index -lt $Key.Length; $index++) {
        $fourth[$index] = [byte]($Key[$index] -bxor $first[$index] -bxor $second[$index] -bxor $third[$index])
    }
    return [pscustomobject]@{ First=$first; Second=$second; Third=$third; Fourth=$fourth }
}

function ConvertTo-TaC9CSharpBytes {
    param([Parameter(Mandatory=$true)][byte[]]$Bytes)
    return (($Bytes | ForEach-Object { [string][int]$_ }) -join ',')
}

function New-TaC9GeneratedPayloadSecretSource {
    param([Parameter(Mandatory=$true)][string]$OutputPath)

    [byte[]]$encryptionKey = New-TaC9RandomBytes -Length 32
    [byte[]]$authenticationKey = New-TaC9RandomBytes -Length 32
    $encryptionShares = New-TaC9KeyShares -Key $encryptionKey
    $authenticationShares = New-TaC9KeyShares -Key $authenticationKey
    $className = 'TaC9Material_' + [Guid]::NewGuid().ToString('N')
    $encryptionMethod = 'Acquire_' + [Guid]::NewGuid().ToString('N')
    $authenticationMethod = 'Acquire_' + [Guid]::NewGuid().ToString('N')
    $combineMethod = 'Combine_' + [Guid]::NewGuid().ToString('N')
    $source = @"
using System;
using System.Runtime.CompilerServices;

internal static class $className
{
    [MethodImpl(MethodImplOptions.NoInlining | MethodImplOptions.NoOptimization)]
    internal static byte[] $encryptionMethod()
    {
        byte[] a = new byte[] { $(ConvertTo-TaC9CSharpBytes $encryptionShares.First) };
        byte[] b = new byte[] { $(ConvertTo-TaC9CSharpBytes $encryptionShares.Second) };
        byte[] c = new byte[] { $(ConvertTo-TaC9CSharpBytes $encryptionShares.Third) };
        byte[] d = new byte[] { $(ConvertTo-TaC9CSharpBytes $encryptionShares.Fourth) };
        return $combineMethod(a, b, c, d);
    }

    [MethodImpl(MethodImplOptions.NoInlining | MethodImplOptions.NoOptimization)]
    internal static byte[] $authenticationMethod()
    {
        byte[] a = new byte[] { $(ConvertTo-TaC9CSharpBytes $authenticationShares.First) };
        byte[] b = new byte[] { $(ConvertTo-TaC9CSharpBytes $authenticationShares.Second) };
        byte[] c = new byte[] { $(ConvertTo-TaC9CSharpBytes $authenticationShares.Third) };
        byte[] d = new byte[] { $(ConvertTo-TaC9CSharpBytes $authenticationShares.Fourth) };
        return $combineMethod(a, b, c, d);
    }

    [MethodImpl(MethodImplOptions.NoInlining | MethodImplOptions.NoOptimization)]
    private static byte[] $combineMethod(byte[] a, byte[] b, byte[] c, byte[] d)
    {
        byte[] result = new byte[32];
        for (int index = 0; index < result.Length; index++)
        {
            result[index] = (byte)(a[index] ^ b[index] ^ c[index] ^ d[index]);
        }
        Array.Clear(a, 0, a.Length);
        Array.Clear(b, 0, b.Length);
        Array.Clear(c, 0, c.Length);
        Array.Clear(d, 0, d.Length);
        return result;
    }
}
"@
    $parent = Split-Path -Parent $OutputPath
    if ($parent) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
    [IO.File]::WriteAllText($OutputPath, $source, [Text.UTF8Encoding]::new($false))
    return [pscustomobject]@{
        EncryptionKey = $encryptionKey
        AuthenticationKey = $authenticationKey
        SourcePath = [IO.Path]::GetFullPath($OutputPath)
        EncryptionAccessor = $className + '.' + $encryptionMethod
        AuthenticationAccessor = $className + '.' + $authenticationMethod
    }
}

function New-TaC9ProtectedPackage {
    param(
        [Parameter(Mandatory=$true)][string]$LauncherStub,
        [Parameter(Mandatory=$true)][string]$PayloadArchive,
        [Parameter(Mandatory=$true)][string]$OutputPath,
        [Parameter(Mandatory=$true)][ValidateCount(32,32)][byte[]]$EncryptionKey,
        [Parameter(Mandatory=$true)][ValidateCount(32,32)][byte[]]$AuthenticationKey
    )

    foreach ($required in @($LauncherStub,$PayloadArchive)) {
        if (-not (Test-Path -LiteralPath $required -PathType Leaf)) { throw "Protected package input is missing: $required" }
    }
    $outputFullPath = [IO.Path]::GetFullPath($OutputPath)
    $outputParent = Split-Path -Parent $outputFullPath
    if ($outputParent) { New-Item -ItemType Directory -Path $outputParent -Force | Out-Null }
    $cipherPath = $outputFullPath + '.cipher.' + [Guid]::NewGuid().ToString('N')
    [byte[]]$iv = New-TaC9RandomBytes -Length 16
    [byte[]]$tag = $null

    try {
        $aes = [Security.Cryptography.Aes]::Create()
        try {
            $aes.KeySize = 256
            $aes.BlockSize = 128
            $aes.Mode = [Security.Cryptography.CipherMode]::CBC
            $aes.Padding = [Security.Cryptography.PaddingMode]::PKCS7
            $aes.Key = $EncryptionKey
            $aes.IV = $iv
            $input = [IO.File]::Open($PayloadArchive,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
            try {
                $output = [IO.File]::Open($cipherPath,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
                try {
                    $encryptor = $aes.CreateEncryptor()
                    try {
                        $crypto = New-Object Security.Cryptography.CryptoStream($output,$encryptor,[Security.Cryptography.CryptoStreamMode]::Write)
                        try {
                            $input.CopyTo($crypto,1024*1024)
                            $crypto.FlushFinalBlock()
                        } finally {
                            $crypto.Dispose()
                        }
                    } finally {
                        $encryptor.Dispose()
                    }
                } finally {
                    $output.Dispose()
                }
            } finally {
                $input.Dispose()
            }
        } finally {
            $aes.Dispose()
        }

        $hmac = New-Object Security.Cryptography.HMACSHA256 -ArgumentList @(,$AuthenticationKey)
        try {
            [void]$hmac.TransformBlock($iv,0,$iv.Length,$null,0)
            $cipherInput = [IO.File]::Open($cipherPath,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
            try {
                $buffer = New-Object byte[] (1024*1024)
                while (($read = $cipherInput.Read($buffer,0,$buffer.Length)) -gt 0) {
                    [void]$hmac.TransformBlock($buffer,0,$read,$null,0)
                }
                [void]$hmac.TransformFinalBlock((New-Object byte[] 0),0,0)
                $tag = [byte[]]$hmac.Hash.Clone()
            } finally {
                $cipherInput.Dispose()
            }
        } finally {
            $hmac.Dispose()
        }

        $destination = [IO.File]::Open($outputFullPath,[IO.FileMode]::Create,[IO.FileAccess]::Write,[IO.FileShare]::None)
        try {
            foreach ($sourcePath in @($LauncherStub,$cipherPath)) {
                $source = [IO.File]::Open($sourcePath,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
                try { $source.CopyTo($destination,1024*1024) } finally { $source.Dispose() }
            }
            $writer = New-Object IO.BinaryWriter($destination,[Text.Encoding]::ASCII,$true)
            try {
                $writer.Write([Text.Encoding]::ASCII.GetBytes('TAC9PK2!'))
                $writer.Write([Int64](Get-Item -LiteralPath $cipherPath).Length)
                $writer.Write($iv)
                $writer.Write($tag)
                $writer.Flush()
            } finally {
                $writer.Dispose()
            }
        } finally {
            $destination.Dispose()
        }

        return [pscustomobject]@{
            OutputPath = $outputFullPath
            StubBytes = (Get-Item -LiteralPath $LauncherStub).Length
            PayloadBytes = (Get-Item -LiteralPath $PayloadArchive).Length
            CipherBytes = (Get-Item -LiteralPath $cipherPath).Length
            OutputBytes = (Get-Item -LiteralPath $outputFullPath).Length
        }
    } finally {
        Remove-Item -LiteralPath $cipherPath -Force -ErrorAction SilentlyContinue
        if ($iv) { [Array]::Clear($iv,0,$iv.Length) }
        if ($tag) { [Array]::Clear($tag,0,$tag.Length) }
    }
}
