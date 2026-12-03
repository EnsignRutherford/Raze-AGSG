#!/usr/bin/env bash
# Prepares the Atari GameStation Go (ARMv7-A hard-float, Debian Stretch glibc 2.24)
# CMake toolchain used for Raze, ZMusic and friends. Reuses the same GCC 13 +
# legacy Stretch sysroot + GCC 8 libstdc++ recipe as the Build-engine ports
# (see NBlood/platform/gamestation-go-build.sh).
#
# Usage: setup-toolchain.sh <work-dir>
# Writes <work-dir>/toolchain/{toolchain.cmake,linker/} and prints the file path.

set -euo pipefail

work="${1:?usage: setup-toolchain.sh <work-dir>}"
SDK="${SYSROOT:-/mnt/d/Development/SDKs/gamestation-go-dice-stretch-armhf}"
LEGACY="${LEGACY_SYSROOT:-/home/lebla/armhf-stretch-sysroot}"
LEGACY_CXX="${LEGACY_CXX_ROOT:-$LEGACY/opt/mame-gcc8/usr}"
CROSS="${CROSS:-arm-linux-gnueabihf-}"

for d in "$SDK" "$LEGACY" "$LEGACY_CXX/include/c++/8"; do
    [[ -d "$d" ]] || { echo "missing: $d" >&2; exit 1; }
done

tc="$work/toolchain"
overlay="$tc/linker"
rm -rf "$overlay"
mkdir -p "$overlay"
for lib in libc libdl libm libpthread librt; do
    script="$LEGACY/usr/lib/arm-linux-gnueabihf/$lib.so"
    if grep -q 'GNU ld script' "$script"; then
        sed -E \
            -e "s#(^|[[:space:](])/lib/arm-linux-gnueabihf/#\\1$LEGACY/lib/arm-linux-gnueabihf/#g" \
            -e "s#(^|[[:space:](])/usr/lib/arm-linux-gnueabihf/#\\1$LEGACY/usr/lib/arm-linux-gnueabihf/#g" \
            "$script" >"$overlay/$lib.so"
    else
        ln -s "$script" "$overlay/$lib.so"
    fi
done
ln -s "$SDK/runtime/libatomic.so.1" "$overlay/libatomic.so"

start="$LEGACY/usr/lib/arm-linux-gnueabihf"
crtbeginS="$("${CROSS}g++" -print-file-name=crtbeginS.o)"
crtendS="$("${CROSS}g++" -print-file-name=crtendS.o)"

cat >"$tc/toolchain.cmake" <<EOF
set(CMAKE_SYSTEM_NAME Linux)
set(CMAKE_SYSTEM_PROCESSOR arm)
set(CMAKE_C_COMPILER ${CROSS}gcc)
set(CMAKE_CXX_COMPILER ${CROSS}g++)
set(CMAKE_AR ${CROSS}ar)
set(CMAKE_RANLIB ${CROSS}ranlib)
set(CMAKE_STRIP ${CROSS}strip)
set(CMAKE_TRY_COMPILE_TARGET_TYPE EXECUTABLE)

set(GSG_SDK "$SDK")
set(GSG_LEGACY "$LEGACY")
set(GSG_LEGACY_CXX "$LEGACY_CXX")

set(CMAKE_FIND_ROOT_PATH "$SDK;$LEGACY;$tc/prefix")
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)

set(_gsg_common "--sysroot=$LEGACY -march=armv7-a -mfloat-abi=hard -mfpu=neon -fPIE")
set(_gsg_inc "-isystem$SDK/usr/include -isystem$LEGACY/usr/include -isystem$LEGACY/usr/include/arm-linux-gnueabihf -isystem$tc/prefix/include")
set(_gsg_cxxinc "-nostdinc++ -isystem$LEGACY_CXX/include/c++/8 -isystem$LEGACY_CXX/include/arm-linux-gnueabihf/c++/8 -isystem$LEGACY_CXX/include/c++/8/backward")
set(CMAKE_C_FLAGS_INIT "\${_gsg_common} \${_gsg_inc}")
set(CMAKE_CXX_FLAGS_INIT "\${_gsg_common} \${_gsg_cxxinc} \${_gsg_inc}")

set(_gsg_libs "-Wl,--no-as-needed -Wl,-l:libstdc++.so.6 -Wl,-l:libgcc_s.so.1 -Wl,-l:libatomic.so.1 -Wl,-l:libdl.so.2 -Wl,-l:libpthread.so.0 -Wl,-l:librt.so.1 -Wl,-l:libm.so.6 -Wl,-l:libc.so.6 -Wl,-l:ld-linux-armhf.so.3")
set(_gsg_ld "--sysroot=$LEGACY -nodefaultlibs -nostartfiles -Wl,-z,max-page-size=65536 -L$overlay -L$LEGACY_CXX/lib/arm-linux-gnueabihf -L$SDK/runtime -L$tc/prefix/lib -L$SDK/usr/lib/arm-linux-gnueabihf -L$LEGACY/lib/arm-linux-gnueabihf -L$LEGACY/usr/lib/arm-linux-gnueabihf -Wl,-rpath-link,$SDK/runtime -Wl,-rpath-link,$tc/prefix/lib -Wl,-rpath-link,$LEGACY/usr/lib/arm-linux-gnueabihf -Wl,-rpath-link,$LEGACY/lib/arm-linux-gnueabihf \${_gsg_libs}")
set(CMAKE_EXE_LINKER_FLAGS_INIT "-pie -Wl,--dynamic-linker=/lib/ld-linux-armhf.so.3 \${_gsg_ld}")
set(CMAKE_SHARED_LINKER_FLAGS_INIT "\${_gsg_ld}")
set(CMAKE_MODULE_LINKER_FLAGS_INIT "\${_gsg_ld}")

# GCC 13's own startfiles want a newer glibc; use the Stretch crt objects with
# the compiler's crtbegin/crtend, exactly like the Makefile-based ports.
set(_gsg_exe_begin "$start/Scrt1.o $start/crti.o $crtbeginS")
set(_gsg_exe_end "$start/libc_nonshared.a $crtendS $start/crtn.o")
set(_gsg_so_begin "$start/crti.o $crtbeginS")
set(_gsg_so_end "$start/libc_nonshared.a $crtendS $start/crtn.o")
foreach(_l C CXX)
    set(CMAKE_\${_l}_LINK_EXECUTABLE "<CMAKE_\${_l}_COMPILER> <FLAGS> <CMAKE_\${_l}_LINK_FLAGS> <LINK_FLAGS> \${_gsg_exe_begin} <OBJECTS> -o <TARGET> <LINK_LIBRARIES> \${_gsg_exe_end}")
    set(CMAKE_\${_l}_CREATE_SHARED_LIBRARY "<CMAKE_\${_l}_COMPILER> <CMAKE_SHARED_LIBRARY_\${_l}_FLAGS> <LANGUAGE_COMPILE_FLAGS> <LINK_FLAGS> <CMAKE_SHARED_LIBRARY_CREATE_\${_l}_FLAGS> <SONAME_FLAG><TARGET_SONAME> -o <TARGET> \${_gsg_so_begin} <OBJECTS> <LINK_LIBRARIES> \${_gsg_so_end}")
    set(CMAKE_\${_l}_CREATE_SHARED_MODULE "\${CMAKE_\${_l}_CREATE_SHARED_LIBRARY}")
endforeach()
EOF
echo "$tc/toolchain.cmake"
