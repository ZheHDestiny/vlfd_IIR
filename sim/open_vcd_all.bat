@echo off
setlocal EnableDelayedExpansion

rem open_vcd_all.bat
rem Usage: open_vcd_all.bat [vcd_dir]
rem Finds tb_hp_filter_zeros.vcd, tb_hp_filter_impulse.vcd, tb_hp_filter_step.vcd and opens them together in GTKWave.

set SIMDIR=%~dp0
set VCD_DIR=%~1
if "%VCD_DIR%"=="" set VCD_DIR=%SIMDIR%

set FILES=
for %%F in ("%VCD_DIR%\tb_hp_filter_zeros.vcd" "%VCD_DIR%\tb_hp_filter_impulse.vcd" "%VCD_DIR%\tb_hp_filter_step.vcd") do (
    if exist %%~F (
        if defined FILES (
            set FILES=!FILES! %%~F
        ) else (
            set FILES=%%~F
        )
    )
)
if not defined FILES (
    echo No VCD files found in %VCD_DIR%.
    echo Expected: tb_hp_filter_zeros.vcd tb_hp_filter_impulse.vcd tb_hp_filter_step.vcd
    pause
    exit /b 1
)

rem Try gtkwave in PATH
where gtkwave >nul 2>&1
if %errorlevel%==0 (
    start "GTKWave" gtkwave %FILES%
    exit /b 0
)

rem Try common install locations
if exist "C:\Program Files\gtkwave\bin\gtkwave.exe" (
    start "GTKWave" "C:\Program Files\gtkwave\bin\gtkwave.exe" %FILES%
    exit /b 0
)
if exist "C:\Program Files (x86)\gtkwave\bin\gtkwave.exe" (
    start "GTKWave" "C:\Program Files (x86)\gtkwave\bin\gtkwave.exe" %FILES%
    exit /b 0
)

echo Cannot find gtkwave. Add GTKWave to PATH or edit this script to point to gtkwave.exe.
pause
endlocal
