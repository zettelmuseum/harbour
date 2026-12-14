# Reproducible build details

## Harbour toolchain

Harbour 3.2.0 explicitly supports `HB_PLATFORM=android`; upstream `config/android/clang.mk` includes the Linux Clang rules, while `config/android/libs.mk` removes Linux-only `rt`/ `pthread` and adds Android `log`. The build therefore uses NDK Clang and Android/Bionic, not a Linux cross-compiler and not musl.

The target ABI is AArch64. The NDK's API-qualified driver is `aarch64-linux-android23-clang` (API 23 is the app minimum). The build uses static Harbour archives (`HB_BUILD_DYN=no`) and disables Harbour shared-mode executables (`HB_BUILD_SHARED=no`). Android's C runtime and system libraries remain dynamically provided by Android; do not describe the resulting ELF files as completely self-contained.

### Build command

The canonical command is implemented in `scripts/build-harbour.sh`. Its effective upstream options are:

```sh
make -j install \
  HB_PLATFORM=android HB_COMPILER=clang HB_CPU=arm64 \
  HB_BUILD_MODE=c HB_BUILD_DYN=no HB_BUILD_CONTRIB_DYN=no \
  HB_BUILD_SHARED=no HB_BUILD_3RDEXT=no HB_BUILD_CONTRIBS=no \
  HB_BUILD_STRIP=all HB_INSTALL_PREFIX="$HARBOUR_PREFIX"
```

The script also sets optimization, Android API flags and 16 KiB maximum/common ELF page-size linker flags. If upstream Harbour changes its accepted CPU spelling or linker rules, fix the script only after checking the v3.2.0 makefiles and preserve the toolchain details here.

## Expected install tree

The Harbour install prefix is a relocatable directory containing (depending on upstream install targets):

- `bin/`: Harbour compiler, `hbmk2`, runner and built command-line utilities.
- `lib/`: static Harbour libraries used by hbmk2 to compile xBase programs.
- `include/`: Harbour C headers.
- `share/`: runtime data, language files and support resources.

The Android app must copy this tree into its private internal files directory at first launch (for example `$APPFILES/harbour`). Executables must not be run directly from APK assets or shared external storage. The terminal's `PATH` must include `$APPFILES/harbour/bin`; `HB_INSTALL_PREFIX`, `HB_LIB_INSTALL` and `HB_INC_INSTALL` must refer to the extracted prefix.

## Caching policy

CI should cache all reproducible inputs and expensive build products:

1. Gradle wrapper distributions and dependency caches.
2. Android SDK/NDK installation or the NDK archive.
3. Harbour v3.2.0 source archive (keyed by exact tag and SHA-256).
4. Harbour object files and install tree (keyed by source SHA, NDK version, API, ABI and build flags).
5. DroidVim terminal source checkout (keyed by exact commit).
6. Gradle build outputs where safe.

Never restore a native object cache across different NDK versions, target API levels, ABI, Harbour revisions or build flags. Cache keys must include those values; use a restore prefix only for downloads, not for incompatible compiled objects.

## Diagnostics

Record at least:

- Harbour tag and source commit.
- NDK revision, Clang version, Java and Gradle versions.
- `HB_PLATFORM`, `HB_COMPILER`, API, ABI and all non-default Harbour flags.
- Every executable's `file` output and ELF machine.
- `readelf -lW` LOAD segment alignment (must be at least 0x4000).
- APK ABI contents, package id, min/target SDK and SHA-256.

The first release-quality run must verify the Android ELF output rather than merely trusting that the make command exited successfully.
