# Validation plan

## Build-time checks

- [ ] Harbour source is exactly tag `v3.2.0`.
- [ ] Native build completes using Android NDK Clang for `aarch64`.
- [ ] Every executable in the install tree is ELF64, little-endian, AArch64.
- [ ] No x86, x86-64 or 32-bit ARM executable/library is packaged.
- [ ] No Harbour shared library is required at runtime when static build mode is selected.
- [ ] ELF LOAD segment alignment is 16 KiB or greater.
- [ ] APK is arm64-v8a only, installs on Android 14 and launches.
- [ ] APK metadata reports the expected minSdk/targetSdk and package id.

## Runtime checks (physical Android ARM64 device)

- [ ] First-launch Harbour extraction completes and is repeatable after process restart.
- [ ] Extracted Harbour executables have executable permission.
- [ ] `harbour`, `hbmk2` and every shipped command resolve from the shell PATH.
- [ ] `hbmk2 -version` reports Harbour 3.2.0.
- [ ] A minimal `.prg` compiles and its generated executable runs.
- [ ] A Harbour application using RDD/DBF and file I/O works from shared storage.
- [ ] Terminal supports interactive input, Ctrl-C, colors, cursor movement and full-screen text UI.
- [ ] Android all-files access screen opens and the app detects the granted state after returning.
- [ ] Files under Download and Documents can be listed, read, created and modified.
- [ ] App still starts with permission denied and explains the limitation rather than crashing.

## Artifact evidence

For every successful release workflow, attach:

- APK
- Harbour install archive
- build metadata (versions, source commits, flags)
- executable/ELF report
- test logs and SHA-256 checksums

A green C compilation job is not sufficient evidence for a working Android terminal application. Mark a test as passed only when the corresponding evidence exists.
