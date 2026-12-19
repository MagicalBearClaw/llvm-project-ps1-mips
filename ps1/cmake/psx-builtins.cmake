# compiler-rt builtins for mipsel-sony-psx, built by the just-built clang.
# Included by ps1-dev.cmake; usable on its own with `cmake -C` too.
#
#   ninja builtins
#
# writes lib/clang/<ver>/lib/mipsel-sony-psx/libclang_rt.builtins.a, the
# library the psx driver links by default.

set(LLVM_BUILTIN_TARGETS "mipsel-sony-psx" CACHE STRING "")

set(BUILTINS_mipsel-sony-psx_CMAKE_SYSTEM_NAME Generic CACHE STRING "")
set(BUILTINS_mipsel-sony-psx_CMAKE_BUILD_TYPE Release CACHE STRING "")
set(BUILTINS_mipsel-sony-psx_COMPILER_RT_BAREMETAL_BUILD ON CACHE BOOL "")
# The driver searches lib/clang/<ver>/lib/<triple>/ for psx.
set(BUILTINS_mipsel-sony-psx_LLVM_ENABLE_PER_TARGET_RUNTIME_DIR ON CACHE BOOL "")
# The host compiler's /MD etc. must not leak into a cross build.
set(BUILTINS_mipsel-sony-psx_CMAKE_MSVC_RUNTIME_LIBRARY "" CACHE STRING "")
set(BUILTINS_mipsel-sony-psx_CMAKE_C_COMPILER_LAUNCHER "" CACHE STRING "")
set(BUILTINS_mipsel-sony-psx_CMAKE_ASM_COMPILER_LAUNCHER "" CACHE STRING "")
# Recompile them when clang changes.
set(BUILTINS_mipsel-sony-psx_CMAKE_PROJECT_TOP_LEVEL_INCLUDES
  ${CMAKE_CURRENT_LIST_DIR}/psx-builtins-depend-on-clang.cmake CACHE STRING "")
