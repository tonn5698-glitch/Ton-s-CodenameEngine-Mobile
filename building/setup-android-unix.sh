#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
export HAXELIB_PATH="$ROOT/.haxelib"
mkdir -p "$HAXELIB_PATH"
if [ -n "${GITHUB_ENV:-}" ]; then printf "HAXELIB_PATH=%s\n" "$HAXELIB_PATH" >> "$GITHUB_ENV"; fi

for tool in haxe haxelib git java; do
  command -v "$tool" >/dev/null 2>&1 || { echo "Missing required tool: $tool" >&2; exit 1; }
done

HAXE_VERSION="$(haxe --version)"
if [ "$(printf '%s\n' 4.3.7 "$HAXE_VERSION" | sort -V | head -n1)" != "4.3.7" ]; then
  echo "Haxe 4.3.7 or newer is required (found $HAXE_VERSION)." >&2
  exit 1
fi

ANDROID_HOME="$(printenv ANDROID_HOME || printenv ANDROID_SDK_ROOT || true)"
ANDROID_NDK_ROOT="$(printenv ANDROID_NDK_ROOT || printenv ANDROID_NDK_HOME || true)"
JAVA_HOME="$(printenv JAVA_HOME || printenv JAVA_HOME_17_X64 || true)"
if [ -z "$ANDROID_HOME" ] || [ ! -d "$ANDROID_HOME" ]; then
  echo "ANDROID_HOME or ANDROID_SDK_ROOT must point to an installed Android SDK." >&2
  exit 1
fi

if [ -z "$ANDROID_NDK_ROOT" ]; then
  ANDROID_NDK_ROOT="$(find "$ANDROID_HOME/ndk" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort -V | tail -n1)"
fi
if [ -z "$ANDROID_NDK_ROOT" ] || [ ! -d "$ANDROID_NDK_ROOT" ]; then
  echo "Android NDK was not found. Install NDK r27c or newer and set ANDROID_NDK_ROOT." >&2
  exit 1
fi
if [ -z "$JAVA_HOME" ] || [ ! -d "$JAVA_HOME" ]; then
  echo "JAVA_HOME must point to JDK 17." >&2
  exit 1
fi

export ANDROID_HOME ANDROID_NDK_ROOT JAVA_HOME
echo "Haxe: $HAXE_VERSION"
echo "Haxelib repository: $HAXELIB_PATH"
echo "Android SDK: $ANDROID_HOME"
echo "Android NDK: $ANDROID_NDK_ROOT"
echo "Java: $JAVA_HOME"

haxe -cp commandline -D analyzer-optimize --run Main setup -si --lib=building/libs-mobile.xml

# Reassert the stock versions after the complete dependency graph has been
# installed. Transitive installs can otherwise leave a different library active.
haxelib set lime 8.1.2
haxelib set openfl 9.3.3
haxelib set flixel 5.6.1
haxelib set flixel-addons 3.2.2
haxelib set flixel-tools 1.5.1
haxelib set hxcpp git

verify_path() {
  library="$1"
  expected="$2"
  resolved="$(haxelib path "$library" | grep -F "$expected" || true)"
  if [ -z "$resolved" ]; then
    echo "Wrong or missing active Haxelib: $library (expected $expected)" >&2
    haxelib list
    exit 1
  fi
}
verify_path lime "$HAXELIB_PATH/lime/8,1,2/src/"
verify_path openfl "$HAXELIB_PATH/openfl/9,3,3/src/"
verify_path flixel "$HAXELIB_PATH/flixel/5,6,1/"
verify_path flixel-addons "$HAXELIB_PATH/flixel-addons/3,2,2/"
verify_path flixel-tools "$HAXELIB_PATH/flixel-tools/1,5,1/"
verify_path hxcpp "$HAXELIB_PATH/hxcpp/git"

haxelib run lime config ANDROID_SDK "$ANDROID_HOME"
haxelib run lime config ANDROID_NDK_ROOT "$ANDROID_NDK_ROOT"
haxelib run lime config JAVA_HOME "$JAVA_HOME"
haxelib run lime config ANDROID_SETUP true
echo "Android dependencies installed and active versions verified."
