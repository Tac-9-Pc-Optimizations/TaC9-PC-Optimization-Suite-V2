# TaC-_-9+FPS Socials
# Opens official TaC-_-9 social links.

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[void][System.Windows.Forms.Application]::EnableVisualStyles()

$script:SocialsDirectory = if (-not [string]::IsNullOrWhiteSpace([string]$PSScriptRoot)) {
    [IO.Path]::GetFullPath($PSScriptRoot)
} else {
    [IO.Path]::GetFullPath([AppDomain]::CurrentDomain.BaseDirectory)
}
$script:Root = [IO.Path]::GetFullPath([IO.Path]::Combine($script:SocialsDirectory, '..\..'))
$script:BgPath = $null
$backgroundCandidates = @(
    [IO.Path]::Combine($script:Root, 'Assets\Correct_TaC9_Background.png'),
    [IO.Path]::Combine($script:Root, 'Assets\TaC9_Background.png'),
    [IO.Path]::GetFullPath([IO.Path]::Combine($script:SocialsDirectory, '..\Windows\Assets\Correct_TaC9_Background.png'))
)
foreach ($candidate in $backgroundCandidates) {
    if (-not [string]::IsNullOrWhiteSpace([string]$candidate) -and (Test-Path -LiteralPath $candidate -PathType Leaf)) {
        $script:BgPath = $candidate
        break
    }
}
$script:TaC9Yellow = [System.Drawing.Color]::FromArgb(255, 202, 28)
$script:TaC9Blue = [System.Drawing.Color]::FromArgb(26, 112, 255)
$script:TaC9Dark = [System.Drawing.Color]::FromArgb(6, 7, 10)

function Pt([int]$x,[int]$y){ New-Object System.Drawing.Point($x,$y) }
function Sz([int]$w,[int]$h){ New-Object System.Drawing.Size($w,$h) }
function FontT([float]$s,[System.Drawing.FontStyle]$style=[System.Drawing.FontStyle]::Regular){ New-Object System.Drawing.Font("Segoe UI", $s, $style) }

function Open-TaC9Link([string]$Url) {
    try {
        if ($Url -eq "discord-invite") {
            $inviteCode = "w7NcJNH8mT"
            $webInvite = "https://discord.gg/$inviteCode"
            $discordProtocol = "discord://-/invite/$inviteCode"
            $hasDiscordProtocol = Test-Path "HKCU:\Software\Classes\discord\shell\open\command"
            if (-not $hasDiscordProtocol) { $hasDiscordProtocol = Test-Path "HKCR:\discord\shell\open\command" }
            if ($hasDiscordProtocol) {
                Start-Process $discordProtocol
            } else {
                Start-Process $webInvite
            }
            return
        }
        Start-Process $Url
    } catch {
        try { Start-Process "https://discord.gg/w7NcJNH8mT" } catch {
            [System.Windows.Forms.MessageBox]::Show("Could not open link.","TaC-_-9 Socials","OK","Error") | Out-Null
        }
    }
}

function Style-TaC9Button($b) {
    $b.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
    $b.FlatAppearance.BorderSize = 2
    $b.FlatAppearance.BorderColor = $script:TaC9Yellow
    $b.BackColor = [System.Drawing.Color]::FromArgb(3,5,9)
    $b.ForeColor = $script:TaC9Yellow
    $b.Font = FontT 13 ([System.Drawing.FontStyle]::Bold)
    $b.Cursor = [System.Windows.Forms.Cursors]::Hand
}

$form = New-Object System.Windows.Forms.Form
$form.Text = "TaC-_-9+FPS Socials"
$form.Size = Sz 1200 780
$form.MinimumSize = Sz 900 650
$form.StartPosition = "CenterScreen"
$form.WindowState = "Maximized"
$form.BackColor = $script:TaC9Dark

