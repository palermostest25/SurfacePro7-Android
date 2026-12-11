# Standalone NDK build of iptsd + iptsd-runner (the Android port from
# android-generic/iptsd). Everything is linked statically (including libc++),
# so the binaries only need bionic and liblog from the device.
#
# Configured by iptsd/build.sh; IPTSD_SRC points at the patched checkout.
cmake_minimum_required(VERSION 3.22)
project(iptsd-android CXX C)

include(FetchContent)
set(FETCHCONTENT_QUIET ON)

# Versions from the upstream meson wraps (subprojects/*.wrap)
FetchContent_Declare(cli11 URL https://github.com/CLIUtils/CLI11/archive/refs/tags/v2.6.1.tar.gz)
FetchContent_Declare(eigen URL https://gitlab.com/libeigen/eigen/-/archive/5.0.1/eigen-5.0.1.tar.bz2)
FetchContent_Declare(fmt   URL https://github.com/fmtlib/fmt/archive/12.0.0.tar.gz)
FetchContent_Declare(inih  URL https://github.com/benhoyt/inih/archive/r62.tar.gz)
FetchContent_Declare(gsl   URL https://github.com/microsoft/GSL/archive/v4.2.0.zip)
FetchContent_Declare(spdlog URL https://github.com/gabime/spdlog/archive/refs/tags/v1.15.3.tar.gz)
foreach(dep cli11 eigen fmt inih gsl spdlog)
  FetchContent_GetProperties(${dep})
  if(NOT ${dep}_POPULATED)
    FetchContent_Populate(${dep})
  endif()
endforeach()

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
# gnu++17 predefines the macro "linux", which breaks iptsd::core::linux
set(CMAKE_CXX_EXTENSIONS OFF)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)
add_compile_options(-Ulinux -O2 -march=x86-64-v3 -fexceptions -frtti -Wno-everything)

add_library(fmt_static STATIC ${fmt_SOURCE_DIR}/src/format.cc ${fmt_SOURCE_DIR}/src/os.cc)
target_include_directories(fmt_static PUBLIC ${fmt_SOURCE_DIR}/include)

add_library(inih_static STATIC ${inih_SOURCE_DIR}/ini.c ${inih_SOURCE_DIR}/cpp/INIReader.cpp)
target_include_directories(inih_static PUBLIC ${inih_SOURCE_DIR} ${inih_SOURCE_DIR}/cpp)

set(IPTSD_INCLUDES
  ${IPTSD_SRC}/src
  ${IPTSD_SRC}            # android_configure.h
  ${cli11_SOURCE_DIR}/include
  ${eigen_SOURCE_DIR}
  ${gsl_SOURCE_DIR}/include
  ${spdlog_SOURCE_DIR}/include)

function(iptsd_app name)
  file(GLOB_RECURSE srcs ${IPTSD_SRC}/src/apps/${name}/*.cpp)
  add_executable(${ARGV1} ${srcs})
  target_include_directories(${ARGV1} PRIVATE ${IPTSD_INCLUDES})
  target_compile_definitions(${ARGV1} PRIVATE SPDLOG_FMT_EXTERNAL)
  target_link_libraries(${ARGV1} PRIVATE fmt_static inih_static log -static-libstdc++)
endfunction()

iptsd_app(daemon iptsd)
iptsd_app(check-device iptsd-check-device)
iptsd_app(dump iptsd-dump)

add_executable(iptsd-runner
  ${IPTSD_SRC}/android/main.cpp
  ${IPTSD_SRC}/android/device_manager.cpp
  ${IPTSD_SRC}/android/ipts_detector.cpp)
set_source_files_properties(
  ${IPTSD_SRC}/android/main.cpp
  ${IPTSD_SRC}/android/device_manager.cpp
  ${IPTSD_SRC}/android/ipts_detector.cpp PROPERTIES LANGUAGE CXX)
target_include_directories(iptsd-runner PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/compat)
target_link_libraries(iptsd-runner PRIVATE log -static-libstdc++)
