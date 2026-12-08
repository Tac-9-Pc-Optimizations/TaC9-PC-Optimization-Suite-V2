function Get-TaC9Mw4HudMetrics {
    param([string[]]$Lines, [switch]$Performance)

    $latencies = [Collections.Generic.HashSet[double]]::new()
    $losses = [Collections.Generic.HashSet[double]]::new()
    $fpsValues = [Collections.Generic.HashSet[double]]::new()
    $inputLatencies = [Collections.Generic.HashSet[double]]::new()
    # Require an explicit HUD label and adjacent units. Generic Latency/Ping
    # must begin a line so render, GPU and input latency cannot be substituted.
    $latencyPattern = '(?i)(?:\b(?:server|network)\s+(?:latency|ping)|(?:^\s*|[|;]\s*|(?<=\d)\s+|(?<=%)\s+)(?:latency|ping))\s*[:=|]?\s*(?<value>\d{1,4}(?:[.,]\d{1,2})?)\s*ms\b'
    $lossPattern = '(?i)\bpacket\s+loss\s*[:=|]?\s*(?<value>\d{1,3}(?:[.,]\d{1,2})?)\s*%'
    foreach ($line in $Lines) {
        if ($Performance) {
            foreach ($item in [regex]::Matches($line, '(?i)(?:^\s*FPS\s*[:=|]?\s*(?<value>\d{1,3})\b(?![.,]\d)|^\s*(?<value>\d{1,3})\s*FPS\b)')) {
                $null = $fpsValues.Add([double]$item.Groups['value'].Value)
            }
            foreach ($item in [regex]::Matches($line, '(?i)\binput\s+latency\s*[:=|]?\s*(?<value>\d{1,4}(?:[.,]\d{1,2})?)\s*ms\b')) {
                $null = $inputLatencies.Add([double]::Parse($item.Groups['value'].Value.Replace(',', '.'), [Globalization.CultureInfo]::InvariantCulture))
            }
        }
        foreach ($item in [regex]::Matches($line, $latencyPattern)) {
            $value = [double]::Parse($item.Groups['value'].Value.Replace(',', '.'), [Globalization.CultureInfo]::InvariantCulture)
            $null = $latencies.Add($value)
        }
        foreach ($item in [regex]::Matches($line, $lossPattern)) {
            $value = [double]::Parse($item.Groups['value'].Value.Replace(',', '.'), [Globalization.CultureInfo]::InvariantCulture)
            if ($value -le 100) { $null = $losses.Add($value) }
        }
    }
    $metrics = [ordered]@{
        latencyMs = if ($latencies.Count -eq 1) { @($latencies)[0] } else { $null }
        lossPct = if ($losses.Count -eq 1) { @($losses)[0] } else { $null }
    }
    if ($Performance) {
        $metrics.fps = if ($fpsValues.Count -eq 1) { @($fpsValues)[0] } else { $null }
        $metrics.inputLatencyMs = if ($inputLatencies.Count -eq 1) { @($inputLatencies)[0] } else { $null }
    }
    [pscustomobject]$metrics
}

