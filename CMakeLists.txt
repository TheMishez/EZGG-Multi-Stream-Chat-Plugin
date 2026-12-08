# EZGG Multi-Stream Chat OBS plugin. Built by scripts/build.ps1, which supplies:
#   OBS_SOURCE_DIR     OBS Studio source at deps.json's tag (headers only)
#   OBS_LIB_DIR        obs.lib + obs-frontend-api.lib, import libs made from that OBS's DLLs
#   CMAKE_PREFIX_PATH  the Qt6 build that OBS version uses (obs-deps)
# Built against the oldest OBS it supports (30.0), so it loads in OBS 30 and newer.
cmake_minimum_required(VERSION 3.24)
project(ezgg-multi-stream-chat LANGUAGES C CXX)

set(PLUGIN_VERSION "0.0.0-dev" CACHE STRING "Plugin version")
set(OBS_SOURCE_DIR "" CACHE PATH "OBS Studio source tree")
set(OBS_LIB_DIR "" CACHE PATH "Folder with obs.lib and obs-frontend-api.lib")

find_package(Qt6 REQUIRED COMPONENTS Core Gui Widgets)

# The frontend API moved from UI/obs-frontend-api (OBS 30) to frontend/api (OBS 31+)
find_path(OBS_FRONTEND_DIR obs-frontend-api.h
  PATHS "${OBS_SOURCE_DIR}/UI/obs-frontend-api" "${OBS_SOURCE_DIR}/frontend/api"
  NO_DEFAULT_PATH REQUIRED)

# libobs's headers include a generated obsconfig.h; only these two values matter to a plugin
file(WRITE "${CMAKE_BINARY_DIR}/config/obsconfig.h"
     "#pragma once\n#define OBS_RELEASE_CANDIDATE 0\n#define OBS_BETA 0\n")

# Windows version info for the DLL ("1.2.3" -> 1,2,3)
string(REGEX MATCHALL "[0-9]+" _v "${PLUGIN_VERSION}.0.0.0")
list(SUBLIST _v 0 3 _v)
list(JOIN _v "," PLUGIN_VERSION_COMMAS)
configure_file(src/plugin.rc.in "${CMAKE_BINARY_DIR}/plugin.rc" @ONLY)

add_library(ezgg-multi-stream-chat MODULE src/plugin.cpp "${CMAKE_BINARY_DIR}/plugin.rc")
set_target_properties(ezgg-multi-stream-chat PROPERTIES PREFIX "" CXX_STANDARD 17 CXX_STANDARD_REQUIRED ON)
target_include_directories(ezgg-multi-stream-chat PRIVATE
  "${OBS_SOURCE_DIR}/libobs"
  "${OBS_FRONTEND_DIR}"
  "${CMAKE_SOURCE_DIR}/third_party/obs-browser"
  "${CMAKE_BINARY_DIR}/config")
target_compile_definitions(ezgg-multi-stream-chat PRIVATE
  UNICODE _UNICODE NOMINMAX WIN32_LEAN_AND_MEAN PLUGIN_VERSION="${PLUGIN_VERSION}")
if(MSVC)
  target_compile_options(ezgg-multi-stream-chat PRIVATE /W3 /utf-8 /Zc:__cplusplus /permissive-
    "/FI${CMAKE_SOURCE_DIR}/src/msvc-compat.h")
endif()

target_link_libraries(ezgg-multi-stream-chat PRIVATE
  Qt6::Core Qt6::Gui Qt6::Widgets
  "${OBS_LIB_DIR}/obs.lib"
  "${OBS_LIB_DIR}/obs-frontend-api.lib")
