#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
export HAXELIB_PATH="$ROOT/.haxelib"

ANDROID_HOME="$(printenv ANDROID_HOME || printenv ANDROID_SDK_ROOT || true)"
ANDROID_NDK_ROOT="$(printenv ANDROID_NDK_ROOT || printenv ANDROID_NDK_HOME || true)"
JAVA_HOME="$(printenv JAVA_HOME || printenv JAVA_HOME_17_X64 || true)"
[ -d "$ANDROID_HOME" ] || { echo "Android SDK is not configured." >&2; exit 1; }
[ -d "$ANDROID_NDK_ROOT" ] || { echo "Android NDK is not configured." >&2; exit 1; }
[ -d "$JAVA_HOME" ] || { echo "JDK is not configured." >&2; exit 1; }
export ANDROID_HOME ANDROID_NDK_ROOT JAVA_HOME

haxelib run lime config ANDROID_SDK "$ANDROID_HOME"
haxelib run lime config ANDROID_NDK_ROOT "$ANDROID_NDK_ROOT"
haxelib run lime config JAVA_HOME "$JAVA_HOME"
haxelib run lime config ANDROID_SETUP true

echo "Installing bundled Lime native libraries..."
LIME_SRC="$(haxelib path lime | grep -m1 '/src/$')"
LIME_ROOT="$(dirname "$(dirname "$LIME_SRC")")"
mkdir -p "$LIME_ROOT/ndll/Android" "$LIME_ROOT/ndll/Linux64"
cp -av building/lime-native/Android/. "$LIME_ROOT/ndll/Android/"
cp -av building/lime-native/Linux64/. "$LIME_ROOT/ndll/Linux64/"
test -s "$LIME_ROOT/ndll/Android/liblime-64.so"
test -s "$LIME_ROOT/ndll/Android/liblime-v7.so"
test -s "$LIME_ROOT/ndll/Linux64/lime.ndll"
test -s "$LIME_ROOT/ndll/Linux64/lime.hdll"
file "$LIME_ROOT/ndll/Android/liblime-64.so" "$LIME_ROOT/ndll/Android/liblime-v7.so"

echo "Building Android release APK..."
haxelib run lime build android -final

APK_ROOT="export/release/android"
APK="$(find "$APK_ROOT" -type f -name '*.apk' -print 2>/dev/null | sort | tail -n1)"
if [ -z "$APK" ] || [ ! -s "$APK" ]; then
  echo "Build returned without producing an APK under $APK_ROOT." >&2
  find export/release/android -maxdepth 8 -type f \( -name '*.apk' -o -name '*.aab' \) -print 2>/dev/null || true
  exit 1
fi

mkdir -p artifacts
cp "$APK" artifacts/CodenameEngine-Android.apk
unzip -t artifacts/CodenameEngine-Android.apk >/dev/null

APKSIGNER="$(find "$ANDROID_HOME/build-tools" -type f -name apksigner 2>/dev/null | sort -V | tail -n1)"
if [ -z "$APKSIGNER" ] || [ ! -x "$APKSIGNER" ]; then
  echo "Android build-tools apksigner was not found." >&2
  exit 1
fi

if ! "$APKSIGNER" verify artifacts/CodenameEngine-Android.apk >/dev/null 2>&1; then
  echo "APK is unsigned; signing it with a temporary CI debug key..."
  KEYSTORE="$RUNNER_TEMP/codenameengine-ci-debug.keystore"
  keytool -genkeypair -noprompt \
    -keystore "$KEYSTORE" \
    -storepass android -keypass android \
    -alias androiddebugkey \
    -dname "CN=Android Debug,O=Android,C=US" \
    -keyalg RSA -keysize 2048 -validity 10000
  "$APKSIGNER" sign \
    --ks "$KEYSTORE" \
    --ks-key-alias androiddebugkey \
    --ks-pass pass:android \
    --key-pass pass:android \
    artifacts/CodenameEngine-Android.apk
fi

"$APKSIGNER" verify --verbose artifacts/CodenameEngine-Android.apk
unzip -t artifacts/CodenameEngine-Android.apk >/dev/null
sha256sum artifacts/CodenameEngine-Android.apk
ls -lh artifacts/CodenameEngine-Android.apk
echo "APK verified: artifacts/CodenameEngine-Android.apk"
