@echo off
setlocal
set "GODOT_EXE=Godot_v4.8-stable_win64.exe"
where %GODOT_EXE% >nul 2>nul
if errorlevel 1 (
    set "GODOT_EXE=%LOCALAPPDATA%\Microsoft\WinGet\Packages\GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe\Godot_v4.8-stable_win64.exe"
)
cd /d "%~dp0"
start "LastMinibus Host" "%GODOT_EXE%" --path "%~dp0." -- --auto-host --port 7777
timeout /t 2 /nobreak >nul
start "LastMinibus Client" "%GODOT_EXE%" --path "%~dp0." -- --auto-join --host 127.0.0.1 --port 7777
