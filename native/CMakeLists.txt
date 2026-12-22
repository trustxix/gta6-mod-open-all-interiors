cmake_minimum_required(VERSION 3.24)
project(open_access_doors LANGUAGES CXX)
# VISE_SDK_INCLUDE_DIR: VISE's sdk/include (vise.h, vise.hpp), same version as the installed VISE.
set(VISE_SDK_INCLUDE_DIR "${CMAKE_CURRENT_LIST_DIR}/../../../research/vise-src/sdk/include" CACHE PATH "VISE sdk/include")
if(NOT EXISTS "${VISE_SDK_INCLUDE_DIR}/vise.hpp")
    message(FATAL_ERROR "VISE sdk/include not found: pass -DVISE_SDK_INCLUDE_DIR=<VISE>/sdk/include")
endif()
add_library(open_access_doors MODULE src/door_registry.cpp)
target_include_directories(open_access_doors PRIVATE "${VISE_SDK_INCLUDE_DIR}")
target_compile_features(open_access_doors PRIVATE cxx_std_20)
set_target_properties(open_access_doors PROPERTIES PREFIX "" SUFFIX ".asi" CXX_EXTENSIONS OFF
    MSVC_RUNTIME_LIBRARY "MultiThreaded")
target_compile_options(open_access_doors PRIVATE /W4 /WX /permissive- /EHa)
