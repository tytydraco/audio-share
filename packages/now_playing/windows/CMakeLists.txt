cmake_minimum_required(VERSION 3.14)
set(PROJECT_NAME "now_playing")
project(${PROJECT_NAME} LANGUAGES CXX)

# Reads Windows' media controls (the same info as the volume flyout) through
# C++/WinRT, which ships with the Windows SDK.
add_library(now_playing SHARED "now_playing.cpp")
target_compile_features(now_playing PRIVATE cxx_std_20)
target_compile_options(now_playing PRIVATE /EHsc)
target_link_libraries(now_playing PRIVATE windowsapp)

set(now_playing_bundled_libraries $<TARGET_FILE:now_playing> PARENT_SCOPE)
