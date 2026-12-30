@echo off
setlocal
set "GODOT_EXE=Godot_v4.8-stable_win64.exe"
where %GODOT_EXE% >nul 2>nul
if errorlevel 1 (
    set "GODOT_EXE=%LOCALAPPDATA%\Microsoft\WinGet\Packages\GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe\Godot_v4.8-stable_win64.exe"
)
cd /d "%~dp0"
start "" "%GODOT_EXE%" -e --path "%~dp0."
