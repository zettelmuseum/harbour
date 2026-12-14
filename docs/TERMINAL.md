# Terminal integration and storage

## Terminal implementation

The app reuses the DroidVim terminal module at pinned commit `b33760e123edf0472a1785b7140bda8c9c77c0b4`, retaining its PTY, native `:libtermexec`, EmulatorView renderer, terminal input, keyboard, colors, cursor and session support. Only the `terminal` product flavor is built; Vim UI/runtime are not part of this Harbour app.

The packaging script is `scripts/package-droidvim-terminal.sh`; `scripts/prune-terminal-payloads.sh` removes DroidVim's unrelated native payloads before Gradle packaging. This removes Bash, BusyBox, Proot, ZIP/UnZIP, command utilities and extra app helpers from `lib/`. The terminal PTY JNI library is built separately from `term/src/main/jni`.

## Harbour runtime

The Harbour install tree is packed into `term/src/main/assets/harbour.tar.xz` and extracted on first service startup to app-private storage:

`$APPFILES/harbour/`

Executables must run from app-private internal storage. Do not execute Harbour binaries directly from APK assets or shared external storage.

The terminal environment prepends `$APPFILES/harbour/bin` to `PATH` and exports:

- `HB_INSTALL_PREFIX=$APPFILES/harbour`
- `HB_INSTALL_BIN=$APPFILES/harbour/bin`
- `HB_INSTALL_LIB=$APPFILES/harbour/lib`
- `HB_INSTALL_INC=$APPFILES/harbour/include`

Harbour share/runtime data, if installed by upstream, remains under `$APPFILES/harbour/share`. The full prefix is preserved rather than selectively copying binaries, so symlinks, libraries, headers and data files remain available.

## All-files access

The pinned DroidVim manifest already declares `android.permission.MANAGE_EXTERNAL_STORAGE`. The packaging script adds a launcher permission gate that checks `Environment.isExternalStorageManager()` and opens Android Settings for the app on Android 11+.

This is a special permission; the manifest declaration does not grant it automatically. If the user declines it, the terminal still opens but shared-storage access may be restricted. All-files access does not grant root or access to other apps' private directories, protected Android data, or every document-provider virtual path. Use SAF for provider-only locations.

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
hbmk2 -version
harbour -version
hbpp -? 2>/dev/null || true
```

Then run a Harbour source file directly through `hbrun` (no separate C compiler is required):

```sh
cat > hello.prg <<'EOF'
PROCEDURE Main()
   ? "Hello from Harbour on Android ARM64"
RETURN
EOF
hbrun hello.prg
```

`hbmk2` is included and callable; native executable linking through it requires a C toolchain, which is not bundled into this lightweight APK. `hbrun` runs Harbour source and precompiled scripts directly. Also run an interactive full-screen Harbour GT text program. Verify arrow keys, Enter, Ctrl-C, resize/orientation, colors and cursor positioning. A successful one-line shell command is not proof that the full console text interface works.
