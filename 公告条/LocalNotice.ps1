<#
    本地公告条（只在本机屏幕显示，不走学校公告通道）
    - 背景：半透明；文字：100% 不透明（两层窗口实现）
    - 文字：纯白、微软雅黑加粗、从右往左滚动
    - 停留时间：-Auto 按文字长度自动计算，保证滚完整一遍
    用法：
      powershell -NoProfile -ExecutionPolicy Bypass -File LocalNotice.ps1
      powershell ... -File LocalNotice.ps1 -Preset school -Auto
      powershell ... -File LocalNotice.ps1 -TextFile "公告文字.txt" -Auto -Position bottom
      powershell ... -File LocalNotice.ps1 -BgAlpha 0.4 -Seconds 30
    按 Esc 提前关闭。
#>
param(
    [string]$Text = '【本机测试】这是一条本地公告',
    [string]$TextFile = '',
    [int]$Seconds = 8,
    [switch]$Auto,
    [ValidateSet('center','bottom','top')][string]$Position = 'center',
    [switch]$NoScroll,
    [string]$Color = '#FFFFFF',
    [int]$Size = 34,
    [string]$BgColor = '#203040',
    [double]$BgAlpha = 0.7,
    [ValidateSet('none','school')][string]$Preset = 'none',
    [switch]$DryRun
)

if ($Preset -eq 'school') {
    if (-not $PSBoundParameters.ContainsKey('Seconds'))  { $Seconds  = 20 }
    if (-not $PSBoundParameters.ContainsKey('Position')) { $Position = 'top' }
    if (-not $PSBoundParameters.ContainsKey('Color'))    { $Color    = '#FFFFFF' }
    if (-not $PSBoundParameters.ContainsKey('Size'))     { $Size     = 32 }
    if (-not $PSBoundParameters.ContainsKey('BgColor'))  { $BgColor  = '#203040' }
    if (-not $PSBoundParameters.ContainsKey('BgAlpha'))  { $BgAlpha  = 0.7 }
    if (-not $PSBoundParameters.ContainsKey('Text'))     { $Text     = '德育处巡查：未经老师允许情况下，学生禁止使用教学平台进行娱乐（学习用途除外）' }
    $NoScroll = $false
}

# 从文本文件读取自定义文字（支持 UTF-8 / UTF-8 BOM / GBK，多行合并为一行）
if ($TextFile -ne '') {
    $full = $TextFile
    if (-not [IO.Path]::IsPathRooted($full)) { $full = Join-Path (Split-Path -Parent $PSCommandPath) $full }
    if (Test-Path -LiteralPath $full) {
        $bytes = [IO.File]::ReadAllBytes($full)
        $hasBom = ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
        if ($hasBom) {
            $raw = [Text.Encoding]::UTF8.GetString($bytes, 3, $bytes.Length - 3)
        } else {
            try { $raw = (New-Object Text.UTF8Encoding($false, $true)).GetString($bytes) }
            catch { $raw = [Text.Encoding]::GetEncoding(936).GetString($bytes) }
        }
        $lines = @($raw -split '\r?\n' | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })
        if ($lines.Count -gt 0) { $Text = ($lines -join '  ') }
    } else {
        Write-Output ('找不到文字文件：' + $full)
    }
}

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms

$font  = New-Object System.Drawing.Font('Microsoft YaHei', $Size, [System.Drawing.FontStyle]::Bold)
$area  = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
$stripH = [int]($Size * 2.6)
$tsz = [System.Windows.Forms.TextRenderer]::MeasureText($Text, $font, [System.Drawing.Size]::new(20000, 500), [System.Windows.Forms.TextFormatFlags]::NoPadding)

# 滚动速度：每 16 毫秒左移 3 像素 -> 187.5 像素/秒（逻辑像素）
$script:speed = 187.5

