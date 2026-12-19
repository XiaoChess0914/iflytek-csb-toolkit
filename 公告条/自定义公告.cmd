@echo off
rem 自定义公告：编辑同目录的 公告文字.txt（记事本直接保存即可），再双击本文件。
rem 停留时间由 -Auto 按文字长度自动计算；想固定时长就把 -Auto 换成 -Seconds 30。
rem 位置可改 -Position top / center / bottom；背景透明度 -BgAlpha 0.4 之类。
start "" /b powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "%~dp0LocalNotice.ps1" -TextFile "%~dp0公告文字.txt" -Auto -Position top %*
exit /b 0
