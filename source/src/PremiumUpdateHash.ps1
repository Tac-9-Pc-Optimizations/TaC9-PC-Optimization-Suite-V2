# These functions are staged independently into the compiled gateway and update
# helper. Do not depend on a PowerShell module being available to either host.
function Get-TaC9FileSha256 {
    param([string]$Path)
    $stream = $null
    $sha = $null
    try {
        $stream = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
        $sha = [Security.Cryptography.SHA256]::Create()
        return [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-', '')
    } finally {
        try { if ($null -ne $sha) { $sha.Dispose() } }
        finally { if ($null -ne $stream) { $stream.Dispose() } }
    }
}

function Get-TaC9ToolFileSha256 {
    param([string]$Path)
    $stream = $null
    $sha = $null
    try {
        $stream = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
        $sha = [Security.Cryptography.SHA256]::Create()
        return [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-', '')
    } finally {
        try { if ($null -ne $sha) { $sha.Dispose() } }
        finally { if ($null -ne $stream) { $stream.Dispose() } }
    }
}

function Get-TaC9Hash {
    param([string]$Path)
    $stream = $null
    $sha = $null
    try {
        $stream = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
        $sha = [Security.Cryptography.SHA256]::Create()
        return [BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-', '')
    } finally {
        try { if ($null -ne $sha) { $sha.Dispose() } }
        finally { if ($null -ne $stream) { $stream.Dispose() } }
    }
}
