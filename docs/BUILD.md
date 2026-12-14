# Build and toolchain

## Pinned inputs

- Harbour: `harbour/core`, tag `v3.2.0`, commit `a7e5dd2b8c6b53d44c69b351f5fddf9c87854ada`.
- Android terminal: `bilbodabbinz361/droidvim`, commit `b33760e123edf0472a1785b7140bda8c9c77c0b4`.
- ABI: `arm64-v8a`; Android min SDK 23; target/compile SDK 34.
- NDK: `26.3.11579264`; NDK Clang target driver `aarch64-linux-android23-clang`.
- Java 17; Gradle 8.2; upstream Android Gradle Plugin 8.1.4.

## Harbour build

The upstream v3.2.0 tree explicitly provides `config/android/clang.mk` and `config/android/libs.mk`. The Android configuration reuses Linux Clang rules and removes Linux-only system libraries while adding Android `log`. The build is therefore NDK Clang + Bionic, not a Linux/musl cross-build.

Canonical script: `scripts/build-harbour.sh`.

Effective build configuration:

```sh
HB_PLATFORM=android
HB_COMPILER=clang
HB_CPU=arm64
HB_BUILD_MODE=c
HB_BUILD_OPTIM=yes
HB_BUILD_DYN=no
HB_BUILD_SHARED=no
HB_BUILD_3RDEXT=no
HB_BUILD_STRIP=all
HB_INSTALL_PREFIX="$HARBOUR_PREFIX"
```

The Harbour top-level Makefile includes the core utilities and contrib utility tree for a normal full build. Do not claim that optional third-party extensions are built: `HB_BUILD_3RDEXT=no` deliberately excludes those. The global Makefile does not define `HB_BUILD_CONTRIBS`, but `contrib/make.hb` reads it as a project filter. It is intentionally left unset here so the full contrib project list is built.

The produced Harbour archives and command binaries are statically built where supported by Harbour's make configuration. Android Bionic and platform libraries remain runtime dependencies. “Static” does not mean a freestanding ELF with no Android system-library dependency.

The linker receives 16 KiB maximum/common page-size flags. The workflow must inspect each executable's ELF header and LOAD segment alignment, not merely trust the compiler exit status.

## Build and cache layout

Workflow: `.github/workflows/android.yml`.

Cached inputs/products:
1. Android API 34 platform and build-tools 34.0.0.
2. NDK 26.3.11579264.
3. Harbour v3.2.0 source archive.
4. Harbour object/library/install outputs, keyed by ABI, API, NDK, source commit and build mode.
5. Pinned DroidVim checkout.
6. Gradle dependency and project build caches.

Never reuse native object files across a different NDK, API, ABI, Harbour commit or compiler flags. Source-download caches may be broader than object caches; compiled caches may not.

## Diagnostics and outputs

The workflow uploads the APK plus metadata, APK listing, badging and SHA-256. A successful build must additionally verify:
- `hbmk2`, `harbour` and `hbrun` exist and are executable; all executable contrib tools (including `hbrun`) are staged into the runtime prefix because Harbour's contrib orchestrator writes them to `bin/android/clang` in the source build tree.
- Every ELF executable is AArch64 and has 16 KiB-compatible LOAD alignment.
- The APK contains only `arm64-v8a` native libraries.
- Package id is `de.harbour.android`, min SDK 23 and target SDK 34.

The first Actions run is not an acceptance test unless it produces a job, a build log and an APK artifact. Keep failed-run diagnostics; never mark the APK complete based on repository commits alone.
