<#
.SYNOPSIS
    畅言课堂管家 (CSB Client) 屏幕监控 —— 一个脚本，全程开关。
.DESCRIPTION
    双击或运行后会问一句 Y/N：
      Y = 关闭：把 screenShotSwitch 改成 0、停用并禁用 csbtvnserver 服务、结束采集进程，
          并把本机锁死（配置文件只读 + ACL 拒绝写入、screenshot 目录拒绝写入、
          AssistVStream.exe / CSB_TvnServer.exe 拒绝执行），
          同时禁止 CSB_QITools.exe 执行并锁定日志包临时目录（不再向平台上传日志包）。
      N = 开启：清掉上面所有 ACL 与只读、还原原始配置、服务恢复为 Manual、重启 CoreService，
          并解除 CSB_QITools.exe 与日志临时目录的限制。
    改动记录在 state\journal.json，原始配置备份在 state\CoreServiceConfig.ini.orig。
.PARAMETER Mode
    Ask（默认，交互询问）/ Disable / Enable
.PARAMETER DryRun
    只打印计划，不执行任何改动（DryRun 不需要管理员权限）
.EXAMPLE
    .\CSB-ScreenControl.ps1
    .\CSB-ScreenControl.ps1 -Mode Disable -DryRun
    .\CSB-ScreenControl.ps1 -Mode Enable
#>
[CmdletBinding()]
param(
    [ValidateSet('Ask','Disable','Enable')]
    [string]$Mode = 'Ask',
    [switch]$DryRun,
    [string]$InstallDir = 'C:\Program Files (x86)\CSB_Client'
)

$ErrorActionPreference = 'Continue'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}

$StateDir  = Join-Path $PSScriptRoot 'state'
$LogPath   = Join-Path $StateDir 'log.txt'
$Journal   = Join-Path $StateDir 'journal.json'
$Latin1    = [Text.Encoding]::GetEncoding(28591)
$CRLF      = [string][char]13 + [string][char]10
$SidAll    = '*S-1-1-0'

# ---------------------------------------------------------------- 基础函数
function Write-Log([string]$msg, [string]$color = 'Gray') {
    $line = '[{0}] {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $msg
    Write-Host $line -ForegroundColor $color
    if (-not (Test-Path $StateDir)) { New-Item -ItemType Directory -Path $StateDir -Force | Out-Null }
    Add-Content -LiteralPath $LogPath -Value $line -Encoding UTF8
}

function Invoke-Step([string]$desc, [scriptblock]$action) {
    Write-Host ''
    Write-Host ('[*] ' + $desc) -ForegroundColor Cyan
    if ($DryRun) { Write-Log ('DRYRUN  ' + $desc) 'Yellow'; return }
    try { & $action; Write-Log ('OK      ' + $desc) 'Green' }
    catch { Write-Log ('FAIL    ' + $desc + '  ->  ' + $_.Exception.Message) 'Red'; throw }
}

function Test-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $pr = New-Object Security.Principal.WindowsPrincipal($id)
    return $pr.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-IniText([string]$path) { $Latin1.GetString([IO.File]::ReadAllBytes($path)) }
function Save-IniText([string]$path, [string]$text) { [IO.File]::WriteAllBytes($path, $Latin1.GetBytes($text)) }

function Get-IniKey([string]$path, [string]$key) {
    $t = Get-IniText $path
    $m = [regex]::Match($t, '(?im)^\s*' + [regex]::Escape($key) + '\s*=\s*([^\r\n]*)')
    if ($m.Success) { return $m.Groups[1].Value.Trim() }
    return $null
}

function Set-IniKey([string]$path, [string]$key, [string]$value) {
    $t = Get-IniText $path
    $repl = ($key + '=' + $value).Replace('$', '$$')
    $pattern = '(?im)^\s*' + [regex]::Escape($key) + '\s*=\s*[^\r\n]*'
    if ([regex]::IsMatch($t, $pattern)) {
        $t = [regex]::Replace($t, $pattern, $repl)
    } elseif ([regex]::IsMatch($t, '(?im)^\[mqtt\]\s*$')) {
        $t = [regex]::Replace($t, '(?im)^\[mqtt\]\s*$', ('[mqtt]' + $CRLF + $key + '=' + $value), 1)
    } else {
        $t = $t.TrimEnd() + $CRLF + $CRLF + '[mqtt]' + $CRLF + $key + '=' + $value + $CRLF
    }
    Save-IniText $path $t
}

