@echo off
chcp 936 >nul
title 修复 Apple 证书 - 需要管理员权限
echo ==================================================
echo   修复 Apple 根证书
echo   作用：解决 iTunes「连接 Apple 账户服务器时出错」
echo         和 iloader 登录前的 TLS 失败
echo ==================================================
echo.
echo 即将请求管理员权限，弹出 UAC 时请点「是」。
echo.
powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath powershell -Verb RunAs -ArgumentList '-NoProfile -ExecutionPolicy Bypass -File \"%~dp0fix-apple-cert.ps1\"'"
echo.
echo 已发起。请在弹出的蓝色窗口里等它跑完。
pause