@echo off
setlocal enabledelayedexpansion
cd /d "%~dp0"

echo ============================================
echo   AdSkipper 一键注入
echo ============================================
echo.

if "%~1"=="" goto NOARG

set "IPA=%~1"
set "DYLIB=dist\AdSkipper.dylib"

if not exist "%DYLIB%" goto NODYLIB

echo [1/2] 检查这个 IPA 有没有砸壳...
echo.
python tools\inject_ipa.py --ipa "%IPA%" --list
if errorlevel 1 goto BADIPA

echo.
echo [2/2] 开始注入...
echo.

set "OUT=%~dpn1-lc.ipa"
python tools\inject_ipa.py --ipa "%IPA%" --dylib "%DYLIB%" --config "AdSkipperConfig.plist" --out "%OUT%"
if errorlevel 1 goto INJECTFAIL

echo.
echo ============================================
echo   完成 产物:
echo   %OUT%
echo ============================================
echo.
echo 下一步: 把这个 IPA 导入 LiveContainer, 或者直接拖进 Sideloadly 签.
echo.
pause
exit /b 0

:NOARG
echo 用法: 把要注入的 IPA 文件拖到本文件上, 松手.
echo.
echo 注意: IPA 必须是已砸壳的, 否则装上会闪退.
echo.
pause
exit /b 1

:NODYLIB
echo [X] 找不到 %DYLIB%
echo.
echo     先去 GitHub Actions 跑一次构建, 把 AdSkipper.dylib
echo     下载下来放进 dist 目录. 详见 保姆级教程.md 第 1 步.
echo.
pause
exit /b 1

:BADIPA
echo.
echo [X] 读取失败, 这个文件可能不是合法 IPA.
pause
exit /b 1

:INJECTFAIL
echo.
echo [X] 注入失败, 看上面的错误信息.
echo     如果是 not enough padding, 改用 Sideloadly 的 dylib 注入框.
pause
exit /b 1
