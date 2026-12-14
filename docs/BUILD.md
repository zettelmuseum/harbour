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

Before cross-compiling, the script builds the native host `harbour`, `hbpp` and `hbmk2` tools with `HB_BUILD_PARTS=compiler`; this avoids compiling the entire contrib tree for the host. The Android pass builds the complete core utility set and selects the only executable contrib program in the pinned project list, `hbrun`, plus its static dependencies. NDK target-driver wrappers are invoked by absolute path so their sibling-compiler lookup cannot recurse through the PATH shim. Parallel compilation is capped at three jobs by default (`HARBOUR_JOBS` can lower the cap for constrained runners).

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
HB_BUILD_CONTRIBS=hbrun
HB_BUILD_STRIP=all
HB_INSTALL_PREFIX="$HARBOUR_PREFIX"
```

The Harbour top-level Makefile builds the complete core utility set. The contrib tree contains one additional executable program in the pinned project list, `hbrun`; `HB_BUILD_CONTRIBS=hbrun` selects that program and lets the upstream dependency resolver build its required contrib libraries without compiling every unrelated contrib library. `HB_BUILD_3RDEXT=no` excludes optional third-party extensions.

The produced Harbour archives and command binaries are statically built where supported by Harbour's make configuration. Android Bionic and platform libraries remain runtime dependencies. “Static” does not mean a freestanding ELF with no Android system-library dependency.

The Harbour linker and DroidVim terminal JNI linker receive 16 KiB maximum/common page-size flags. The workflow inspects each Harbour executable and each APK native shared library's ELF LOAD segment alignment, not merely trust the compiler exit status.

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
- `harbour`, `hbpp`, `hbmk2`, `hbtest`, `hbi18n` and `hbrun` exist and are executable; `hbrun` is staged from the contrib build tree into the runtime prefix.
- Every ELF executable is AArch64 and has 16 KiB-compatible LOAD alignment.
- The APK contains only `arm64-v8a` native libraries.
- Package id is `de.harbour.android`, min SDK 23 and target SDK 34.

The first Actions run is not an acceptance test unless it produces a job, a build log and an APK artifact. Keep failed-run diagnostics; never mark the APK complete based on repository commits alone.