function Initialize-TaC9Mw4Ocr {
    Add-Type -AssemblyName System.Runtime.WindowsRuntime
    if (!('TaC9Mw4HudPixels' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
public static class TaC9Mw4HudPixels {
    public static byte[] Enlarge(byte[] bgra, int stride, int leftPx, int topPx, int width, int height, int scale, bool contrast) {
        var gray = new byte[width * height];
        for (int y = 0; y < height; y++) {
            for (int x = 0; x < width; x++) {
                int offset = (y + topPx) * stride + (x + leftPx) * 4;
                int level = (bgra[offset] * 29 + bgra[offset+1] * 150 + bgra[offset+2] * 77) >> 8;
                if (contrast) level = Math.Max(0, Math.Min(255, (level - 95) * 3));
                gray[y * width + x] = (byte)(255 - level);
            }
        }
        int outWidth = width * scale;
        var output = new byte[outWidth * height * scale];
        for (int y = 0; y < height * scale; y++) {
            int top = y / scale * width, bottom = Math.Min(height - 1, y / scale + 1) * width, dy = y % scale;
            for (int x = 0; x < outWidth; x++) {
                int left = x / scale, right = Math.Min(width - 1, left + 1), dx = x % scale;
                int a = gray[top + left] * (scale - dx) + gray[top + right] * dx;
                int b = gray[bottom + left] * (scale - dx) + gray[bottom + right] * dx;
                output[y * outWidth + x] = (byte)((a * (scale - dy) + b * dy) / (scale * scale));
            }
        }
        return output;
    }
}
'@
    }
    $null = [Windows.Graphics.Imaging.BitmapDecoder, Windows.Foundation, ContentType=WindowsRuntime]
    $null = [Windows.Graphics.Imaging.SoftwareBitmap, Windows.Foundation, ContentType=WindowsRuntime]
    $null = [Windows.Media.Ocr.OcrEngine, Windows.Foundation, ContentType=WindowsRuntime]
    $null = [Windows.Media.Ocr.OcrResult, Windows.Foundation, ContentType=WindowsRuntime]
    $null = [Windows.Globalization.Language, Windows.Globalization, ContentType=WindowsRuntime]
    $script:mw4AwaitOperation = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
        $_.Name -eq 'AsTask' -and $_.IsGenericMethod -and $_.GetParameters().Count -eq 1 -and
        $_.GetParameters()[0].ParameterType.Name -ceq ('IAsyncOperation' + [char]96 + '1')
    } | Select-Object -First 1
    $engine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromLanguage([Windows.Globalization.Language]::new('en-US'))
    if (!$engine) { $engine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromUserProfileLanguages() }
    if (!$engine) { throw 'Windows OCR language unavailable.' }
    $engine
}

function Receive-TaC9Mw4WinRtResult($Operation, [type]$ResultType) {
    $task = $script:mw4AwaitOperation.MakeGenericMethod($ResultType).Invoke($null, @($Operation))
    $task.GetAwaiter().GetResult()
}

function Read-TaC9Mw4Bitmap($Engine, $Bitmap, [switch]$Performance) {
    $result = Receive-TaC9Mw4WinRtResult ($Engine.RecognizeAsync($Bitmap)) ([Windows.Media.Ocr.OcrResult])
    Get-TaC9Mw4HudMetrics -Lines @($result.Lines | ForEach-Object { $_.Text }) -Performance:$Performance
}

function Get-TaC9Mw4VisualLines($OcrResult) {
    # Windows can place an adjacent HUD label, number and unit on different OCR lines.
    $words = @(foreach ($line in $OcrResult.Lines) {
        foreach ($word in $line.Words) {
            $rect = $word.BoundingRect
            [pscustomobject]@{ text=$word.Text; x=$rect.X; right=$rect.X+$rect.Width; center=$rect.Y+$rect.Height/2; height=$rect.Height }
        }
    })
    $rows = [Collections.Generic.List[object]]::new()
    foreach ($word in @($words | Sort-Object center,x)) {
        $row = $null
        foreach ($possible in $rows) {
            if ([math]::Abs($possible.center-$word.center) -le 0.52*[math]::Max($possible.height,$word.height)) { $row=$possible; break }
        }
        if (!$row) {
            $row = [pscustomobject]@{ center=$word.center; height=$word.height; words=[Collections.Generic.List[object]]::new() }
            $rows.Add($row)
        }
        $row.words.Add($word)
    }
    foreach ($row in $rows) {
        $segment = [Collections.Generic.List[string]]::new()
        $previous = $null
        foreach ($word in @($row.words | Sort-Object x)) {
            if ($previous -and $word.x-$previous.right -gt 3*[math]::Max($word.height,$previous.height)) {
                if ($segment.Count) { $segment -join ' '; $segment.Clear() }
            }
            $segment.Add($word.text)
            $previous = $word
        }
        if ($segment.Count) { $segment -join ' ' }
    }
}

