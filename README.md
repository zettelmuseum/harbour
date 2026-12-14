# Harbour for Android (ARM64)

This repository builds Harbour 3.2.0 as a native Android ARM64 toolchain and packages it in a DroidVim-terminal-based APK.

## Status

The repository starts with the reproducible build definition and technical design. The first successful GitHub Actions run is the acceptance gate: do not call the APK complete until that run has produced an installable APK and the runtime checks below pass.

## Fixed upstream inputs

- Harbour source: [harbour/core](https://github.com/harbour/core), tag `v3.2.0`, commit `a7e5dd2b8c6b53d44c69b351f5fddf9c87854ada`.
- Terminal source: [bilbodabbinz361/droidvim](https://github.com/bilbodabbinz361/droidvim), commit `b33760e123edf0472a1785b7140bda8c9c77c0b4` (DroidVim terminal code; no Vim UI is required).
- Android ABI: `arm64-v8a` only.
- Android target SDK: 34; minimum SDK: 23.
- Native Harbour build: Android NDK Clang, static Harbour libraries and static Harbour command-line executables where supported by upstream build options. Android system libraries (Bionic/log) remain platform dependencies; "static" does not mean a freestanding Linux/musl executable.

## Build entry points

- `.github/workflows/android.yml`: cached CI build, artifact upload and validation.
- `scripts/build-harbour.sh`: Harbour source build and staging.
- `docs/BUILD.md`: exact build assumptions, commands, cache keys and troubleshooting.
- `docs/TERMINAL.md`: DroidVim terminal integration and Android storage permissions.
- `docs/TESTING.md`: binary/runtime acceptance checklist.

## Important runtime design

Harbour executables must live in the app-private executable directory, not in shared storage. Android does not permit reliable execution from arbitrary shared-storage paths. The terminal environment must prepend the Harbour `bin` directory to `PATH`, set `HB_INSTALL_PREFIX`/Harbour include and library paths consistently, and retain the terminal's own `HOME`, `TMPDIR`, `TERM` and `TERMINFO`.

The app requests Android's "All files access" special permission (`MANAGE_EXTERNAL_STORAGE`). Android 11+ requires the user to grant this separately in Settings; declaring the permission alone does not grant it. SAF remains the fallback for locations that Android does not expose as ordinary filesystem paths.

## Completion criteria

1. GitHub Actions builds an arm64-v8a APK from pinned sources.
2. APK contains no 32-bit or x86 native libraries.
3. Harbour runtime libraries and every built Harbour executable are staged and executable.
4. In the interactive DroidVim terminal, `hbmk2`, `harbour`, `hbformat`, `hbrun` and the other shipped Harbour commands resolve through `PATH` (commands absent from the upstream build are documented rather than fabricated).
5. `hbmk2 hello.prg` compiles a test program and that program runs inside the terminal.
6. Interactive full-screen/text UI test verifies terminal input, resize, colors and cursor handling.
7. User can grant all-files access from the app and read/write files under shared storage.
8. Build logs, tool versions, source revisions, output hashes and test results are recorded as workflow artifacts.

Do not infer success from compilation alone: an Android executable may link but still fail at runtime because of ABI, linker, terminal or filesystem assumptions.