function Add-DenyAcl([string]$path, [string]$rights) {
    if (-not (Test-Path -LiteralPath $path)) { throw ('路径不存在: ' + $path) }
    $out = & icacls.exe $path /deny ($SidAll + ':' + $rights) 2>&1
    if ($LASTEXITCODE -ne 0) { throw ('icacls 失败: ' + $path + ' -> ' + ($out -join ' ')) }
}

function Remove-DenyAcl([string]$path) {
    if (-not (Test-Path -LiteralPath $path)) { return }
    $null = & icacls.exe $path /remove:d $SidAll 2>&1
}

function Clear-ReadOnly([string]$path) {
    try { (Get-Item -LiteralPath $path).IsReadOnly = $false } catch { $null = & attrib.exe -R $path 2>&1 }
    if ((Get-Item -LiteralPath $path).IsReadOnly) { throw ('无法清除只读属性: ' + $path) }
}

function Restart-CoreService([string]$dir) {
    Get-Process -Name 'CSB_CoreService' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 3
    if (-not (Get-Process -Name 'CSB_CoreService' -ErrorAction SilentlyContinue)) {
        Start-Sleep -Seconds 5
        if (-not (Get-Process -Name 'CSB_CoreService' -ErrorAction SilentlyContinue)) {
            Start-Process -FilePath (Join-Path $dir 'CSB_CoreService.exe') -WorkingDirectory $dir
        }
    }
}

function Show-Status {
    Write-Host ''
    Write-Host '============ 当前状态 ============' -ForegroundColor Cyan
    $ini = Join-Path $InstallDir 'config\CoreServiceConfig.ini'
    if (Test-Path -LiteralPath $ini) {
        Write-Host ('  screenShotSwitch      = ' + (Get-IniKey $ini 'screenShotSwitch'))
        Write-Host ('  配置文件只读          = ' + (Get-Item -LiteralPath $ini).IsReadOnly)
        $d = @((Get-Acl -LiteralPath $ini).Access | Where-Object { $_.AccessControlType -eq 'Deny' })
        Write-Host ('  配置拒绝项            = ' + $d.Count)
    }
    $svc = Get-Service -Name 'csbtvnserver' -ErrorAction SilentlyContinue
    if ($svc) {
        $sm = (Get-CimInstance Win32_Service -Filter "Name='csbtvnserver'" -ErrorAction SilentlyContinue).StartMode
        Write-Host ('  服务 csbtvnserver     = ' + $svc.Status + ' / ' + $sm)
    } else { Write-Host '  服务 csbtvnserver     = 未安装' }
    $shot = Join-Path $InstallDir 'screenshot'
    if (Test-Path -LiteralPath $shot) {
        $sd = @((Get-Acl -LiteralPath $shot).Access | Where-Object { $_.AccessControlType -eq 'Deny' })
        Write-Host ('  screenshot 拒绝项     = ' + $sd.Count)
    }
    foreach ($n in @('CSB_TvnServer','AssistVStream','CSB_QITools','CSB_CoreService')) {
        $p = Get-Process -Name $n -ErrorAction SilentlyContinue
        Write-Host ('  进程 ' + $n.PadRight(16) + '= ' + $(if ($p) { '运行中' } else { '未运行' }))
    }
    $qi = Join-Path $InstallDir 'CSB_QITools.exe'
    if (Test-Path -LiteralPath $qi) {
        $qd = @((Get-Acl -LiteralPath $qi).Access | Where-Object { $_.AccessControlType -eq 'Deny' })
        Write-Host ('  日志包上传 QITools    = ' + $(if ($qd.Count -gt 0) { '已阻断' } else { '可用' }))
    }
    if (Test-Path -LiteralPath 'D:\UsrReportLog') {
        $ld = @((Get-Acl -LiteralPath 'D:\UsrReportLog').Access | Where-Object { $_.AccessControlType -eq 'Deny' })
        Write-Host ('  日志临时目录          = ' + $(if ($ld.Count -gt 0) { '已锁定' } else { '可写' }))
    }
    $lz = Join-Path $InstallDir 'log'
    if (Test-Path -LiteralPath $lz) {
        $zc = @(Get-ChildItem -LiteralPath $lz -Filter '*.zip' -File -ErrorAction SilentlyContinue).Count
        Write-Host ('  已打包日志包          = ' + $zc + ' 个')
    }
    Write-Host ''
}

