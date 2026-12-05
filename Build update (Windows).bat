@echo off
cd /d "%~dp0"
where py >nul 2>nul && (py -3 em5ii_patch.py %*) || (python em5ii_patch.py %*)
echo.
pause