function Read-TaC9Mw4HudCrop($Engine, $Bitmap, [switch]$WholeImage) {
    $width = $Bitmap.PixelWidth
    $height = $Bitmap.PixelHeight
    $bytes = [byte[]]::new($width * $height * 4)
    $buffer = [System.Runtime.InteropServices.WindowsRuntime.WindowsRuntimeBufferExtensions]::AsBuffer($bytes)
    $Bitmap.CopyToBuffer($buffer)
    $cropWidth = [int][math]::Ceiling($width * 0.73)
    $cropHeight = [int][math]::Ceiling($height * 0.14)
    if ($WholeImage) { $cropWidth = $width; $cropHeight = $height }
    $dimensionScale = [math]::Floor([Windows.Media.Ocr.OcrEngine]::MaxImageDimension / [math]::Max($cropWidth,$cropHeight))
    $areaScale = [math]::Floor([math]::Sqrt(12000000 / ([long]$cropWidth*$cropHeight)))
    $scale = [math]::Max(1, [math]::Min(3,[math]::Min($dimensionScale,$areaScale)))
    $readings = [Collections.Generic.List[object]]::new()
    $roundZeroPasses = 0
    $lossRegion = $null
    foreach ($pass in 0,1,2) {
        $left = 0
        $top = 0
        $regionWidth = $cropWidth
        $regionHeight = $cropHeight
        $zoom = $scale
        if ($pass -eq 2) {
            if (!$lossRegion) { break }
            $left = $lossRegion.left
            $top = $lossRegion.top
            $regionWidth = $lossRegion.width
            $regionHeight = $lossRegion.height
            $zoom = [math]::Min(6,[math]::Floor([Windows.Media.Ocr.OcrEngine]::MaxImageDimension / $regionWidth))
        }
        $pixels = [TaC9Mw4HudPixels]::Enlarge($bytes, $width * 4, $left, $top, $regionWidth, $regionHeight, $zoom, ($pass -eq 1))
        $pixelBuffer = [System.Runtime.InteropServices.WindowsRuntime.WindowsRuntimeBufferExtensions]::AsBuffer($pixels)
        $crop = [Windows.Graphics.Imaging.SoftwareBitmap]::CreateCopyFromBuffer($pixelBuffer, [Windows.Graphics.Imaging.BitmapPixelFormat]::Gray8, [int]($regionWidth*$zoom), [int]($regionHeight*$zoom))
        try {
            $recognized = Receive-TaC9Mw4WinRtResult ($Engine.RecognizeAsync($crop)) ([Windows.Media.Ocr.OcrResult])
            if (!$lossRegion -and $pass -lt 2) {
                foreach ($line in $recognized.Lines) {
                    foreach ($word in $line.Words) {
                        if ($word.Text -notmatch '^(?i)packet\b') { continue }
                        $bounds = $word.BoundingRect
                        $margin = [math]::Max(5,[math]::Ceiling($bounds.Height / $zoom))
                        $x = [math]::Max(0,[math]::Floor($bounds.X / $zoom)-$margin)
                        $y = [math]::Max(0,[math]::Floor($bounds.Y / $zoom)-$margin)
                        $lossRegion = @{left=$x; top=$y; width=[math]::Min($cropWidth-$x,16*$margin); height=[math]::Min($cropHeight-$y,3*$margin)}
                        break
                    }
                    if ($lossRegion) { break }
                }
            }
            $lines = @(Get-TaC9Mw4VisualLines $recognized)
            $reading = Get-TaC9Mw4HudMetrics -Lines $lines -Performance
            # MW4's zero and capital O share a shape. Require an isolated glyph in
            # the numeric percentage slot in both independent image renderings.
            if ($null -eq $reading.lossPct -and ($lines -match '(?i)\bpacket\s+loss\s*[:=|]?\s*O\s*%') -and
                !($lines -match '(?i)\bpacket\s+loss\s*[:=|]?\s*\d')) { $roundZeroPasses++ }
            $readings.Add($reading)
            if (($null -ne $reading.latencyMs -and $null -ne $reading.lossPct) -or $roundZeroPasses -ge 2) { break }
        } finally { $crop.Dispose() }
    }
    $combined=[ordered]@{}
    foreach ($metric in 'latencyMs','lossPct','fps','inputLatencyMs') {
        $values=@($readings | ForEach-Object { if ($null -ne $_.$metric) { $_.$metric } } | Select-Object -Unique)
        $combined[$metric]=if($values.Count -eq 1){$values[0]}else{$null}
    }
    if ($roundZeroPasses -ge 2) {
        $exactLoss = @($readings | Where-Object { $null -ne $_.lossPct -and 0 -ne $_.lossPct })
        $combined.lossPct = if (!$exactLoss.Count) { 0 } else { $null }
    }
    [pscustomobject]$combined
}

