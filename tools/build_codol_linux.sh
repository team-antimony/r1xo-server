#!/bin/sh
# Build the 32-bit Linux r1xo server (codol_dedrun) for the Docker package.
#
# Run on Linux or in WSL (Ubuntu 24.04: gcc-multilib g++-multilib nasm make):
#     sh tools/build_codol_linux.sh
#
# Everything lands outside the Windows build's paths, so this never touches
# lib/ (PE archives) or bin/codol_dedrun.exe:
#     objects   obj/codol-linux/
#     libraries lib-native/  (32-bit ELF mbedTLS/libtomcrypt, made on demand)
#     output    obj/codol-linux-bin/codol_dedrun
set -eu
cd "$(dirname "$0")/.."

JOBS=${JOBS:-$(nproc 2>/dev/null || echo 4)}

if [ ! -f lib-native/libtomcrypt.a ] || [ ! -f lib-native/libmbedtls.a ]; then
    # test-external builds 32-bit host copies of both libraries into lib-native/.
    make GAME=codol OBJ_DIR=obj/codol-linux test-external
fi

mkdir -p obj/codol-linux-bin
# EXTERNAL= skips the link rule's order-only mbedtls/tomcrypt sub-builds, which
# write into lib/ -- the Windows build's PE archives on a shared checkout.
make -j"$JOBS" GAME=codol OBJ_DIR=obj/codol-linux LIB_DIR=lib-native BIN_DIR=obj/codol-linux-bin EXTERNAL= \
    obj/codol-linux-bin/codol_dedrun
file obj/codol-linux-bin/codol_dedrun 2>/dev/null || ls -l obj/codol-linux-bin/codol_dedrun
