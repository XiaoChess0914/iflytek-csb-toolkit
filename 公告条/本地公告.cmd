@echo off
rem 本地公告：双击运行，输入文字后立刻显示（只在本机，不走学校通道）
set /p TXT=输入要显示的文字（直接回车用默认）: 
if "%TXT%"=="" set TXT=【本机测试】这是一条本地公告
start "" /b powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "%~dp0LocalNotice.ps1" -Text "%TXT%" -Auto -Position bottom
exit /b 0
