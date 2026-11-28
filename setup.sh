#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
THEOS_DIR="${THEOS:-$(cd "$ROOT_DIR/../TransLyric/tools/theos" && pwd)}"
PREF_DIR="${PREFERENCES_FRAMEWORK_DIR:-$(cd "$ROOT_DIR/../TransLyric/tools/frameworks" && pwd)}"

echo "==> Checking toolchain for AMCrossfade (iOS 16.5 roothide)..."

if [ ! -f "$THEOS_DIR/makefiles/common.mk" ]; then
    echo "ERROR: Missing Theos at $THEOS_DIR"
    exit 1
fi

if [ ! -d "$THEOS_DIR/sdks/iPhoneOS16.5.sdk" ]; then
    echo "ERROR: Missing iPhoneOS16.5.sdk in $THEOS_DIR/sdks"
    exit 1
fi

if [ ! -f "$THEOS_DIR/vendor/mod/roothide/package.mk" ]; then
    echo "ERROR: Missing roothide package.mk in $THEOS_DIR/vendor/mod/roothide"
    exit 1
fi

if [ ! -f "$PREF_DIR/Preferences.framework/Preferences.tbd" ]; then
    echo "ERROR: Missing Preferences.tbd in $PREF_DIR/Preferences.framework"
    exit 1
fi

for cmd in clang make ldid dpkg dpkg-deb; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        echo "ERROR: Required command '$cmd' not found in PATH"
        exit 1
    fi
done

echo "OK: THEOS=$THEOS_DIR"
echo "OK: PREFERENCES_FRAMEWORK_DIR=$PREF_DIR"
echo "OK: Ready to build. Run: make clean package"
