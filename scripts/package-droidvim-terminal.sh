#!/usr/bin/env bash
set -euo pipefail

DROIDVIM_REPO="${DROIDVIM_REPO:-https://github.com/bilbodabbinz361/droidvim.git}"
DROIDVIM_COMMIT="${DROIDVIM_COMMIT:-b33760e123edf0472a1785b7140bda8c9c77c0b4}"
WORK="${1:?usage: package-droidvim-terminal.sh <work-dir> <harbour-prefix>}"
HARBOUR_PREFIX="${2:?Harbour install prefix required}"
APP="$WORK/droidvim"
mkdir -p "$WORK"

if [ ! -d "$APP/.git" ]; then git clone --filter=blob:none "$DROIDVIM_REPO" "$APP"; fi
git -C "$APP" fetch --depth=1 origin "$DROIDVIM_COMMIT"
git -C "$APP" checkout --detach "$DROIDVIM_COMMIT"
git -C "$APP" reset --hard "$DROIDVIM_COMMIT"
git -C "$APP" clean -fdx

perl -0pi -e "s/'targetSdk'\s*:\s*28/'targetSdk'   : 34/; s/'minSdk'\s*:\s*21/'minSdk'      : 23/; s/abiX86 = true/abiX86 = false/; s#// 'NDK'\s*:\s*'[^']*'#'NDK' : '26.3.11579264'#" "$APP/build.gradle"
# Pin the exact installed SDK Build Tools; AGP otherwise requests its older
# default (33.0.1), causing an unplanned SDK download and long configuration.
perl -0pi -e 's/compileSdkVersion versions.compileSdk/compileSdkVersion versions.compileSdk\n    buildToolsVersion "34.0.0"/' "$APP/term/build.gradle"
grep -q 'buildToolsVersion "34.0.0"' "$APP/term/build.gradle"
grep -q "'targetSdk'[[:space:]]*:[[:space:]]*34" "$APP/build.gradle"
grep -q "'minSdk'[[:space:]]*:[[:space:]]*23" "$APP/build.gradle"
grep -q "'NDK'[[:space:]]*:[[:space:]]*'26.3.11579264'" "$APP/build.gradle"

perl -0pi -e 's/subprojects \{\n    def androidHome.*?\n\}\n//s' "$APP/build.gradle"
if grep -q 'android-sdk-manager' "$APP/build.gradle"; then exit 1; fi
perl -0pi -e 's/\s+-XX:MaxPermSize=\S+//g' "$APP/gradle.properties"

# One ABI in both the app and its native PTY dependency; no 32-bit transitive .so.
perl -0pi -e 's/defaultConfig \{/defaultConfig {\n        applicationId "de.harbour.android"/' "$APP/term/build.gradle"
# Release APKs must be signed to be installable; use AGP's generated debug key
# for sideload/testing builds (not a Play Store production signing identity).
perl -0pi -e 's/release \{/release {\n            signingConfig signingConfigs.debug/' "$APP/term/build.gradle"
grep -q 'signingConfig signingConfigs.debug' "$APP/term/build.gradle"
for module in term libtermexec; do
  f="$APP/$module/build.gradle"
  perl -0pi -e "s/if \(abiArm\) abiFilters 'arm64-v8a', 'armeabi-v7a'/abiFilters 'arm64-v8a'/g; s/if \(abiArm\) include 'arm64-v8a', 'armeabi-v7a'/include 'arm64-v8a'/g; s/jniLibs\.srcDirs \+= .*\n//g" "$f"
  grep -q "abiFilters 'arm64-v8a'" "$f"
  grep -q "include 'arm64-v8a'" "$f"
done
# Terminal flavor does not inherit unrelated DroidVim native tools.
perl -0pi -e 's/\s*jniLibs\.srcDirs \+= .*\n//g' "$APP/term/build.gradle"

APP_MK="$APP/term/src/main/jni/Application.mk"
perl -0pi -e "s/APP_PLATFORM := android-16/APP_PLATFORM := android-23/; s/APP_ABI := .*/APP_ABI := arm64-v8a/; s/APP_LDFLAGS \+= -Wl,--gc-sections/APP_LDFLAGS += -Wl,--gc-sections -Wl,-z,max-page-size=16384 -Wl,-z,common-page-size=16384/" "$APP_MK"
grep -q 'APP_PLATFORM := android-23' "$APP_MK"
grep -q 'APP_ABI := arm64-v8a' "$APP_MK"
grep -q 'max-page-size=16384' "$APP_MK"
grep -q 'common-page-size=16384' "$APP_MK"