function Read-TaC9Mw4Screenshot {
    param([Parameter(Mandatory)][string]$Path)

    $ErrorActionPreference = 'Stop'
    $extension = [IO.Path]::GetExtension($Path).ToLowerInvariant()
    if ($extension -notin '.png', '.jpg', '.jpeg', '.bmp') { throw 'Unsupported image format.' }
    $engine = Initialize-TaC9Mw4Ocr

    $stream = $null
    $randomStream = $null
    $bitmap = $null
    try {
        # Keep one shared-read handle from validation through decoding.
        $stream = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
        if ($stream.Length -lt 1 -or $stream.Length -gt 32MB) { throw 'Unsupported image size.' }
        $randomStream = [System.IO.WindowsRuntimeStreamExtensions]::AsRandomAccessStream($stream)
        $decoder = Receive-TaC9Mw4WinRtResult ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($randomStream)) ([Windows.Graphics.Imaging.BitmapDecoder])
        $codecs = @{
            '.png' = [Windows.Graphics.Imaging.BitmapDecoder]::PngDecoderId
            '.bmp' = [Windows.Graphics.Imaging.BitmapDecoder]::BmpDecoderId
            '.jpg' = [Windows.Graphics.Imaging.BitmapDecoder]::JpegDecoderId
            '.jpeg' = [Windows.Graphics.Imaging.BitmapDecoder]::JpegDecoderId
        }
        if ($decoder.DecoderInformation.CodecId -ne $codecs[$extension] -or $decoder.FrameCount -ne 1) { throw 'Unsupported image format.' }
        $maximum = [Math]::Min(8192, [int][Windows.Media.Ocr.OcrEngine]::MaxImageDimension)
        if (!$decoder.PixelWidth -or !$decoder.PixelHeight -or $decoder.PixelWidth -gt $maximum -or $decoder.PixelHeight -gt $maximum -or
            ([long]$decoder.PixelWidth * $decoder.PixelHeight) -gt 16777216) { throw 'Unsupported image dimensions.' }

        $bitmap = Receive-TaC9Mw4WinRtResult ($decoder.GetSoftwareBitmapAsync([Windows.Graphics.Imaging.BitmapPixelFormat]::Bgra8, [Windows.Graphics.Imaging.BitmapAlphaMode]::Ignore)) ([Windows.Graphics.Imaging.SoftwareBitmap])
        $tight = $bitmap.PixelHeight -le 400 -or $bitmap.PixelWidth -gt 4.5 * $bitmap.PixelHeight
        $metrics = Read-TaC9Mw4HudCrop $engine $bitmap -WholeImage:$tight
        if ($null -ne $metrics.latencyMs -or $null -ne $metrics.lossPct -or $null -ne $metrics.fps -or $null -ne $metrics.inputLatencyMs) {
            [pscustomobject]@{ latencyMs=$metrics.latencyMs; lossPct=$metrics.lossPct }
        } else { Read-TaC9Mw4Bitmap $engine $bitmap }
    } finally {
        if ($bitmap -is [IDisposable]) { $bitmap.Dispose() }
        if ($randomStream -is [IDisposable]) { $randomStream.Dispose() }
        if ($stream) { $stream.Dispose() }
    }
}

