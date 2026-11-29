# CMake toolchain for soft-float Kindles (koxtoolchain "kindlepw2").
#
# Expects two environment variables, set by the Nix derivations beside this:
#   KINDLE_TC     -- the toolchain root, holding bin/arm-kindlepw2-linux-gnueabi-gcc
#   KINDLE_PREFIX -- where this build's own dependencies were staged
#
# Modelled on ereolenWrapper's cross/kobo/kobo.cmake; its README explains the
# FORCEd binutils and the find-root settings.

set(CMAKE_SYSTEM_NAME Linux)
set(CMAKE_SYSTEM_PROCESSOR arm)

set(KINDLE_TC "$ENV{KINDLE_TC}")
set(KINDLE_PREFIX "$ENV{KINDLE_PREFIX}")
set(TRIPLE arm-kindlepw2-linux-gnueabi)

set(CMAKE_C_COMPILER   ${KINDLE_TC}/bin/${TRIPLE}-gcc)
set(CMAKE_CXX_COMPILER ${KINDLE_TC}/bin/${TRIPLE}-g++)

# FORCE: nixpkgs' CMake hook seeds an empty CMAKE_AR under stdenvNoCC.
set(CMAKE_AR      ${KINDLE_TC}/bin/${TRIPLE}-ar      CACHE FILEPATH "" FORCE)
set(CMAKE_RANLIB  ${KINDLE_TC}/bin/${TRIPLE}-ranlib  CACHE FILEPATH "" FORCE)
set(CMAKE_NM      ${KINDLE_TC}/bin/${TRIPLE}-nm      CACHE FILEPATH "" FORCE)
set(CMAKE_STRIP   ${KINDLE_TC}/bin/${TRIPLE}-strip   CACHE FILEPATH "" FORCE)
set(CMAKE_OBJCOPY ${KINDLE_TC}/bin/${TRIPLE}-objcopy CACHE FILEPATH "" FORCE)
set(CMAKE_OBJDUMP ${KINDLE_TC}/bin/${TRIPLE}-objdump CACHE FILEPATH "" FORCE)
set(CMAKE_LINKER  ${KINDLE_TC}/bin/${TRIPLE}-ld      CACHE FILEPATH "" FORCE)

set(CMAKE_SYSROOT ${KINDLE_TC}/${TRIPLE}/sysroot)
set(CMAKE_FIND_ROOT_PATH ${KINDLE_TC}/${TRIPLE}/sysroot ${KINDLE_PREFIX})
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)

# Cortex-A9 class, NEON, softfp calling convention: the same flags KOReader's
# own kindlepw2 build uses. A hard-float object would not load into its
# soft-float LuaJIT.
set(CMAKE_C_FLAGS_INIT   "-O2 -march=armv7-a -mfpu=neon -mfloat-abi=softfp")
set(CMAKE_CXX_FLAGS_INIT "-O2 -march=armv7-a -mfpu=neon -mfloat-abi=softfp")
