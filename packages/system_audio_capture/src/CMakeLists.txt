cmake_minimum_required(VERSION 3.10)
project(system_audio_capture_library LANGUAGES C)

add_library(system_audio_capture SHARED "capture_miniaudio.c")
set_target_properties(system_audio_capture PROPERTIES OUTPUT_NAME "system_audio_capture")

if (UNIX)
  # miniaudio loads libpulse at runtime; it only needs libdl and pthreads here.
  target_link_libraries(system_audio_capture PRIVATE ${CMAKE_DL_LIBS} pthread m)
endif()