# ---------------------------------------------------------------- 两条流程
function Invoke-Disable([string]$Dir) {
    $IniPath   = Join-Path $Dir 'config\CoreServiceConfig.ini'
    $ShotDir   = Join-Path $Dir 'screenshot'
    $VncExe    = Join-Path $Dir 'tvnserver\CSB_TvnServer.exe'
    $AssistExe = Join-Path $Dir 'AssistVStream.exe'
    $QiExe     = Join-Path $Dir 'CSB_QITools.exe'
    $LogDir    = Join-Path $Dir 'log'
    $LogStage  = 'D:\UsrReportLog'
    $BackupIni = Join-Path $StateDir 'CoreServiceConfig.ini.orig'

    $svcOrig = Get-CimInstance Win32_Service -Filter "Name='csbtvnserver'" -ErrorAction SilentlyContinue
    $j = [ordered]@{
        InstallDir       = $Dir
        IniPath          = $IniPath
        IniBackup        = $BackupIni
        Mode             = 'Disable'
        Level            = 'Strict'
        IniReadOnly      = $false
        IniDenyAcl       = $false
        ShotDirDenyAcl   = $false
        ExeDenyAcl       = @()
        LogExeDenyAcl    = @()
        LogStageDenyAcl  = $false
        LogZipsRemoved   = 0
        ServiceExisted   = [bool]$svcOrig
        ServiceStartMode = $(if ($svcOrig) { $svcOrig.StartMode } else { '' })
        ServiceStatus    = $(if ($svcOrig) { $svcOrig.State } else { '' })
        DisabledAt       = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
    }

    Invoke-Step '清理上一次遗留的只读属性与 ACL 限制（可重复运行）' {
        # 顺序很重要：Everyone 的 Deny 优先于 Allow，带拒绝写入的 ACL 时连管理员都改不了只读属性
        Remove-DenyAcl $IniPath
        Remove-DenyAcl $ShotDir
        Remove-DenyAcl $AssistExe
        Remove-DenyAcl $VncExe
        Remove-DenyAcl $QiExe
        Remove-DenyAcl $LogStage
        if (Test-Path -LiteralPath $IniPath) { Clear-ReadOnly $IniPath }
    }

    if (-not (Test-Path -LiteralPath $BackupIni)) {
        Invoke-Step ('备份原始配置 -> ' + $BackupIni) { Copy-Item -LiteralPath $IniPath -Destination $BackupIni -Force }
    } else {
        Write-Log ('原始配置备份已存在，保留不动: ' + $BackupIni) 'DarkGray'
    }

    Invoke-Step '把 screenShotSwitch 改为 0（停止定时截屏上传）' { Set-IniKey $IniPath 'screenShotSwitch' '0' }

    if ($svcOrig) {
        Invoke-Step '停止 VNC 服务 csbtvnserver' { Stop-Service -Name 'csbtvnserver' -Force -ErrorAction SilentlyContinue }
        Invoke-Step '把 csbtvnserver 启动类型设为 Disabled' { Set-Service -Name 'csbtvnserver' -StartupType Disabled -ErrorAction Stop }
    } else {
        Write-Log '未找到服务 csbtvnserver，跳过' 'Yellow'
    }

    Invoke-Step '结束 CSB_TvnServer.exe / AssistVStream.exe' {
        foreach ($n in @('CSB_TvnServer','AssistVStream')) {
            Get-Process -Name $n -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
        }
    }

    Invoke-Step '给核心配置文件加只读属性' { (Get-Item -LiteralPath $IniPath).IsReadOnly = $true }
    Invoke-Step '配置文件拒绝 Everyone 写入（防被静默改回）' { Add-DenyAcl $IniPath '(WD,AD,WEA,WA)' }
    Invoke-Step 'screenshot 目录拒绝 Everyone 写入（截图落不了盘）' {
        if (-not (Test-Path -LiteralPath $ShotDir)) { New-Item -ItemType Directory -Path $ShotDir -Force | Out-Null }
        Add-DenyAcl $ShotDir '(OI)(CI)(WD,AD,WEA,WA)'
    }
    Invoke-Step '拒绝启动 AssistVStream.exe 与 CSB_TvnServer.exe' {
        foreach ($p in @($AssistExe, $VncExe)) { Add-DenyAcl $p '(X)' }
    }

    Invoke-Step '结束 CSB_QITools.exe 并拒绝其执行（停掉每日自检的日志包上传）' {
        Get-Process -Name 'CSB_QITools' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
        if (Test-Path -LiteralPath $QiExe) { Add-DenyAcl $QiExe '(X)' }
    }

    Invoke-Step '删除已打包的日志包 log 目录下的 zip（断掉平台可下载的日志来源）' {
        $script:RemovedZips = 0
        if (Test-Path -LiteralPath $LogDir) {
            $zips = @(Get-ChildItem -LiteralPath $LogDir -Filter '*.zip' -File -ErrorAction SilentlyContinue)
            foreach ($z in $zips) { Remove-Item -LiteralPath $z.FullName -Force -ErrorAction SilentlyContinue }
            $script:RemovedZips = $zips.Count
        }
    }

    Invoke-Step '锁定日志临时目录 D:\UsrReportLog（防重新打包上传）' {
        if (-not (Test-Path -LiteralPath $LogStage)) { New-Item -ItemType Directory -Path $LogStage -Force | Out-Null }
        Add-DenyAcl $LogStage '(WD,AD,WEA,WA)'
    }

    Invoke-Step '重启 CSB_CoreService.exe 让新配置生效' { Restart-CoreService $Dir }

    if (-not $DryRun) {
        $j.IniReadOnly    = [bool](Get-Item -LiteralPath $IniPath).IsReadOnly
        $j.IniDenyAcl     = $true
        $j.ShotDirDenyAcl = $true
        $j.ExeDenyAcl     = @(@($AssistExe, $VncExe) | Where-Object { Test-Path -LiteralPath $_ })
        $j.LogExeDenyAcl   = @(@($QiExe) | Where-Object { Test-Path -LiteralPath $_ })
        $j.LogStageDenyAcl = (Test-Path -LiteralPath $LogStage)
        $j.LogZipsRemoved  = $script:RemovedZips
        New-Item -ItemType Directory -Path $StateDir -Force | Out-Null
        ($j | ConvertTo-Json -Depth 5) | Set-Content -LiteralPath $Journal -Encoding UTF8
        Write-Log ('已写还原日志: ' + $Journal) 'DarkGray'
    }
}