# The separate libtermexec module builds a second JNI ELF; align it too.
EXEC_MK="$APP/libtermexec/src/main/jni/Application.mk"
perl -0pi -e "s/APP_PLATFORM := android-16/APP_PLATFORM := android-23/; s/APP_ABI := .*/APP_ABI := arm64-v8a/; s/APP_LDFLAGS \\+= -Wl,--gc-sections/APP_LDFLAGS += -Wl,--gc-sections -Wl,-z,max-page-size=16384 -Wl,-z,common-page-size=16384/" "$EXEC_MK"
grep -q 'APP_PLATFORM := android-23' "$EXEC_MK"
grep -q 'APP_ABI := arm64-v8a' "$EXEC_MK"
grep -q 'max-page-size=16384' "$EXEC_MK"
grep -q 'common-page-size=16384' "$EXEC_MK"

# Native Harbour executables are APK native-library entries so PackageManager
# extracts them directly into ApplicationInfo.nativeLibraryDir. No archive,
# runtime decompression, or executable copies are used.
# Start from an empty main jniLibs tree so no upstream binary can hitchhike.
rm -rf "$APP/term/src/main/jniLibs"
NATIVE="$APP/term/src/main/jniLibs/arm64-v8a"
mkdir -p "$NATIVE"
# Only real ELF executables belong in jniLibs. Harbour may also stage
# bytecode/module payloads with executable mode bits; those are data, not ELF.
MODULES="$APP/term/src/main/assets/harbour/lib"
mkdir -p "$MODULES"
for executable in "$HARBOUR_PREFIX"/bin/*; do
  [ -f "$executable" ] && [ -x "$executable" ] || continue
  tool="${executable##*/}"
  if file -b "$executable" | grep -q '^ELF'; then
    install -m 0755 "$executable" "$NATIVE/lib${tool}.so"
  else
    install -m 0644 "$executable" "$MODULES/$tool"
  fi
done
for tool in harbour hbpp hbmk2 hbtest hbi18n hbrun; do
  test -s "$NATIVE/lib${tool}.so"
done
# Keep CT/GT static archives as ordinary APK assets (not ELF loader entries).
ASSETS="$APP/term/src/main/assets/harbour/lib"
mkdir -p "$ASSETS"
for library in libhbct.a libhbgt.a; do
  test -s "$HARBOUR_PREFIX/lib/$library"
  install -m 0644 "$HARBOUR_PREFIX/lib/$library" "$ASSETS/$library"
