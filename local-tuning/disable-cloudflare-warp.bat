@echo off
chcp 65001 >nul
rem ============================================================
rem  停用官方 Cloudflare WARP 客户端（保留安装，仅禁止驻留/自启）
rem  原因：该托盘为 Teams 托管客户端，菜单里没有“退出”；
rem  后台服务 CloudflareWARP 以 Automatic 方式随开机启动。
rem  本脚本需管理员权限，会自动请求提权（UAC）。
rem ============================================================

net session >nul 2>&1
if %errorlevel% neq 0 (
  echo 需要管理员权限，正在请求提权...
  powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
  exit /b
)

set "WARP=C:\Program Files\Cloudflare\Cloudflare WARP\warp-cli.exe"

echo [1/4] 断开 WARP 隧道...
"%WARP%" disconnect

echo [2/4] 停止 WARP 后台服务...
sc stop CloudflareWARP

echo [3/4] 服务启动类型改为“手动”（不再随开机自启，需要时可手动启动）...
sc config CloudflareWARP start= demand

echo [4/4] 删除托盘自启项并结束托盘进程...
reg delete "HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Run" /v CloudflareWARP /f
taskkill /f /im "Cloudflare WARP.exe" 2>nul

echo.
echo 完成：WARP 已断开、服务改为手动、托盘自启项已清除。
echo.
echo 如需彻底卸载该客户端，在【管理员】命令行运行：
echo   MsiExec.exe /X{BC095815-030E-4AFD-8AA2-6B8A8FAE0B9A}
echo.
pause
