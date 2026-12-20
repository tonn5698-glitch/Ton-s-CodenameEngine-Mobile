#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
export HAXELIB_PATH="$ROOT/.haxelib"
mkdir -p "$HAXELIB_PATH"
if [ -n "${GITHUB_ENV:-}" ]; then printf "HAXELIB_PATH=%s\n" "$HAXELIB_PATH" >> "$GITHUB_ENV"; fi
haxe -cp commandline -D analyzer-optimize --run Main setup "$@"
