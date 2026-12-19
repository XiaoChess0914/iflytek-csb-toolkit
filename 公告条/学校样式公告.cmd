@echo off
rem 学校样式公告条：双击运行，顶部半透明背景 + 纯白滚动文字，停留时间按文字长度自动计算。
rem 附加参数会转给 LocalNotice.ps1，例如 -Seconds 30 -BgAlpha 0.5 -Position bottom
start "" /b powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "%~dp0LocalNotice.ps1" -Preset school -Auto %*
exit /b 0
