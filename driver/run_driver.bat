@echo off
setlocal enabledelayedexpansion

set "SCRIPT_DIR=%~dp0"
if "%SCRIPT_DIR:~-1%"=="\" set "SCRIPT_DIR=%SCRIPT_DIR:~0,-1%"
set "BUILD_DIR=%SCRIPT_DIR%\build-mingw"
set "VLFD_FFI_ROOT=%SCRIPT_DIR%"

set "BIT_PATH=%SCRIPT_DIR%\..\iir_dc\iir_dc_yosys_bit.bit"
set "CONS_PATH=%SCRIPT_DIR%\..\iir_dc\iir_dc_cons.xml"
set "IN_WAV=%SCRIPT_DIR%\..\scripts\generated.wav"
set "OUT_WAV=%SCRIPT_DIR%\fpga_filtered.wav"
set "TRACE_CSV=%SCRIPT_DIR%\driver_trace.csv"

set "DISPLAY_BIT=iir_dc_dc_bit.bit"
set "DISPLAY_CONS=iir_dc_cons.xml"
set "DISPLAY_IN_WAV=generated.wav"

echo [1/5] Checking required files...
if not exist "%BIT_PATH%" (
    echo [ERROR] Bitstream not found: %BIT_PATH%
    exit /b 1
)
if not exist "%CONS_PATH%" (
    echo [ERROR] Constraint XML not found: %CONS_PATH%
    exit /b 1
)
if not exist "%IN_WAV%" (
    echo [ERROR] Input WAV not found: %IN_WAV%
    echo         Please run scripts\synth_music.m first.
    exit /b 1
)
if not exist "%SCRIPT_DIR%\vlfd_ffi.h" (
    echo [ERROR] Missing vlfd_ffi.h in driver folder.
    exit /b 1
)
if not exist "%SCRIPT_DIR%\libvlfd_ffi.a" (
    echo [ERROR] Missing libvlfd_ffi.a in driver folder.
    exit /b 1
)

echo [2/5] Configuring CMake (MinGW Makefiles)...
cmake -S "%SCRIPT_DIR%" -B "%BUILD_DIR%" -G "MinGW Makefiles" -DVLFD_FFI_ROOT="%VLFD_FFI_ROOT%"
if errorlevel 1 (
    echo [ERROR] CMake configure failed.
    exit /b 2
)

echo [3/5] Building fpga_audio_stream...
cmake --build "%BUILD_DIR%" -j
if errorlevel 1 (
    echo [ERROR] Build failed.
    exit /b 3
)

set "EXE=%BUILD_DIR%\fpga_audio_stream.exe"
if not exist "%EXE%" (
    echo [ERROR] Executable not found: %EXE%
    exit /b 4
)

echo [4/5] Running driver (program FPGA + stream + capture)...
echo [INFO] Running bitstream : %DISPLAY_BIT%
echo [INFO] Constraint file   : %DISPLAY_CONS%
echo [INFO] Input WAV         : %DISPLAY_IN_WAV%
"%EXE%" --bit "%BIT_PATH%" --cons "%CONS_PATH%" --in "%IN_WAV%" --out "%OUT_WAV%" --trace "%TRACE_CSV%" --trace-decimation 1
if errorlevel 1 (
    echo [ERROR] Driver run failed. Check USB/board connection and toolchain setup.
    exit /b 5
)

echo [5/5] Done.
echo Output WAV : %OUT_WAV%
echo Trace CSV  : %TRACE_CSV%
echo [INFO] Running bitstream : %DISPLAY_BIT%
echo [INFO] Constraint file   : %DISPLAY_CONS%
echo [INFO] Input WAV         : %DISPLAY_IN_WAV%

endlocal
exit /b 0
