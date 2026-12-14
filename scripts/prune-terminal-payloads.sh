#!/usr/bin/env bash
set -euo pipefail
APP="${1:?usage: prune-terminal-payloads.sh <droidvim-root>}"
GRADLE="$APP/term/build.gradle"
# These source-set entries inject unrelated Bash, BusyBox, Proot, zip/unzip
# and command-tool payloads into the terminal flavor.
perl -0pi -e 's/^\s*jniLibs\.srcDirs \+= .*\n//mg' "$GRADLE"
rm -rf \
  "$APP/term/src/main/jniLibs" \
  "$APP/term/src/term-bash/jniLibs" \
  "$APP/term/src/cmd-tools/jniLibs" \
  "$APP/term/src/zip/jniLibs" \
  "$APP/term/src/unzip/jniLibs" \
  "$APP/term/src/proot/jniLibs" \
  "$APP/term/src/terminal/jniLibs"
if grep -q 'jniLibs.srcDirs' "$GRADLE"; then
  echo 'DroidVim native payload source remains enabled' >&2
  exit 1
fi
# The terminal PTY library is built from term/src/main/jni by externalNativeBuild.
test -f "$APP/term/src/main/jni/Android.mk"
echo 'Pruned DroidVim native payloads; retained PTY native build.'
