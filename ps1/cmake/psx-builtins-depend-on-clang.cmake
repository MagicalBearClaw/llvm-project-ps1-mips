# Rebuild the psx builtins whenever clang is newer than their objects.
#
# Ninja does not treat the compiler as an input of an object file. When clang
# changes, LLVM only re-runs the builtins' configure step, so without this the
# archive keeps the old compiler's code.
#
# psx-builtins.cmake loads this file into the builtins' own CMake project,
# through CMAKE_PROJECT_TOP_LEVEL_INCLUDES.

function(psx_builtins_depend_on_clang)
  set(target clang_rt.builtins-mipsel)
  if(NOT TARGET ${target})
    message(FATAL_ERROR "${target} not found: the builtins would go stale when clang changes")
  endif()
  get_target_property(dir ${target} SOURCE_DIR)
  get_target_property(sources ${target} SOURCES)
  foreach(source IN LISTS sources)
    cmake_path(ABSOLUTE_PATH source BASE_DIRECTORY "${dir}")
    set_property(SOURCE "${source}" TARGET_DIRECTORY ${target}
      APPEND PROPERTY OBJECT_DEPENDS "${CMAKE_C_COMPILER}")
  endforeach()
endfunction()

# The target exists only once the whole project has been read.
cmake_language(DEFER CALL psx_builtins_depend_on_clang)