function Invoke-Enable([string]$Dir) {
    $IniPath   = Join-Path $Dir 'config\CoreServiceConfig.ini'
    $ShotDir   = Join-Path $Dir 'screenshot'
    $VncExe    = Join-Path $Dir 'tvnserver\CSB_TvnServer.exe'
    $AssistExe = Join-Path $Dir 'AssistVStream.exe'
    $QiExe     = Join-Path $Dir 'CSB_QITools.exe'
    $LogDir    = Join-Path $Dir 'log'
    $LogStage  = 'D:\UsrReportLog'
    $BackupIni = Join-Path $StateDir 'CoreServiceConfig.ini.orig'

    $j = $null
    if (Test-Path -LiteralPath $Journal) {
        try { $j = Get-Content -LiteralPath $Journal -Raw -Encoding UTF8 | ConvertFrom-Json } catch { $j = $null }
    }
    if ($j) { Write-Log ('读取还原日志: ' + $Journal) 'DarkGray' }
    else { Write-Log '没有还原日志，按默认值还原（开关置 1、VNC 服务 Manual）' 'Yellow' }

    Invoke-Step '清除配置文件 ACL 拒绝项' { Remove-DenyAcl $IniPath }
    Invoke-Step '清除 screenshot 目录 ACL 拒绝项' { Remove-DenyAcl $ShotDir }
    Invoke-Step '清除两个采集程序的 ACL 拒绝项' { Remove-DenyAcl $AssistExe; Remove-DenyAcl $VncExe }
    Invoke-Step '解除 CSB_QITools.exe 的拒绝执行（恢复每日自检）' { Remove-DenyAcl $QiExe }
    Invoke-Step '解除日志临时目录 D:\UsrReportLog 的写入限制' { Remove-DenyAcl $LogStage }
    Invoke-Step '去掉配置文件只读属性' {
        if (Test-Path -LiteralPath $IniPath) { Clear-ReadOnly $IniPath }
    }

    if (Test-Path -LiteralPath $BackupIni) {
        Invoke-Step ('从备份还原原始配置 -> ' + $IniPath) { Copy-Item -LiteralPath $BackupIni -Destination $IniPath -Force }
    }
    Invoke-Step '确保 screenShotSwitch = 1（恢复定时截屏上传）' {
        if (-not (Test-Path -LiteralPath $IniPath)) { throw ('配置文件不存在: ' + $IniPath) }
        Set-IniKey $IniPath 'screenShotSwitch' '1'
    }

    $svc = Get-CimInstance Win32_Service -Filter "Name='csbtvnserver'" -ErrorAction SilentlyContinue
    if ($svc) {
        $startMode = 'Manual'
        if ($j -and $j.ServiceStartMode) { $startMode = [string]$j.ServiceStartMode }
        Invoke-Step ('把 csbtvnserver 启动类型恢复为 ' + $startMode) { Set-Service -Name 'csbtvnserver' -StartupType $startMode -ErrorAction Stop }
        if ($j -and [string]$j.ServiceStatus -eq 'Running') {
            Invoke-Step '启动服务 csbtvnserver' { Start-Service -Name 'csbtvnserver' -ErrorAction Stop }
        }
    }

    Invoke-Step '重启 CSB_CoreService.exe 让配置生效' { Restart-CoreService $Dir }
}

