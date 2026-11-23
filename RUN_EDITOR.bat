@echo off
setlocal
set "ROOT=%~dp0"
set "G=%ROOT%tools\Godot_v4.3-stable_win64.exe"
if exist "%G%" goto run
where godot.exe >nul 2>nul
if errorlevel 1 goto missing
set "G=godot.exe"
:run
start "" "%G%" --editor --path "%ROOT%."
exit /b 0
:missing
echo Godot 4.3 not found.
echo Put Godot_v4.3-stable_win64.exe in the tools folder, or install Godot 4.3.
pause
exit /b 1
