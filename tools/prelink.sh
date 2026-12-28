#!/bin/sh
# prelink.sh <object list file> <entry symbol, e.g. _AllRSDK_Engine_RSDKv3> <output .o> <iOS deployment target>
# (several entry symbols may be given comma-separated, e.g. _MTC_LinkModLogic,_MTC_modInfo)
#
# Merges every object of one engine into ONE relocatable object (ld -r) and keeps only the entry symbol global.
# All other globals of the engine become local (static) symbols, so the next engine linked into the same app can
# define the same names (Engine, LoadFile, ...) without clashing. Undefined references (SDL2, ogg/vorbis/theora,
# libc++, UIKit, AllRSDK_* in the app) stay undefined and are resolved once by the app's final link.
set -eu
LIST="$1"; ENTRY="$2"; OUT="$3"; MINOS="${4:-13.0}"
# ALLRSDK_SDK=iphonesimulator builds for the iOS Simulator (default: iphoneos, the device)
SDK="${ALLRSDK_SDK:-iphoneos}"
if [ "$SDK" = "iphonesimulator" ]; then PLATFORM=ios-simulator; else PLATFORM=ios; fi
SDKVER=$(xcrun --sdk "$SDK" --show-sdk-version)
EXP="$OUT.exports"
echo "$ENTRY" | tr ',' '\n' > "$EXP"
WANT=$(sort "$EXP" | tr '\n' ' ')

xcrun -sdk "$SDK" ld -r -arch arm64 -platform_version "$PLATFORM" "$MINOS" "$SDKVER" \
    -exported_symbols_list "$EXP" -filelist "$LIST" -o "$OUT.tmp.o"

# Belt and braces: if this linker left other globals defined, make them static with nmedit.
EXTRA=$(xcrun nm -gU "$OUT.tmp.o" | awk '{print $NF}' | grep -vxF -f "$EXP" || true)
if [ -n "$EXTRA" ]; then
    echo "prelink: ld -r kept $(echo "$EXTRA" | wc -l | tr -d ' ') extra globals, localizing them with nmedit"
    xcrun nmedit -s "$EXP" "$OUT.tmp.o"
fi
mv "$OUT.tmp.o" "$OUT"

GLOBALS=$(xcrun nm -gU "$OUT" | awk '{print $NF}' | sort | tr '\n' ' ')
echo "prelink: $OUT exports: $GLOBALS"
if [ "$GLOBALS" != "$WANT" ]; then
    echo "error: $OUT must export only $ENTRY" >&2
    exit 1
fi
# what the app has to provide
xcrun nm -u "$OUT" | sort -u > "$OUT.undefined.txt"
echo "prelink: $(wc -l < "$OUT.undefined.txt" | tr -d ' ') undefined symbols (see $OUT.undefined.txt)"
grep "AllRSDK_" "$OUT.undefined.txt" || true
ls -la "$OUT"