done
# The main workflow performs the authoritative ELF machine/type/page-size checks.
for native in "$NATIVE"/*.so; do test -s "$native"; done

SERVICE="$APP/term/src/main/java/jackpal/androidterm/TermService.java"
SHELL="$APP/term/src/main/java/jackpal/androidterm/ShellTermSession.java"
MANIFEST="$APP/term/src/main/AndroidManifest.xml"
TERM="$APP/term/src/main/java/jackpal/androidterm/Term.java"
# The upstream terminal flavor routes first launch through the Vim installer
# even though doInstallVim is false. Bypass that installer and proceed to the
# normal permission gate; Harbour uses Android /system/bin/sh directly.
perl -0pi -e 's/if \(FLAVOR_TERMINAL\) \{\s*doInstall = !TermVimInstaller\.getTermInstallStatus\(this\);\s*\}/if (FLAVOR_TERMINAL) {\n            doInstall = false;\n        }/' "$TERM"
grep -q 'if (FLAVOR_TERMINAL) {[[:space:]]*' "$TERM"
grep -q 'doInstall = false;' "$TERM"
perl -0pi -e 's/mAPPFILES = context\.getFilesDir\(\)\.toString\(\);/mAPPFILES = context.getFilesDir().toString();\n        HarbourLauncher.install(context);/' "$SERVICE"
perl -0pi -e 's#mPATH = mAPPFILES \+ "/bin:" \+ mAPPFILES \+ "/usr/bin" \+ ":" \+ System.getenv\("PATH"\);#mPATH = mAPPFILES + "/bin:" + mAPPFILES + "/usr/bin" + ":" + System.getenv("PATH");#' "$SERVICE"
perl -0pi -e 's#mLD_LIBRARY_PATH = mAPPFILES \+ "/usr/lib";#mLD_LIBRARY_PATH = mAPPLIB;#' "$SERVICE"
grep -q 'HarbourLauncher.install(context);' "$SERVICE"
grep -q 'mLD_LIBRARY_PATH = mAPPLIB;' "$SERVICE"

perl -0pi -e 's!envList\.add\("PATH=" \+ TermService\.getPATH\(\)\);!envList.add("PATH=" + TermService.getPATH());\n        envList.add("APPLIB=" + TermService.getAPPLIB());\n        envList.add("HB_INSTALL_PREFIX=" + TermService.getAPPFILES() + "/harbour");\n        envList.add("HB_INSTALL_BIN=" + TermService.getAPPFILES() + "/bin");\n        envList.add("HB_INSTALL_LIB=" + TermService.getAPPFILES() + "/harbour/lib");!' "$SHELL"
grep -q 'HB_INSTALL_PREFIX=' "$SHELL"
grep -q 'HB_INSTALL_BIN=' "$SHELL"
grep -q 'HB_INSTALL_LIB=' "$SHELL"

cat > "$APP/term/src/main/java/jackpal/androidterm/HarbourLauncher.java" <<'JAVA'
package jackpal.androidterm;

import android.content.Context;
import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;

final class HarbourLauncher {
    private HarbourLauncher() {}
    static void install(Context context) {
        File bin = new File(context.getFilesDir(), "bin");
        if (!bin.exists() && !bin.mkdirs()) throw new IllegalStateException("Cannot create " + bin);
        File lib = new File(context.getFilesDir(), "harbour/lib");
        if (!lib.exists() && !lib.mkdirs()) throw new IllegalStateException("Cannot create " + lib);
        try {
            for (String asset : context.getAssets().list("harbour/lib")) {
                File target = new File(lib, asset);
                if (target.isFile()) continue;
                try (InputStream in = context.getAssets().open("harbour/lib/" + asset);
                     FileOutputStream out = new FileOutputStream(target)) {
                    byte[] buffer = new byte[16384];
                    int count;
                    while ((count = in.read(buffer)) != -1) out.write(buffer, 0, count);
                }
            }
        } catch (Exception e) {
            throw new IllegalStateException("Cannot install Harbour libraries/modules", e);
        }
        File nativeDir = new File(context.getApplicationInfo().nativeLibraryDir);
        File[] nativeFiles = nativeDir.listFiles();
        if (nativeFiles == null) throw new IllegalStateException("Cannot list " + nativeDir);
        try {
            for (File nativeFile : nativeFiles) {
                String nativeName = nativeFile.getName();
                if (!(nativeName.equals("libharbour.so") ||
                        (nativeName.startsWith("libhb") && nativeName.endsWith(".so")))) continue;
                String command = nativeName.substring(3, nativeName.length() - 3);
                File wrapper = new File(bin, command);
                String body = "#!/system/bin/sh\nexec \"$APPLIB/" + nativeName + "\" \"$@\"\n";
                try (FileOutputStream out = new FileOutputStream(wrapper)) {
                    out.write(body.getBytes(StandardCharsets.UTF_8));
                }
                if (!wrapper.setExecutable(true, true)) throw new IllegalStateException("chmod failed: " + wrapper);
            }

        } catch (Exception e) {
            throw new IllegalStateException("Cannot prepare Harbour command wrappers", e);
        }
    }
}
JAVA
rm -f "$APP/term/src/main/java/jackpal/androidterm/HarbourInstaller.java"
# Keep the Java archive/XZ libraries required by the inherited terminal
# settings/runtime installer. Harbour itself is no longer installed from an
# archive; no XZ/Commons Compress native payload is bundled in APK lib/.
grep -q "org.apache.commons:commons-compress:1.21" "$APP/term/build.gradle"
grep -q "org.tukaani:xz:1.8" "$APP/term/build.gradle"
if grep -Eq 'harbour.tar.xz|HarbourInstaller' "$APP/term/build.gradle" "$SERVICE"; then
  echo "Obsolete Harbour archive installer remains" >&2; exit 1
fi

cat > "$APP/term/src/main/java/jackpal/androidterm/HarbourPermissionActivity.java" <<'JAVA'
package jackpal.androidterm;
import android.app.Activity;
import android.content.Intent;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Environment;
import android.provider.Settings;
public final class HarbourPermissionActivity extends Activity {
    private boolean launched;
    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        if (Build.VERSION.SDK_INT >= 30 && !Environment.isExternalStorageManager()) {
            try { startActivityForResult(new Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION, Uri.parse("package:" + getPackageName())), 2401); }
            catch (Exception e) { startActivityForResult(new Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION), 2401); }
        } else launchTerminal();
    }
    @Override protected void onResume() { super.onResume(); if (Build.VERSION.SDK_INT < 30 || Environment.isExternalStorageManager()) launchTerminal(); }
    @Override protected void onActivityResult(int requestCode, int resultCode, Intent data) { super.onActivityResult(requestCode, resultCode, data); launchTerminal(); }
    private void launchTerminal() { if (launched || isFinishing()) return; launched = true; startActivity(new Intent(this, Term.class)); finish(); }
}
JAVA
perl -0pi -e 's#<category android:name="android.intent.category.LAUNCHER"\s*/>##' "$MANIFEST"
perl -0pi -e 's#(<application\b[^>]*>)#$1\n        <activity android:name=".HarbourPermissionActivity" android:exported="true"><intent-filter><action android:name="android.intent.action.MAIN"/><category android:name="android.intent.category.LAUNCHER"/></intent-filter></activity>#s' "$MANIFEST"
grep -q 'android:name=".HarbourPermissionActivity"' "$MANIFEST"
grep -q 'android:name="android.permission.MANAGE_EXTERNAL_STORAGE"' "$MANIFEST"
echo "Prepared terminal APK with direct Harbour executables in lib/arm64-v8a."