# ---------------------------------------------------------------- 入口
Write-Host ''
Write-Host '  畅言课堂管家 CSB Client —— 屏幕监控 一键开关' -ForegroundColor White
Write-Host ('  DryRun: ' + [bool]$DryRun + '    模式: ' + $Mode) -ForegroundColor DarkGray
Write-Host '----------------------------------------------------------------' -ForegroundColor DarkGray

# 启动即留痕：即使后面提权/交互失败，也能在 state\log.txt 里看到这次运行
Write-Log ('启动 Mode=' + $Mode + ' DryRun=' + [bool]$DryRun + ' Admin=' + (Test-Admin)) 'DarkGray'

if ($Mode -eq 'Ask') {
    $choice = $null
    while (-not $choice) {
        Write-Host ''
        Write-Host '  Y = 关闭屏幕监控（全锁死：停截屏 + 停 VNC + 锁死本机）' -ForegroundColor Yellow
        Write-Host '  N = 全部开启（恢复所有功能）' -ForegroundColor Green
        Write-Host '  是否关闭？(Y/N) ' -NoNewline -ForegroundColor White
        $ans = Read-Host
        if ($null -eq $ans) { Write-Host '  无法读取输入，退出。' -ForegroundColor Red; Read-Host '  按回车键关闭本窗口...' ; exit 1 }
        if ($ans.Trim() -match '^(y|yes|Y|YES|是|关闭)$') { $choice = 'Disable' }
        elseif ($ans.Trim() -match '^(n|no|N|NO|否|开启|不)$') { $choice = 'Enable' }
        else { Write-Host '  请输入 Y 或 N。' -ForegroundColor Red }
    }
    $Mode = $choice
}

if (-not $DryRun -and -not (Test-Admin)) {
    Write-Host ''
    Write-Host '  需要管理员权限，正在请求提升...' -ForegroundColor Yellow
    $argList = @('-NoProfile','-ExecutionPolicy','Bypass','-NoExit','-File',('"' + $PSCommandPath + '"'),'-InstallDir',('"' + $InstallDir + '"'),'-Mode',$Mode)
    if ($DryRun) { $argList += '-DryRun' }
    try {
        Start-Process -FilePath 'powershell.exe' -ArgumentList $argList -Verb RunAs -Wait
        exit 0
    } catch {
        Write-Log ('FAIL 提权失败 -> ' + $_.Exception.Message) 'Red'
        Write-Host '  提升失败。请右键脚本 -> 以管理员身份运行，或先打开管理员 PowerShell。' -ForegroundColor Red
        Write-Host ''
        Write-Host '  按回车键关闭本窗口...' -ForegroundColor Yellow
        $null = Read-Host
        exit 1
    }
}

Write-Log ('开始执行 Mode=' + $Mode + ' DryRun=' + [bool]$DryRun)

$Dir = (Resolve-Path -LiteralPath $InstallDir -ErrorAction Stop).Path
if (-not (Test-Path -LiteralPath (Join-Path $Dir 'CSB_Assistant.exe'))) {
    Write-Host ('  目录不像 CSB_Client 安装目录: ' + $Dir) -ForegroundColor Red
    exit 1
}

try {
    if ($Mode -eq 'Disable') {
        Write-Host ''
        Write-Host '  >>> 正在关闭屏幕监控（全锁死）' -ForegroundColor Yellow
        Invoke-Disable $Dir
    } else {
        Write-Host ''
        Write-Host '  >>> 正在恢复全部功能' -ForegroundColor Green
        Invoke-Enable $Dir
    }
} catch {
    Write-Host ''
    Write-Host ('  执行中断: ' + $_.Exception.Message) -ForegroundColor Red
    Write-Host ('  详细日志: ' + $LogPath) -ForegroundColor Red
    Show-Status
    exit 1
}

Show-Status

if ($DryRun) {
    Write-Host '  DryRun 结束，以上状态未被修改。' -ForegroundColor Yellow
} elseif ($Mode -eq 'Disable') {
    Write-Host '  已关闭并锁死。恢复：重新运行本脚本并输入 N。' -ForegroundColor Green
} else {
    Write-Host '  已恢复全部功能。' -ForegroundColor Green
}
Write-Host ''
exit 0