# -Auto：按文字长度自动决定停留时间，保证整段至少完整滚过一遍
if ($Auto -and -not $PSBoundParameters.ContainsKey('Seconds')) {
    if ($NoScroll) {
        $need = [int][Math]::Ceiling($Text.Length / 8.0) + 3
    } else {
        $need = [int][Math]::Ceiling(($area.Width + $tsz.Width) / $script:speed) + 3
    }
    if ($need -lt 5) { $need = 5 }
    $Seconds = $need
}

if ($DryRun) {
    Write-Output ('TEXT=' + $Text)
    Write-Output ('WIDTH=' + $tsz.Width)
    Write-Output ('SECONDS=' + $Seconds)
    exit 0
}

[System.Windows.Forms.Application]::EnableVisualStyles()
$brush = New-Object System.Drawing.SolidBrush([System.Drawing.ColorTranslator]::FromHtml($Color))
$bgCol = [System.Drawing.ColorTranslator]::FromHtml($BgColor)

$topPos = $area.Top + [int](($area.Height - $stripH) / 2)
if ($Position -eq 'top')    { $topPos = $area.Top }
if ($Position -eq 'bottom') { $topPos = $area.Bottom - $stripH }

# 背景层：整条半透明
$bgForm = New-Object System.Windows.Forms.Form
$bgForm.FormBorderStyle = 'None'
$bgForm.StartPosition   = 'Manual'
$bgForm.TopMost         = $true
$bgForm.ShowInTaskbar   = $false
$bgForm.BackColor       = $bgCol
$bgForm.Opacity         = $BgAlpha
$bgForm.Left = $area.Left; $bgForm.Top = $topPos; $bgForm.Width = $area.Width; $bgForm.Height = $stripH

# 文字层：底色被 TransparencyKey 抠掉，所以文字 100% 不透明
$txtForm = New-Object System.Windows.Forms.Form
$txtForm.FormBorderStyle = 'None'
$txtForm.StartPosition   = 'Manual'
$txtForm.TopMost         = $true
$txtForm.ShowInTaskbar   = $false
$txtForm.BackColor       = $bgCol
$txtForm.TransparencyKey = $bgCol
$txtForm.KeyPreview      = $true
$txtForm.Left = $area.Left; $txtForm.Top = $topPos; $txtForm.Width = $area.Width; $txtForm.Height = $stripH

$script:posX = 0.0
$script:posY = [double](($stripH - $tsz.Height) / 2)
if ($NoScroll) { $script:posX = [double](($area.Width - $tsz.Width) / 2) } else { $script:posX = [double]$area.Width }

$txtForm.Add_Paint({
    param($s, $e)
    $e.Graphics.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAliasGridFit
    $e.Graphics.DrawString($Text, $font, $brush, [single]$script:posX, [single]$script:posY)
})

if (-not $NoScroll) {
    $script:move = New-Object System.Windows.Forms.Timer
    $script:move.Interval = 16
    $script:move.Add_Tick({
        $script:posX = $script:posX - 3
        if ($script:posX -lt (-1 * $tsz.Width)) { $script:posX = $area.Width }
        $txtForm.Invalidate()
    })
}

$txtForm.Add_KeyDown({ if ($_.KeyCode -eq 'Escape') { $txtForm.Close() } })

$script:left = [Math]::Max(1, $Seconds)
$script:kill = New-Object System.Windows.Forms.Timer
$script:kill.Interval = 1000
$script:kill.Add_Tick({
    $script:left = $script:left - 1
    if ($script:left -le 0) { $txtForm.Close() }
})

$txtForm.Add_Shown({
    if ($script:move) { $script:move.Start() }
    $script:kill.Start()
})

$bgForm.Show()
try { [void]$txtForm.ShowDialog() } finally {
    if ($script:move) { $script:move.Stop(); $script:move.Dispose() }
    $script:kill.Stop(); $script:kill.Dispose()
    $bgForm.Close(); $bgForm.Dispose()
    $brush.Dispose(); $font.Dispose()
}
exit 0