function Initialize-TaC9Mw4WindowCapture {
    $null = [Windows.Graphics.Capture.GraphicsCaptureItem, Windows.Graphics.Capture, ContentType=WindowsRuntime]
    $null = [Windows.Graphics.Capture.GraphicsCaptureSession, Windows.Graphics.Capture, ContentType=WindowsRuntime]
    $null = [Windows.Graphics.Capture.Direct3D11CaptureFramePool, Windows.Graphics.Capture, ContentType=WindowsRuntime]
    if (-not [Windows.Graphics.Capture.GraphicsCaptureSession]::IsSupported()) { throw 'Window capture unavailable.' }
    if ('TaC9Mw4Capture' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class TaC9Mw4Capture
{
    [ComImport, Guid("3628E81B-3CAC-4C60-B7F4-23CE0E0C3356"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface ICaptureItemInterop {
        [PreserveSig] int CreateForWindow(IntPtr window, ref Guid iid, out IntPtr item);
    }
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr window, out int processId);
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr window);
    [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)] private struct TrustFile {
        public uint Size;
        [MarshalAs(UnmanagedType.LPWStr)] public string FileName;
        public IntPtr Handle, KnownSubject;
    }
    [StructLayout(LayoutKind.Sequential)] private struct TrustData {
        public uint Size;
        public IntPtr Policy, Client;
        public uint UiChoice, Revocation, UnionChoice;
        public IntPtr File;
        public uint StateAction;
        public IntPtr StateData, Url;
        public uint Flags, Context;
        public IntPtr SignatureSettings;
    }
    [DllImport("wintrust.dll", ExactSpelling=true)] private static extern int WinVerifyTrust(IntPtr owner, ref Guid action, ref TrustData data);
    public static bool TrustedGamePublisher(string path) {
        var file = new TrustFile { Size = (uint)Marshal.SizeOf(typeof(TrustFile)), FileName = path };
        var ptr = Marshal.AllocHGlobal((int)file.Size);
        Marshal.StructureToPtr(file, ptr, false);
        try {
            var action = new Guid("00AAC56B-CD44-11D0-8CC2-00C04FC295EE");
            // No UI and cache-only certificate retrieval; no network requests.
            var data = new TrustData { Size = (uint)Marshal.SizeOf(typeof(TrustData)), UiChoice = 2, UnionChoice = 1, File = ptr, Flags = 0x1000 };
            if (WinVerifyTrust(new IntPtr(-1), ref action, ref data) != 0) return false;
            using (var certificate = System.Security.Cryptography.X509Certificates.X509Certificate.CreateFromSignedFile(path))
            using (var signer = new System.Security.Cryptography.X509Certificates.X509Certificate2(certificate)) {
                string name = signer.GetNameInfo(System.Security.Cryptography.X509Certificates.X509NameType.SimpleName, false).TrimEnd('.');
                return String.Equals(name, "Activision Publishing Inc", StringComparison.OrdinalIgnoreCase) ||
                    String.Equals(name, "Activision Publishing, Inc", StringComparison.OrdinalIgnoreCase);
            }
        } catch { return false; } finally {
            Marshal.DestroyStructure(ptr, typeof(TrustFile)); Marshal.FreeHGlobal(ptr);
        }
    }
    public static void Close(object value) { var disposable = value as IDisposable; if (disposable != null) disposable.Dispose(); }
    public static object CreatePool(Type poolType, object device, object format, object size) {
        return poolType.GetMethod("CreateFreeThreaded").Invoke(null, new object[] { device, format, 1, size });
    }
    public static object CopySurface(Type bitmapType, object surface) {
        foreach (var method in bitmapType.GetMethods())
            if (method.Name == "CreateCopyFromSurfaceAsync" && method.GetParameters().Length == 1)
                return method.Invoke(null, new object[] { surface });
        throw new NotSupportedException();
    }
    [DllImport("d3d11.dll")] private static extern int D3D11CreateDevice(IntPtr adapter, uint driverType, IntPtr software, uint flags,
        IntPtr levels, uint levelCount, uint version, out IntPtr device, out uint selectedLevel, out IntPtr context);
    [DllImport("d3d11.dll")] private static extern int CreateDirect3D11DeviceFromDXGIDevice(IntPtr dxgiDevice, out IntPtr result);

    public static object WindowItem(object factory, IntPtr window) {
        var iid = new Guid("79C3F95B-31F7-4EC2-A464-632EF5D30760");
        IntPtr item;
        Marshal.ThrowExceptionForHR(((ICaptureItemInterop)factory).CreateForWindow(window, ref iid, out item));
        try { return Marshal.GetObjectForIUnknown(item); } finally { Marshal.Release(item); }
    }
    public static object Device() {
        IntPtr device = IntPtr.Zero, context = IntPtr.Zero, dxgi = IntPtr.Zero, result = IntPtr.Zero;
        uint selected;
        try {
            Marshal.ThrowExceptionForHR(D3D11CreateDevice(IntPtr.Zero, 1, IntPtr.Zero, 0x20, IntPtr.Zero, 0, 7, out device, out selected, out context));
            var iid = new Guid("54EC77FA-1377-44E6-8C32-88FD5F44C84C");
            Marshal.ThrowExceptionForHR(Marshal.QueryInterface(device, ref iid, out dxgi));
            Marshal.ThrowExceptionForHR(CreateDirect3D11DeviceFromDXGIDevice(dxgi, out result));
            return Marshal.GetObjectForIUnknown(result);
        } finally {
            if (result != IntPtr.Zero) Marshal.Release(result);
            if (dxgi != IntPtr.Zero) Marshal.Release(dxgi);
            if (context != IntPtr.Zero) Marshal.Release(context);
            if (device != IntPtr.Zero) Marshal.Release(device);
        }
    }
}
'@
}

