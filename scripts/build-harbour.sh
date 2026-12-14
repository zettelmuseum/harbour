#!/usr/bin/env bash
set -euo pipefail

: "${ANDROID_NDK_HOME:?ANDROID_NDK_HOME must point to the installed NDK}"
: "${HARBOUR_SRC:?HARBOUR_SRC must point to Harbour v3.2.0 sources}"
: "${HARBOUR_PREFIX:?HARBOUR_PREFIX is the staging install prefix}"

HOST_TAG="linux-x86_64"
TOOLCHAIN="$ANDROID_NDK_HOME/toolchains/llvm/prebuilt/$HOST_TAG/bin"
API="${ANDROID_API:-23}"
BUILD_DIR="${HARBOUR_BUILD_DIR:-$RUNNER_TEMP/harbour-build}"
mkdir -p "$BUILD_DIR" "$HARBOUR_PREFIX" "$RUNNER_TEMP/harbour-tool-bin"

# NDK's API-qualified Clang drivers are exposed under the compiler names
# expected by Harbour's config/linux/clang.mk. LLVM binutils are target-neutral.
WRAP="$RUNNER_TEMP/harbour-tool-bin"
ln -sf "$TOOLCHAIN/aarch64-linux-android$API-clang" "$WRAP/clang"
ln -sf "$TOOLCHAIN/aarch64-linux-android$API-clang++" "$WRAP/clang++"
ln -sf "$TOOLCHAIN/llvm-ar" "$WRAP/ar"
ln -sf "$TOOLCHAIN/llvm-ranlib" "$WRAP/ranlib"
ln -sf "$TOOLCHAIN/llvm-strip" "$WRAP/strip"
ln -sf "$TOOLCHAIN/llvm-nm" "$WRAP/nm"
ln -sf "$TOOLCHAIN/llvm-objcopy" "$WRAP/objcopy"
export PATH="$WRAP:$TOOLCHAIN:$PATH"

# Keep target flags explicit. Android's config/android files intentionally
# reuse the Linux Clang rules and add Android-specific system libraries.
export HB_PLATFORM=android
export HB_COMPILER=clang
export HB_BUILD_MODE=c
export HB_BUILD_OPTIM=yes
export HB_BUILD_DYN=no
export HB_BUILD_CONTRIB_DYN=no
export HB_BUILD_SHARED=no
export HB_BUILD_STRIP=all
export HB_BUILD_3RDEXT=no
export HB_BUILD_CONTRIBS=no
export HB_USER_CFLAGS="-O2 -fPIC -D__ANDROID_API__=$API"
export HB_USER_LDFLAGS="-Wl,-z,max-page-size=16384 -Wl,-z,common-page-size=16384"
export CC=clang
export AR=llvm-ar
export RANLIB=llvm-ranlib
export STRIP=llvm-strip

cd "$HARBOUR_SRC"
make -j"$(getconf _NPROCESSORS_ONLN)" install \
  HB_PLATFORM=android \
  HB_COMPILER=clang \
  HB_CPU=arm64 \
  HB_BUILD_MODE=c \
  HB_BUILD_DYN=no \
  HB_BUILD_CONTRIB_DYN=no \
  HB_BUILD_SHARED=no \
  HB_BUILD_3RDEXT=no \
  HB_BUILD_CONTRIBS=no \
  HB_BUILD_STRIP=all \
  HB_INSTALL_PREFIX="$HARBOUR_PREFIX"

# Reject an empty or obviously host-contaminated install.
test -x "$HARBOUR_PREFIX/bin/hbmk2"
test -x "$HARBOUR_PREFIX/bin/harbour"
if find "$HARBOUR_PREFIX" -type f -perm -111 -print0 | xargs -0 -r file | grep -E 'x86-64|Intel 80386|ELF 32-bit'; then
  echo "Non-ARM64 executable found in Harbour staging tree" >&2
  exit 1
fi

"$HARBOUR_PREFIX/bin/hbmk2" -version || true
find "$HARBOUR_PREFIX" -maxdepth 3 -type f -printf '%P\t%s bytes\n' | sort
