#!/usr/bin/env bash
set -euo pipefail
APP="${1:?usage: prune-terminal-payloads.sh <droidvim-root>}"
GRADLE="$APP/term/build.gradle"
# The package script has already placed the six Harbour executables in main/jniLibs.
# Remove all upstream optional command payloads, retaining only those six files.
for dir in term-bash cmd-tools zip unzip proot terminal; do
  rm -rf "$APP/term/src/$dir/jniLibs"
done
# Remove stale native payloads from other modules; their JNI libraries are built
# from source by the NDK and do not live in jniLibs.
find "$APP/libtermexec" -type d -name jniLibs -prune -exec rm -rf {} +
find "$APP/emulatorview" -type d -name jniLibs -prune -exec rm -rf {} +
NATIVE="$APP/term/src/main/jniLibs/arm64-v8a"
test -d "$NATIVE"
for lib in libharbour.so libhbpp.so libhbmk2.so libhbtest.so libhbi18n.so libhbrun.so; do
  test -s "$NATIVE/$lib"
done
count="$(find "$NATIVE" -maxdepth 1 -type f -name '*.so' | wc -l)"
test "$count" -eq 6
if grep -Eq 'jniLibs.srcDirs' "$GRADLE"; then
  echo 'DroidVim optional native source sets remain enabled' >&2
  exit 1
fi
echo 'Removed unrelated DroidVim native payloads; retained six Harbour ELF executables.'
