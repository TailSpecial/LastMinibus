@echo off
setlocal
cd /d "%~dp0"
set "failed=0"
if not exist ".godot\global_script_class_cache.cfg" (
    Godot_v4.8-stable_win64_console.exe --headless --path . --import
    if errorlevel 1 exit /b 1
)
Godot_v4.8-stable_win64_console.exe --headless --path . --script res://tests/test_runner.gd
if not "%errorlevel%"=="0" set "failed=1"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "tests\run_coop_test.ps1"
if not "%errorlevel%"=="0" set "failed=1"
exit /b %failed%
