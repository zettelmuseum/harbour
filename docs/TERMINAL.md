# Terminal integration and storage

## Terminal implementation

The app reuses the DroidVim terminal module at pinned commit `b33760e123edf0472a1785b7140bda8c9c77c0b4`, retaining its PTY, native `:libtermexec`, EmulatorView renderer, terminal input, keyboard, colors, cursor and session support. Only the `terminal` product flavor is built; Vim UI/runtime are not part of this Harbour app. The inherited first-run Vim/runtime bootstrap is bypassed for the Harbour terminal flavor: it otherwise expects bundled Bash/BusyBox payloads and can stall the permission handoff. The terminal starts its shell directly and proceeds to the all-files permission check.

The packaging script is `scripts/package-droidvim-terminal.sh`; `scripts/prune-terminal-payloads.sh` removes DroidVim's unrelated Bash, BusyBox, Proot, ZIP/UnZIP and command-tool native payloads. Both the app and PTY dependency are constrained to `arm64-v8a`.

## Harbour executables and libraries

The Harbour ELF executables are packaged directly as native-library entries under APK `lib/arm64-v8a`:
- `libharbour.so`
- `libhbpp.so`
- `libhbmk2.so`
- `libhbtest.so`
- `libhbi18n.so`
- `libhbrun.so`

Despite the `.so` suffix required by Android packaging, these are executable PIE programs, not JNI shared libraries. Android extracts them into the app's `nativeLibraryDir`; wrapper scripts under `$APPFILES/bin` execute them from that location. Harbour ELF files are not copied to app-private storage.

The CT and GT libraries are static archives `libhbct.a` and `libhbgt.a`. They are included as ordinary APK assets and copied on first terminal-service startup to `$APPFILES/harbour/lib`. No XZ archive or runtime decompressor is used. The inherited DroidVim terminal settings/runtime installer still references Apache Commons Compress and XZ Java classes, so those small Java dependencies remain in the DEX. They are unrelated to the Harbour payload: no XZ archive is shipped, and no such libraries are placed in APK `lib/arm64-v8a`.

The terminal exports:
- `PATH=$APPFILES/bin:$APPFILES/usr/bin:$PATH`
- `APPLIB=$APPLIB` (Android nativeLibraryDir)
- `HB_INSTALL_PREFIX=$APPFILES/harbour`
- `HB_INSTALL_BIN=$APPFILES/bin`
- `HB_INSTALL_LIB=$APPFILES/harbour/lib`

The lightweight APK includes no C compiler. `hbmk2` is callable, but compiling/linking arbitrary PRG projects that need an external C toolchain is not promised by this package.

## All-files access

The launcher permission gate checks `Environment.isExternalStorageManager()` and opens Android Settings for the app on Android 11+. This special permission must be granted separately. If declined, the terminal still opens but shared-storage access may be restricted. All-files access does not grant root or access to other apps' private directories, protected Android data, or every document-provider virtual path. Use SAF for provider-only locations.

## Manual terminal smoke test

After installing the APK and granting all-files access:

```sh
printf 'terminal-ok\\n'
echo "$PATH"
command -v harbour
command -v hbpp
command -v hbmk2
command -v hbtest
command -v hbi18n
command -v hbrun
ls -l "$APPLIB"/libharbour.so "$APPLIB"/libhbpp.so "$APPLIB"/libhbmk2.so "$APPLIB"/libhbtest.so "$APPLIB"/libhbi18n.so "$APPLIB"/libhbrun.so
ls -l "$HB_INSTALL_LIB"/libhbct.a "$HB_INSTALL_LIB"/libhbgt.a
hbmk2 -version
harbour -version
```

Then run a Harbour source file directly through `hbrun`:

```sh
cat > hello.prg <<'EOF'
PROCEDURE Main()
   ? "Hello from Harbour on Android ARM64"
RETURN
EOF
hbrun hello.prg
```

A successful shell command is not proof of the full console text interface. Also test a full-screen GT application: arrow keys, Enter, Ctrl-C, resize/orientation, colors and cursor positioning.
