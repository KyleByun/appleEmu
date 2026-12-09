#!/bin/sh
# Build the AppleWin core and the Godot GDExtension that wraps it.
#
# The AppleWin 1.32.1.0 core is the audetto cross-platform tree, which keeps
# the emulation sources identical to upstream AppleWin.  godot-cpp is shipped
# prebuilt for macOS x86_64; its wrapped.hpp carries the thread_local workaround
# required by macOS/Clang (godot-cpp issue #1892).
set -e

HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/.." && pwd)
CORE="$HERE/applewin"
GODOT_CPP="$HERE/thirdparty/godot-cpp"
BUILD="$CORE/build-godot"
OUT="$ROOT/addons/applewin_core/bin"

CMAKE=${CMAKE:-cmake}
if ! command -v "$CMAKE" >/dev/null 2>&1; then
    # pip --user installs cmake here on machines without Homebrew
    CMAKE="$HOME/Library/Python/3.9/bin/cmake"
fi

CXX=${CXX:-clang++}

# TARGET=debug (default) or release: chooses the godot-cpp library and output name
TARGET=${TARGET:-debug}
if [ "$TARGET" = "release" ]; then
    GODOT_CPP_LIB="libgodot-cpp.macos.template_release.x86_64.a"
    OUT_NAME="libapplewin_gdext.release.dylib"
else
    GODOT_CPP_LIB="libgodot-cpp.macos.template_debug.x86_64.a"
    OUT_NAME="libapplewin_gdext.dylib"
fi

echo "== configure AppleWin core =="
"$CMAKE" -S "$CORE" -B "$BUILD" \
    -DCMAKE_BUILD_TYPE=Release \
    -DENABLE_NETWORKING=OFF \
    -DBUILD_LIBRETRO=ON \
    -DBUILD_APPLEN=OFF \
    -DBUILD_QAPPLE=OFF \
    -DBUILD_SA2=OFF >/dev/null

echo "== build AppleWin core =="
"$CMAKE" --build "$BUILD" --target appleii common2 apple2roms -j8

echo "== build Godot extension =="
mkdir -p "$OUT"
"$CXX" -std=c++17 -O2 -fPIC -dynamiclib -undefined dynamic_lookup \
    -I "$GODOT_CPP/include" \
    -I "$GODOT_CPP/gen/include" \
    -I "$GODOT_CPP/gdextension" \
    -I "$CORE" \
    -I "$CORE/source" \
    -I "$BUILD" \
    -I "$BUILD/resource" \
    -I "$BUILD/source/frontends/common2" \
    -I "$BUILD/source" \
    -I "$CORE/source/linux/libwindows" \
    "$HERE/src/awgdext.cpp" \
    -o "$OUT/$OUT_NAME" \
    "$GODOT_CPP/bin/$GODOT_CPP_LIB" \
    "$BUILD/source/frontends/common2/libcommon2.a" \
    "$BUILD/source/libappleii.a" \
    "$BUILD/resource/libapple2roms.a" \
    "$BUILD/libyaml/libyaml.a" \
    "$BUILD/minizip/libminizip.a" \
    "$BUILD/spng/libspng.a" \
    "$BUILD/zlib/libzlib2.a" \
    "$BUILD/source/linux/libwindows/libwindows.a" \
    -lz

echo "Built $OUT/$OUT_NAME"
