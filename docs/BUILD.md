# Build and toolchain

## Pinned inputs

- Harbour: `harbour/core`, tag `v3.2.0`, commit `a7e5dd2b8c6b53d44c69b351f5fddf9c87854ada`.
- Android terminal: `bilbodabbinz361/droidvim`, commit `b33760e123edf0472a1785b7140bda8c9c77c0b4`.
- ABI: `arm64-v8a`; Android min SDK 23; target/compile SDK 34.
- NDK: `26.3.11579264`; NDK Clang target driver `aarch64-linux-android23-clang`.
- Java 17; Gradle 8.2; upstream Android Gradle Plugin 8.1.4.

## Harbour build

The upstream v3.2.0 tree provides `config/android/clang.mk` and `config/android/libs.mk`. The Android configuration uses NDK Clang and Android Bionic. Harbour runtime libraries and command-line tools are built without Harbour shared-library dependencies where supported; Android system libraries remain platform dependencies. This is not a freestanding Linux/musl build.

Canonical script: `scripts/build-harbour.sh`.

The build first creates native host `harbour`, `hbpp` and `hbmk2` tools, then cross-builds the Android ARM64 core. The contrib selector is a space-separated project filter, verified against upstream `contrib/make.hb`. The Android build selects `hbct hbgt hbrun`:
- `hbct` produces the CT static library `libhbct.a`.
- `hbgt` produces the GT static library `libhbgt.a`.
- `hbrun` supplies the standalone PRG runner.

The two static archives are staged under `out/harbour/lib`; the Harbour executable tools are staged under `out/harbour/bin`. The NDK target-driver wrappers are invoked by absolute path so their sibling-compiler lookup cannot recurse through the PATH shim. Parallel compilation is capped at three jobs by default.

Effective Android build configuration:

```sh
HB_PLATFORM=android
HB_COMPILER=clang
HB_CPU=arm64
HB_BUILD_MODE=c
HB_BUILD_OPTIM=yes
HB_BUILD_DYN=no
HB_BUILD_SHARED=no
HB_BUILD_3RDEXT=no
HB_BUILD_CONTRIBS="hbct hbgt hbrun"
HB_BUILD_STRIP=all
HB_INSTALL_PREFIX="$HARBOUR_PREFIX"
```

The Harbour linker and DroidVim terminal JNI linker receive 16 KiB maximum/common page-size flags. CI inspects the ELF type, architecture and LOAD alignment of each Harbour executable and every APK native entry.

## APK runtime layout

Harbour command executables are copied as ELF files into `term/src/main/jniLibs/arm64-v8a/` using Android's native-library filename convention:
- `libharbour.so`, `libhbpp.so`, `libhbmk2.so`, `libhbtest.so`, `libhbi18n.so`, `libhbrun.so`.

These files are executable PIE binaries, not shared libraries. With `extractNativeLibs=true`, Package Manager extracts them directly into `ApplicationInfo.nativeLibraryDir`. Tiny shell launchers in app-private `files/bin` dispatch to those exact files; no Harbour executable is copied or unpacked at runtime.

The CT/GT static archives are ordinary APK assets, not ELF entries. The app copies them to `files/harbour/lib` for later compiler/library use. There is no `harbour.tar.xz`, XZ decompression, or whole-prefix installer.

## Build and cache layout

Workflow: `.github/workflows/android.yml`.

Cached inputs/products:
1. Android API 34 platform and build-tools 34.0.0.
2. NDK 26.3.11579264.
3. Harbour v3.2.0 source archive.
4. Harbour object/library/install outputs, keyed by ABI, API, NDK, source commit and build mode.
5. Pinned DroidVim checkout.
6. Gradle dependency, configuration-cache and terminal module build outputs.

The Android workflow deliberately does not rebuild Harbour when the cached
Harbour install tree is present. The terminal build cache is saved immediately
after Gradle finishes, before APK validation, so a validation failure cannot
discard a successful and expensive terminal build. The cache includes the
Gradle configuration cache and the `.gradle` state of the pinned terminal
checkout. Documentation-only pushes do not start an Android APK build.

The terminal build pins Android Build Tools 34.0.0 explicitly. This avoids
AGP's older default Build Tools download on a fresh runner. Gradle uses its
configuration cache, local build cache and parallel task execution.

Only ELF files from Harbour's bin directory are staged as APK native-library
entries. Non-ELF Harbour modules/data are packaged under
`assets/harbour/lib` and copied to the app-private Harbour library directory;
they must never be treated as Android shared libraries or passed to readelf.

Compiled cache keys must change whenever the source commit, NDK, API, ABI, or native compiler flags change.

## Diagnostics and outputs

A successful run uploads the APK, badging, archive listing, native ELF reports, SHA-256 and build metadata. Acceptance checks include:
- All expected Harbour command tools exist and are executable.
- CT and GT static archives are present.
- The APK contains only `arm64-v8a` native entries and all six required Harbour executables directly under `lib/arm64-v8a`.
- Every native entry is AArch64 PIE with 16 KiB-compatible LOAD alignment.
- `apksigner verify` succeeds.
- Package id is `de.harbour.android`, min SDK 23 and target SDK 34.

A CI artifact is not an on-device test. Interactive GT behavior and installation on the Poco M5 still require device verification.
