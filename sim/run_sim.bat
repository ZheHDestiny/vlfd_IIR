@echo off
setlocal

set SCRIPT_DIR=%~dp0
rem Usage: run_sim.bat [TestMode]
rem TestMode: impulse | step | constant | trace | all (default all)
set TESTMODE=all
if not "%~1"=="" set TESTMODE=%~1
powershell -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT_DIR%run_sim.ps1" -OpenWave -TestMode %TESTMODE%

if errorlevel 1 (
    echo.
    echo Simulation failed.
    pause
)

endlocal