function Test-TaC9Mw4Identity([string]$Name, [string]$ImagePath, [string]$Original, [string]$Product, [string]$Company, [string]$Title) {
    if ($Name -notin 'cod', 'cod26-cod') { return $false }
    if ($Company -notmatch '(?i)Activision|Infinity Ward' -and $Product -notmatch '(?i)Call of Duty') { return $false }
    $edition = '(?i)\bModern Warfare\s*(?:IV|4)\b|\bMW4\b'
    $knownEdition = ($Name -ne 'cod' -or $ImagePath -match '(?i)\\(?:cod26|mp26)\\' -or $Original -match '^(?:cod26(?:-cod)?|mp26-cod)\.exe$' -or $Title -match $edition -or $Product -match $edition)
    if ($knownEdition) { return 'MW4' }
    if (($Title + ' ' + $Product) -match '(?i)\b(?:Black Ops|Warzone|Vanguard|Modern Warfare|MW[123])\b' -or
        $ImagePath -match '(?i)\\(?:cod|mp)(?:2[0-5])\\' -or $Original -match '^(?:cod|mp)2[0-5](?:-cod)?\.exe$') { return }
    if ($Name -eq 'cod' -and $Product -match '(?i)\bCall of Duty\b') { return 'HQ' }
}

function Get-TaC9Mw4Foreground {
    $handle = [TaC9Mw4Capture]::GetForegroundWindow()
    if ($handle -eq [IntPtr]::Zero -or [TaC9Mw4Capture]::IsIconic($handle)) { return }
    $processId = 0
    $null = [TaC9Mw4Capture]::GetWindowThreadProcessId($handle, [ref]$processId)
    $game = $null
    try {
        $game = [Diagnostics.Process]::GetProcessById($processId)
        if ($game.ProcessName -notin 'cod', 'cod26-cod' -or $game.MainWindowHandle -ne $handle) { return }
        $executable = $game.MainModule
        $info = $executable.FileVersionInfo
        $identity = Test-TaC9Mw4Identity $game.ProcessName $executable.FileName $info.OriginalFilename $info.ProductName $info.CompanyName $game.MainWindowTitle
        if (!$identity) { return }
        $stamp = [string]$processId + '/' + $game.StartTime.ToUniversalTime().Ticks
        if ($script:mw4TrustedGame -ne $stamp) {
            if (![TaC9Mw4Capture]::TrustedGamePublisher($executable.FileName)) { return }
            $script:mw4TrustedGame = $stamp
        }
        [pscustomobject]@{ handle = $handle; processId = $processId; sharedHost = ($identity -eq 'HQ') }
    } catch { return } finally { if ($game) { $game.Dispose() } }
}

