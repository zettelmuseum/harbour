#!/usr/bin/env bash
set -euo pipefail

: "${ANDROID_NDK_HOME:?ANDROID_NDK_HOME must point to the installed NDK}"
: "${HARBOUR_SRC:?HARBOUR_SRC must point to Harbour v3.2.0 sources}"
: "${HARBOUR_PREFIX:?HARBOUR_PREFIX is the Android staging install prefix}"

HOST_TAG="linux-x86_64"
TOOLCHAIN="$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/$HOST_TAG/bin"
API="${ANDROID_API:-23}"
BUILD_DIR="${HARBOUR_BUILD_DIR:-$HARBOUR_SRC}"
JOBS="${HARBOUR_JOBS:-$(getconf _NPROCESSORS_ONLN)}"
if [ "$JOBS" -gt 3 ]; then JOBS=3; fi
mkdir -p "$BUILD_DIR" "$HARBOUR_PREFIX" "$RUNNER_TEMP/harbour-tool-bin"

# Expose the Android NDK tools under the compiler/binutils names expected by
# Harbour's config/android/clang.mk and config/linux/clang.mk.
WRAP="$RUNNER_TEMP/harbour-tool-bin"
# The NDK target-driver scripts resolve their sibling clang by dirname "$0".
# Do not symlink those scripts into WRAP: they would recursively invoke WRAP/clang.
printf '#!/usr/bin/env bash\nexec "%s/aarch64-linux-android%s-clang" "$@"\n' "$TOOLCHAIN" "$API" > "$WRAP/clang"
printf '#!/usr/bin/env bash\nexec "%s/aarch64-linux-android%s-clang++" "$@"\n' "$TOOLCHAIN" "$API" > "$WRAP/clang++"
chmod 0755 "$WRAP/clang" "$WRAP/clang++"
ln -sf "$TOOLCHAIN/llvm-ar" "$WRAP/ar"
ln -sf "$TOOLCHAIN/llvm-ranlib" "$WRAP/ranlib"
ln -sf "$TOOLCHAIN/llvm-strip" "$WRAP/strip"
ln -sf "$TOOLCHAIN/llvm-nm" "$WRAP/nm"
ln -sf "$TOOLCHAIN/llvm-objcopy" "$WRAP/objcopy"
export PATH="$WRAP:$TOOLCHAIN:$PATH"

cd "$HARBOUR_SRC"

# Harbour cross-builds require native host executables (harbour, hbpp and
# hbmk2) to translate Harbour sources into C and run build scripts. The
# upstream README explicitly says to build the host tools first; no install
# target is needed. This output lives under bin/linux/<compiler>/ and is
# preserved by the Harbour source/build cache.
export HB_BUILD_CONTRIBS=no
echo "Building native Harbour host core tools (without contrib)..."
make -j"$JOBS" \
  HB_BUILD_MODE=c \
  HB_BUILD_OPTIM=yes \
  HB_BUILD_DYN=no \
  HB_BUILD_CONTRIB_DYN=no \
  HB_BUILD_SHARED=no \
  HB_BUILD_3RDEXT=no \
  HB_BUILD_STRIP=all

HOST_HARBOUR="$(find "$HARBOUR_SRC/bin" -type f -name harbour -perm -111 -print -quit)"
test -n "$HOST_HARBOUR" || {
  echo "Native host Harbour compiler was not produced" >&2
  find "$HARBOUR_SRC/bin" -maxdepth 4 -type f -print | sort
  exit 1
}
HOST_BIN_DIR="$(dirname "$HOST_HARBOUR")"
for tool in harbour hbpp hbmk2; do
  test -x "$HOST_BIN_DIR/$tool" || {
    echo "Missing native host tool: $HOST_BIN_DIR/$tool" >&2
    find "$HARBOUR_SRC/bin" -maxdepth 4 -type f -print | sort
    exit 1
  }
done
export HB_HOST_BIN="$HOST_BIN_DIR"
export HB_BUILD_CONTRIBS="hbct hbgt hbrun"
echo "Harbour host tools: $HB_HOST_BIN"
file "$HB_HOST_BIN/harbour" "$HB_HOST_BIN/hbpp" "$HB_HOST_BIN/hbmk2"

