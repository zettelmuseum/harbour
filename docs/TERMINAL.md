# Terminal integration and storage

## Terminal implementation

The intended terminal is the existing DroidVim terminal module, not a WebView or a newly written terminal widget. The pinned source revision is:

- Repository: https://github.com/bilbodabbinz361/droidvim
- Commit: `b33760e123edf0472a1785b7140bda8c9c77c0b4`
- App module: `:term`
- Terminal renderer/session: `EmulatorView`, `TermView`, `ShellTermSession`, `TermExec`, `TermService`.
- Native PTY implementation: `:libtermexec`.
- Flavor to retain: `terminal`; do not include the Vim flavor, Vim runtime or Vim native libraries.

The DroidVim terminal already provides the interactive PTY, keyboard, terminal escape-sequence handling, color and cursor support, window/session management and terminal preferences. Preserve that implementation when updating the source revision.

## Harbour runtime integration

Harbour's install prefix must be extracted into app-private storage (not shared storage), because Android does not guarantee executable permission or direct execution from shared storage. Suggested location:

`$APPFILES/harbour/`

At session start, prepend:

`$APPFILES/harbour/bin:$APPFILES/bin:$APPFILES/usr/bin`

to `PATH`. Export:

- `HB_INSTALL_PREFIX=$APPFILES/harbour`
- `HB_LIB_INSTALL=$APPFILES/harbour/lib`
- `HB_INC_INSTALL=$APPFILES/harbour/include`
- `HB_LANG_INSTALL=$APPFILES/harbour/share` (when that directory exists)
- `HB_ARCH=android-arm64` only if this exact value is accepted by the v3.2.0 build/runtime; do not set it blindly.

Harbour programs and the compiler must use Android's Bionic runtime. Do not copy host Linux binaries into the APK.

## All files access

The manifest declares `android.permission.MANAGE_EXTERNAL_STORAGE`. On Android 11 and later, this is a special app-op: the user must explicitly enable "Allow access to manage all files" in system Settings. A permission declaration by itself is insufficient. The launcher should check `Environment.isExternalStorageManager()` and, if false, open `Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION` for the app (falling back to `ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION` where necessary). Resume the terminal after returning from Settings.

This access allows ordinary filesystem paths such as `/storage/emulated/0/Download`, subject to Android's protected locations and OEM restrictions. It does not grant root, access to other apps' private data, or universal access to every removable/virtual document provider. Use the Storage Access Framework for those locations.

## Terminal smoke tests

Run these commands in the app terminal:

```sh
printf 'terminal-ok\\n'
echo "$PATH"
command -v harbour
command -v hbmk2
hbmk2 -version
```

Then compile and execute a minimal program:

```sh
cat > hello.prg <<'EOF'
PROCEDURE Main()
   ? "Hello from Harbour on Android ARM64"
RETURN
EOF
hbmk2 hello.prg
./hello
```

The interactive UI acceptance test must also run a full-screen text program (for example a Harbour GT terminal demo), verify arrow keys, Enter, Ctrl-C, resize/orientation, colors and cursor positioning. Do not treat `printf` alone as proof that the console text interface works.