function Test-TaC9Mw4Foreground($Target) {
    if ([TaC9Mw4Capture]::GetForegroundWindow() -ne $Target.handle) { return $false }
    $processId = 0
    $null = [TaC9Mw4Capture]::GetWindowThreadProcessId($Target.handle, [ref]$processId)
    return $processId -eq $Target.processId
}

function Read-TaC9Mw4Window($Target, $Device, $Engine, [Diagnostics.Stopwatch]$Clock) {
    if (!(Test-TaC9Mw4Foreground $Target)) { return }
    $factory = [System.Runtime.InteropServices.WindowsRuntime.WindowsRuntimeMarshal]::GetActivationFactory([Windows.Graphics.Capture.GraphicsCaptureItem])
    $item = [TaC9Mw4Capture]::WindowItem($factory, $Target.handle)
    $size = $item.Size
    $maximum = [Math]::Min(8192, [int][Windows.Media.Ocr.OcrEngine]::MaxImageDimension)
    if ($size.Width -le 0 -or $size.Height -le 0 -or $size.Width -gt $maximum -or $size.Height -gt $maximum -or
        ([long]$size.Width * $size.Height) -gt 16777216) { throw 'Window dimensions unsupported.' }
    $pool = $null
    $session = $null
    $frame = $null
    $bitmap = $null
    try {
        $format = [Windows.Graphics.DirectX.DirectXPixelFormat, Windows.Graphics.DirectX, ContentType=WindowsRuntime]::B8G8R8A8UIntNormalized
        $pool = [TaC9Mw4Capture]::CreatePool([Windows.Graphics.Capture.Direct3D11CaptureFramePool], $Device, $format, $size)
        $session = $pool.CreateCaptureSession($item)
        if ($session.PSObject.Properties['IsCursorCaptureEnabled']) { $session.IsCursorCaptureEnabled = $false }
        if (!(Test-TaC9Mw4Foreground $Target)) { return }
        $session.StartCapture()
        for ($attempt = 0; $attempt -lt 16; $attempt++) {
            if (!(Test-TaC9Mw4Foreground $Target)) { return }
            $frame = $pool.TryGetNextFrame()
            if ($frame) {
                if ($Clock) { $frameSeconds = $Clock.ElapsedMilliseconds / 1000.0 }
                break
            }
            Start-Sleep -Milliseconds 50
        }
        if (!$frame -or $frame.ContentSize.Width -ne $size.Width -or $frame.ContentSize.Height -ne $size.Height) { return }
        $operation = [TaC9Mw4Capture]::CopySurface([Windows.Graphics.Imaging.SoftwareBitmap], $frame.Surface)
        $bitmap = Receive-TaC9Mw4WinRtResult $operation ([Windows.Graphics.Imaging.SoftwareBitmap])
    } finally {
        [TaC9Mw4Capture]::Close($frame)
        [TaC9Mw4Capture]::Close($session)
        [TaC9Mw4Capture]::Close($pool)
    }
    try {
        if ($bitmap -and (Test-TaC9Mw4Foreground $Target)) {
            $metrics = Read-TaC9Mw4HudCrop $Engine $bitmap
            if ($metrics -and $Clock) { $metrics | Add-Member -NotePropertyName seconds -NotePropertyValue $frameSeconds }
            return $metrics
        }
    } finally {
        if ($bitmap -is [IDisposable]) { $bitmap.Dispose() }
    }
}