# Android ARM64 cross-build. Harbour's Android config uses NDK Clang and
# Bionic libraries (log/m/dl); HB_BUILD_DYN=no keeps Harbour runtime libraries
# static. Android system libraries remain dynamically supplied by Android.
export HB_PLATFORM=android
export HB_COMPILER=clang
export HB_CPU=arm64
export HB_BUILD_MODE=c
export HB_BUILD_OPTIM=yes
export HB_BUILD_DYN=no
export HB_BUILD_CONTRIB_DYN=no
export HB_BUILD_SHARED=no
export HB_BUILD_STRIP=all
export HB_BUILD_3RDEXT=no
export HB_BUILD_CONTRIBS="hbct hbgt hbrun"
export HB_USER_CFLAGS="-O2 -fPIC -D__ANDROID_API__=$API"
export HB_USER_LDFLAGS="-Wl,-z,max-page-size=16384 -Wl,-z,common-page-size=16384"
export CC=clang
export AR=ar
export RANLIB=ranlib
export STRIP=strip

echo "Building Harbour for Android ARM64..."
make -j"$JOBS" install \
  HB_PLATFORM=android \
  HB_COMPILER=clang \
  HB_CPU=arm64 \
  HB_HOST_BIN="$HOST_BIN_DIR" \
  HB_BUILD_MODE=c \
  HB_BUILD_DYN=no \
  HB_BUILD_CONTRIB_DYN=no \
  HB_BUILD_SHARED=no \
  HB_BUILD_3RDEXT=no \
  HB_BUILD_STRIP=all \
  HB_INSTALL_PREFIX="$HARBOUR_PREFIX"

# The contrib orchestrator installs executable tools into the source
# build-tree bin/android/clang rather than HB_INSTALL_PREFIX. Stage every
# executable produced there, not only hbrun, into the app's runtime prefix.
CONTRIB_BIN_DIR="$HARBOUR_SRC/bin/android/clang"
if [ ! -d "$CONTRIB_BIN_DIR" ]; then
  echo "Android contrib output directory is missing: $CONTRIB_BIN_DIR" >&2
  find "$HARBOUR_SRC/bin" -maxdepth 5 -type f -print | sort
  exit 1
fi
mkdir -p "$HARBOUR_PREFIX/bin"
while IFS= read -r -d '' executable; do
  install -m 0755 "$executable" "$HARBOUR_PREFIX/bin/$(basename "$executable")"
done < <(find "$CONTRIB_BIN_DIR" -maxdepth 1 -type f -perm -111 -print0)
test -x "$HARBOUR_PREFIX/bin/hbrun"

# CT and GT are first-class Harbour static contrib libraries. Their hbp
# projects use -hblib; Harbour 3.2.0 names the outputs libhbct.a/libhbgt.a.
CONTRIB_LIB_DIR="$HARBOUR_SRC/lib/android/clang"
mkdir -p "$HARBOUR_PREFIX/lib"
for library in libhbct.a libhbgt.a; do
  source_library="$(find "$CONTRIB_LIB_DIR" "$HARBOUR_PREFIX/lib" -maxdepth 1 -type f -name "$library" -print -quit 2>/dev/null || true)"
  test -n "$source_library" || {
    echo "Missing required Harbour contrib library: $library" >&2
    find "$HARBOUR_SRC/lib" "$HARBOUR_PREFIX/lib" -maxdepth 4 -type f -print 2>/dev/null | sort
    exit 1
  }
  install -m 0644 "$source_library" "$HARBOUR_PREFIX/lib/$library"
done

# Reject an empty or obviously host-contaminated install.
for tool in harbour hbpp hbmk2 hbtest hbi18n hbrun; do
  test -x "$HARBOUR_PREFIX/bin/$tool" || {
    echo "Missing Harbour executable: $tool" >&2
    exit 1
  }
done
file "$HARBOUR_PREFIX"/bin/*
if find "$HARBOUR_PREFIX" -type f -perm -111 -print0 | xargs -0 -r file | grep -E 'x86-64|Intel 80386|ELF 32-bit'; then
  echo "Non-ARM64 executable found in Harbour staging tree" >&2
  exit 1
fi

file "$HARBOUR_PREFIX/bin/hbmk2" "$HARBOUR_PREFIX/bin/harbour"
find "$HARBOUR_PREFIX" -maxdepth 3 -type f -printf '%P\t%s bytes\n' | sort
