@echo off
setlocal

set SCRIPT_DIR=%~dp0
rem Prefer a native batch launcher to avoid PowerShell ExecutionPolicy issues.
call "%SCRIPT_DIR%open_vcd_auto.bat" %*

if errorlevel 1 (
    echo.
    echo Failed to open VCD with GTKWave.
    pause
)

endlocal
