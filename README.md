# Harbour for Android (ARM64)

This repository builds Harbour 3.2.0 for Android ARM64 and packages it in a DroidVim-terminal-based APK.

## Current implementation

- Pinned Harbour `v3.2.0` and DroidVim terminal source.
- Android `arm64-v8a`, min SDK 23, target SDK 34.
- Harbour command executables are packaged directly in APK `lib/arm64-v8a` and run from Android's extracted native-library directory.
- Harbour CT and GT static archives (`libhbct.a`, `libhbgt.a`) are included as ordinary APK assets.
- No whole-prefix XZ archive or runtime decompression.
- DroidVim's unrelated native payloads are pruned; its terminal PTY remains.

## Build entry points

- `.github/workflows/android.yml`: cached CI build, artifact upload and validation.
- `scripts/build-harbour.sh`: Harbour source build and staging.
- `scripts/package-droidvim-terminal.sh`: terminal integration and direct executable packaging.
- `docs/BUILD.md`: build assumptions, toolchain and cache design.
- `docs/TERMINAL.md`: runtime layout, terminal environment and device tests.
- `docs/TESTING.md`: acceptance checklist.

## Permission and runtime notes

The app requests Android's All files access special permission (`MANAGE_EXTERNAL_STORAGE`). Android 11+ requires the user to grant it separately in Settings. It does not grant root or access to other apps' private data.

The APK bundles no C compiler. `hbmk2` is available as a command, while `hbrun` runs PRG source directly. Full-screen GT behavior and actual installation on the Poco M5 remain device acceptance tests; CI validation alone does not establish those.

## Completion criteria

1. GitHub Actions builds and signs an arm64-v8a APK from pinned sources.
2. APK contains no 32-bit or x86 native libraries.
3. All required Harbour executables are directly present under APK `lib/arm64-v8a`.
4. CT and GT static libraries are present in the APK and installed to app-private storage.
5. The terminal resolves `harbour`, `hbpp`, `hbmk2`, `hbtest`, `hbi18n` and `hbrun`.
6. `hbrun hello.prg` executes a test Harbour source file.
7. Interactive full-screen GT, installation and shared-storage access are verified on device.
8. Build logs, tool versions, source revisions, hashes and test results are recorded.

Do not infer success from compilation alone.