if (-not [string]::IsNullOrWhiteSpace([string]$script:BgPath) -and (Test-Path -LiteralPath $script:BgPath -PathType Leaf)) {
    $loadedBackground = $null
    try {
        $loadedBackground = [System.Drawing.Image]::FromFile($script:BgPath)
        $form.BackgroundImage = $loadedBackground.Clone()
        $form.BackgroundImageLayout = [System.Windows.Forms.ImageLayout]::Zoom
    } catch {
        $form.BackgroundImage = $null
    } finally {
        if ($null -ne $loadedBackground) { $loadedBackground.Dispose() }
    }
}

$panel = New-Object System.Windows.Forms.Panel
$panel.BackColor = [System.Drawing.Color]::FromArgb(210, 8, 10, 15)
$panel.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
$form.Controls.Add($panel)

$title = New-Object System.Windows.Forms.Label
$title.Text = "TaC-_-9+FPS Socials"
$title.Font = FontT 24 ([System.Drawing.FontStyle]::Bold)
$title.ForeColor = $script:TaC9Yellow
$title.BackColor = [System.Drawing.Color]::Transparent
$title.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
$panel.Controls.Add($title)

$sub = New-Object System.Windows.Forms.Label
$sub.Text = "Official links for TaC-_-9 PC Optimizations. Click a button below to open the link."
$sub.Font = FontT 11 ([System.Drawing.FontStyle]::Bold)
$sub.ForeColor = [System.Drawing.Color]::FromArgb(214,222,236)
$sub.BackColor = [System.Drawing.Color]::Transparent
$sub.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
$panel.Controls.Add($sub)

$links = @(
    @{ Text = "Join Discord Server"; Url = "discord-invite" },
    @{ Text = "TikTok - @tac._.9"; Url = "https://www.tiktok.com/@tac._.9?is_from_webapp=1&sender_device=pc" },
    @{ Text = "YouTube - @tac9-fps"; Url = "https://youtube.com/@tac9-fps?si=Eocp_l7crr12Suwj" },
    @{ Text = "X / Twitter - @TaC__9"; Url = "https://x.com/TaC__9" },
    @{ Text = "Facebook"; Url = "https://www.facebook.com/share/1GVHeETcHX/" },
    @{ Text = "GitHub - Tac-9-Pc-Optimizations"; Url = "https://github.com/Tac-9-Pc-Optimizations" }
)

$buttons = New-Object System.Collections.Generic.List[System.Windows.Forms.Button]
foreach ($item in $links) {
    $btn = New-Object System.Windows.Forms.Button
    $btn.Text = $item.Text
    $btn.Tag = $item.Url
    Style-TaC9Button $btn
    $btn.Add_Click({ Open-TaC9Link ([string]$this.Tag) })
    $panel.Controls.Add($btn)
    $buttons.Add($btn)
}

$close = New-Object System.Windows.Forms.Button
$close.Text = "Close"
Style-TaC9Button $close
$close.BackColor = [System.Drawing.Color]::FromArgb(60, 12, 12)
$close.Add_Click({ $form.Close() })
$panel.Controls.Add($close)

function Update-TaC9Layout {
    try {
        $cw = [Math]::Max(900, [int]$form.ClientSize.Width)
        $ch = [Math]::Max(650, [int]$form.ClientSize.Height)
        $pw = [Math]::Min(820, $cw - 80)
        $ph = 600
        $px = [int](($cw - $pw) / 2)
        $py = [Math]::Max(170, [int]($ch * 0.24))
        if (($py + $ph) -gt ($ch - 40)) { $py = [Math]::Max(90, $ch - $ph - 40) }
        $panel.Location = Pt $px $py
        $panel.Size = Sz $pw $ph
        $title.Location = Pt 20 24
        $title.Size = Sz ($pw - 40) 46
        $sub.Location = Pt 30 78
        $sub.Size = Sz ($pw - 60) 44
        $bw = $pw - 120
        $x = 60
        $y = 145
        foreach ($b in $buttons) {
            $b.Location = Pt $x $y
            $b.Size = Sz $bw 48
            $y += 56
        }
        $close.Location = Pt $x ($ph - 68)
        $close.Size = Sz $bw 44
    } catch {}
}
$form.Add_Resize({ Update-TaC9Layout })
$form.Add_Shown({ Update-TaC9Layout })
Update-TaC9Layout
[void]$form.ShowDialog()

