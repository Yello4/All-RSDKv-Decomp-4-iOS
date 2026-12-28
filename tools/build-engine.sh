#!/bin/bash
# build-engine.sh <Engine> : compiles one RSDK engine for iOS arm64 and pre-links it to build-engines/out/<Engine>.o
# ALLRSDK_SDK=iphonesimulator builds for the iOS Simulator (default iphoneos).
# Needs: SDL2_PREFIX (SDL2 install), DEPS_DIR (libogg/libvorbis/libtheora sources), PORT_VERSION.
set -euo pipefail
E="$1"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
B="$ROOT/build-engines/$E"
cmake -S "$ROOT/engines" -B "$B" -G "Unix Makefiles" \
    -DCMAKE_SYSTEM_NAME=iOS \
    -DCMAKE_OSX_SYSROOT="${ALLRSDK_SDK:-iphoneos}" \
    -DCMAKE_OSX_ARCHITECTURES=arm64 \
    -DCMAKE_OSX_DEPLOYMENT_TARGET="${IOS_DEPLOYMENT_TARGET:-13.0}" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY \
    -DALLRSDK_ENGINE="$E" \
    -DALLRSDK_DEPS_DIR="$DEPS_DIR" \
    -DSDL2_INCLUDE_DIR="$SDL2_PREFIX/include" \
    -DALLRSDK_OUT_DIR="$ROOT/build-engines/out" \
    -DALLRSDK_PORT_VERSION="${PORT_VERSION:-dev}"
cmake --build "$B" -j "$(sysctl -n hw.ncpu 2>/dev/null || nproc)" 2>&1 | tee "$ROOT/build-engines/$E.log" | grep -E "error|warning: .*undefined|prelink|Error" || true
test -f "$ROOT/build-engines/out/$E.o"
