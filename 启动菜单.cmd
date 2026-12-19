@echo off
chcp 936 >nul
title DSH 工具合集
:menu
cls
echo ==============================================
echo   DSH 工具合集（U盘版，直接用）
echo ==============================================
echo   1. 畅言课堂管家 屏幕监控开关（关闭/开启）
echo   2. 本地公告（输入文字显示）
echo   3. 自定义公告（读取 公告文字.txt）
echo   4. 学校样式公告（顶部滚动条）
echo   0. 退出
echo.
set "C="
set /p C=请输入数字后回车: 
if "%C%"=="1" call "%~dp0CSB屏幕监控\CSB屏幕监控开关.cmd" & goto menu
if "%C%"=="2" call "%~dp0公告条\本地公告.cmd" & goto menu
if "%C%"=="3" call "%~dp0公告条\自定义公告.cmd" & goto menu
if "%C%"=="4" call "%~dp0公告条\学校样式公告.cmd" & goto menu
if "%C%"=="0" exit /b 0
goto menu