function Watch-TaC9Mw4Hud {
    param([ValidateSet(40,60,300)][int]$DurationSeconds=40)
    $ErrorActionPreference = 'Stop'
    $started = [DateTimeOffset]::Now
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $samples = [Collections.Generic.List[object]]::new()
    $result = [ordered]@{ startedAt = $started.ToString('o'); requestedSeconds = $DurationSeconds
        latencyMs = $null; lossPct = $null; samples = @(); sharedHost = $false; reason = '' }
    $observedWindow = $false
    $device = $null
    $suite = $null
    try {
        if ($env:TAC9_MW4_SUITE_PID) {
            $suite = [Diagnostics.Process]::GetProcessById([int]$env:TAC9_MW4_SUITE_PID)
            $null = $suite.Handle
        }
        $engine = Initialize-TaC9Mw4Ocr
        Initialize-TaC9Mw4WindowCapture
        $lastSlot = $DurationSeconds / 4
        for ($index = 1; $index -le $lastSlot; $index++) {
            $wait = $index * 4000 - $watch.ElapsedMilliseconds
            if ($wait -gt 0) { Start-Sleep -Milliseconds $wait }
            if ($suite -and $suite.HasExited) { break }
            # Keep missed slots visible when OCR or Windows scheduling overruns a sampling interval.
            $index = [Math]::Max($index, [int][Math]::Floor($watch.ElapsedMilliseconds / 4000.0))
            if ($index -gt $lastSlot) { break }
            $target = Get-TaC9Mw4Foreground
            if (!$target) { continue }
            $observedWindow = $true
            if ($target.sharedHost) { $result.sharedHost = $true }
            if (!$device) { $device = [TaC9Mw4Capture]::Device() }
            $metrics = Read-TaC9Mw4Window $target $device $engine $watch
            if ($metrics -and ($null -ne $metrics.latencyMs -or $null -ne $metrics.lossPct -or $null -ne $metrics.fps -or $null -ne $metrics.inputLatencyMs)) {
                $samples.Add([pscustomobject]@{ slot = $index; seconds = $metrics.seconds; latencyMs = $metrics.latencyMs; lossPct = $metrics.lossPct; fps = $metrics.fps; inputLatencyMs = $metrics.inputLatencyMs })
            }
        }
    } catch { $result.reason = 'Windows could not read the MW4 window. Import a screenshot or enter the telemetry values.' }
    finally {
        $watch.Stop()
        if ($device) { [TaC9Mw4Capture]::Close($device) }
        if ($suite) { $suite.Dispose() }
    }
    $result.finishedAt = $started.Add($watch.Elapsed).ToString('o')
    $result.samples = $samples.ToArray()
    $latencies = @($samples | Where-Object { $null -ne $_.latencyMs } | ForEach-Object { $_.latencyMs } | Sort-Object)
    if ($latencies.Count) {
        $last = $latencies.Count - 1
        $result.latencyMs = ($latencies[[int][math]::Floor($last / 2)] + $latencies[[int][math]::Ceiling($last / 2)]) / 2
    }
    $losses = @($samples | Where-Object { $null -ne $_.lossPct } | ForEach-Object { $_.lossPct } | Sort-Object -Descending)
    if ($losses.Count) { $result.lossPct = $losses[0] }
    if (!$samples.Count -and !$result.reason) {
        $result.reason = if ($observedWindow) { 'No labelled telemetry was readable. Enable the MW4 telemetry HUD or import a screenshot.' }
            else { 'MW4 was not identified in the foreground. Open the game, enter a match and run the test again.' }
    }
    if ($result.sharedHost -and !$result.reason) { $result.reason = 'Call of Duty HQ telemetry was observed. The game window did not identify the active title.' }
    [pscustomobject]$result
}
