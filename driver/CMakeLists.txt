cmake_minimum_required(VERSION 3.16)
project(fpga_audio_stream_driver CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

set(PROJECT_ROOT "${CMAKE_CURRENT_SOURCE_DIR}/..")
file(TO_CMAKE_PATH "${PROJECT_ROOT}/iir_dc/iir_dc_dc_bit.bit" DEFAULT_BITFILE_PATH)
file(TO_CMAKE_PATH "${PROJECT_ROOT}/iir_dc/iir_dc_cons.xml" DEFAULT_CONSTRAINT_PATH)
file(TO_CMAKE_PATH "${PROJECT_ROOT}/scripts/generated.wav" DEFAULT_INPUT_WAV_PATH)
file(TO_CMAKE_PATH "${PROJECT_ROOT}/top_gate.v" DEFAULT_RTL_PATH)

set(VLFD_FFI_ROOT "" CACHE PATH "Path containing vlfd_ffi.h and libvlfd_ffi.a")
if (NOT VLFD_FFI_ROOT)
    set(VLFD_FFI_ROOT "${CMAKE_CURRENT_SOURCE_DIR}")
endif()

find_path(VLFD_FFI_INCLUDE_DIR
    NAMES vlfd_ffi.h
    HINTS
        "${VLFD_FFI_ROOT}"
        "${CMAKE_CURRENT_SOURCE_DIR}"
)

find_library(VLFD_FFI_LIBRARY
    NAMES vlfd_ffi libvlfd_ffi
    HINTS
        "${VLFD_FFI_ROOT}"
        "${CMAKE_CURRENT_SOURCE_DIR}"
)

if (NOT VLFD_FFI_INCLUDE_DIR OR NOT VLFD_FFI_LIBRARY)
    message(FATAL_ERROR
        "Cannot find vlfd_ffi.h or libvlfd_ffi.a. Set -DVLFD_FFI_ROOT=<path> to a folder containing both files.")
endif()

add_executable(fpga_audio_stream
    fpga_audio_stream.cpp
)

target_include_directories(fpga_audio_stream PRIVATE
    "${VLFD_FFI_INCLUDE_DIR}"
)

target_compile_definitions(fpga_audio_stream PRIVATE
    DEFAULT_BITFILE_PATH="${DEFAULT_BITFILE_PATH}"
    DEFAULT_CONSTRAINT_PATH="${DEFAULT_CONSTRAINT_PATH}"
    DEFAULT_INPUT_WAV_PATH="${DEFAULT_INPUT_WAV_PATH}"
    DEFAULT_RTL_PATH="${DEFAULT_RTL_PATH}"
)

target_link_libraries(fpga_audio_stream PRIVATE
    "${VLFD_FFI_LIBRARY}"
)

if (MINGW)
    # Rust staticlib on windows-gnu usually needs explicit system libs.
    target_link_libraries(fpga_audio_stream PRIVATE
        ws2_32
        userenv
        ntdll
        bcrypt
        iphlpapi
        advapi32
        secur32
        shell32
        ole32
        oleaut32
    )
endif()

