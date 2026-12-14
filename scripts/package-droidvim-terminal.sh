#!/usr/bin/env bash
set -euo pipefail

DROIDVIM_REPO="${DROIDVIM_REPO:-https://github.com/bilbodabbinz361/droidvim.git}"
DROIDVIM_COMMIT="${DROIDVIM_COMMIT:-b33760e123edf0472a1785b7140bda8c9c77c0b4}"
WORK="${1:?usage: package-droidvim-terminal.sh <work-dir> <harbour-prefix>}"
HARBOUR_PREFIX="${2:?Harbour install prefix required}"
APP="$WORK/droidvim"
mkdir -p "$WORK"

if [ ! -d "$APP/.git" ]; then
  git clone --filter=blob:none "$DROIDVIM_REPO" "$APP"
fi
git -C "$APP" fetch --depth=1 origin "$DROIDVIM_COMMIT"
git -C "$APP" checkout --detach "$DROIDVIM_COMMIT"
git -C "$APP" reset --hard "$DROIDVIM_COMMIT"
git -C "$APP" clean -fdx

# Pin the Android build settings and fail loudly if the upstream layout drifts.
perl -0pi -e "s/'targetSdk'\s*:\s*28/'targetSdk'   : 34/; s/'minSdk'\s*:\s*21/'minSdk'      : 23/; s/abiX86 = true/abiX86 = false/; s#// 'NDK'\s*:\s*'[^']*'#'NDK' : '26.3.11579264'#" "$APP/build.gradle"
grep -q "'targetSdk'[[:space:]]*:[[:space:]]*34" "$APP/build.gradle"
grep -q "'minSdk'[[:space:]]*:[[:space:]]*23" "$APP/build.gradle"
grep -q "'NDK'[[:space:]]*:[[:space:]]*'26.3.11579264'" "$APP/build.gradle"
grep -q 'abiX86 = false' "$APP/build.gradle"

# Give the terminal flavor its own package id. The droidvim flavor retains its
# explicit upstream applicationId override.
perl -0pi -e 's/defaultConfig \{/defaultConfig {\n        applicationId "de.harbour.android"/' "$APP/term/build.gradle"
perl -0pi -e "s/if \(abiArm\) abiFilters 'arm64-v8a', 'armeabi-v7a'/abiFilters 'arm64-v8a'/; s/if \(abiArm\) include 'arm64-v8a', 'armeabi-v7a'/include 'arm64-v8a'/" "$APP/term/build.gradle"
grep -q 'applicationId "de.harbour.android"' "$APP/term/build.gradle"
grep -q "abiFilters 'arm64-v8a'" "$APP/term/build.gradle"
grep -q "include 'arm64-v8a'" "$APP/term/build.gradle"

# Align the terminal's own JNI shared library for 16 KiB Android pages too.
APP_MK="$APP/term/src/main/jni/Application.mk"
perl -0pi -e "s/APP_PLATFORM := android-16/APP_PLATFORM := android-23/; s/APP_ABI := .*/APP_ABI := arm64-v8a/; s/APP_LDFLAGS \+= -Wl,--gc-sections/APP_LDFLAGS += -Wl,--gc-sections -Wl,-z,max-page-size=16384 -Wl,-z,common-page-size=16384/" "$APP_MK"
grep -q 'APP_PLATFORM := android-23' "$APP_MK"
grep -q 'APP_ABI := arm64-v8a' "$APP_MK"
grep -q 'max-page-size=16384' "$APP_MK"
grep -q 'common-page-size=16384' "$APP_MK"

grep -q "org.apache.commons:commons-compress" "$APP/term/build.gradle"
grep -q "org.tukaani:xz" "$APP/term/build.gradle"

# Bundle the complete Harbour prefix; keep symlinks and executable permissions.
mkdir -p "$APP/term/src/main/assets"
for tool in harbour hbpp hbmk2 hbtest hbi18n hbrun; do
  test -x "$HARBOUR_PREFIX/bin/$tool"
done
tar -cJf "$APP/term/src/main/assets/harbour.tar.xz" -C "$HARBOUR_PREFIX" .
tar -tJf "$APP/term/src/main/assets/harbour.tar.xz" > "$WORK/harbour-archive.list"
grep -Eq '(^|/)bin/hbrun

SERVICE="$APP/term/src/main/java/jackpal/androidterm/TermService.java"
SHELL="$APP/term/src/main/java/jackpal/androidterm/ShellTermSession.java"
MANIFEST="$APP/term/src/main/AndroidManifest.xml"

# Install into app-private storage immediately after resolving filesDir.
perl -0pi -e 's/mAPPFILES = context\.getFilesDir\(\)\.toString\(\);/mAPPFILES = context.getFilesDir().toString();\n        HarbourInstaller.install(context);/' "$SERVICE"
grep -q 'HarbourInstaller.install(context);' "$SERVICE"

# Put Harbour first in the interactive terminal PATH.
perl -0pi -e 's#mPATH = mAPPFILES \+ "/bin:" \+ mAPPFILES \+ "/usr/bin" \+ ":" \+ System.getenv\("PATH"\);#mPATH = mAPPFILES + "/harbour/bin:" + mAPPFILES + "/bin:" + mAPPFILES + "/usr/bin" + ":" + System.getenv("PATH");#' "$SERVICE"
grep -q 'mAPPFILES + "/harbour/bin:"' "$SERVICE"

# Export Harbour's runtime relocation directories to every shell session.
perl -0pi -e 's/envList\.add\("PATH=" \+ TermService\.getPATH\(\)\);/envList.add("PATH=" + TermService.getPATH());\n        envList.add("HB_INSTALL_PREFIX=" + TermService.getAPPFILES() + "\/harbour");\n        envList.add("HB_INSTALL_BIN=" + TermService.getAPPFILES() + "\/harbour\/bin");\n        envList.add("HB_INSTALL_LIB=" + TermService.getAPPFILES() + "\/harbour\/lib");\n        envList.add("HB_INSTALL_INC=" + TermService.getAPPFILES() + "\/harbour\/include");/' "$SHELL"
grep -q 'HB_INSTALL_PREFIX=' "$SHELL"
grep -q 'HB_INSTALL_BIN=' "$SHELL"
grep -q 'HB_INSTALL_LIB=' "$SHELL"
grep -q 'HB_INSTALL_INC=' "$SHELL"

cat > "$APP/term/src/main/java/jackpal/androidterm/HarbourInstaller.java" <<'JAVA'
package jackpal.androidterm;

import android.content.Context;
import android.system.Os;
import android.util.Log;
import org.apache.commons.compress.archivers.tar.TarArchiveEntry;
import org.apache.commons.compress.archivers.tar.TarArchiveInputStream;
import org.apache.commons.compress.compressors.xz.XZCompressorInputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;

final class HarbourInstaller {
    private static final String TAG = "HarbourInstaller";
    private HarbourInstaller() {}

    static void install(Context context) {
        File root = new File(context.getFilesDir(), "harbour");
        File marker = new File(root, ".installed-v3.2.0-arm64-contrib-v3");
        if (marker.isFile()
                && new File(root, "bin/harbour").canExecute()
                && new File(root, "bin/hbpp").canExecute()
                && new File(root, "bin/hbmk2").canExecute()
                && new File(root, "bin/hbtest").canExecute()
                && new File(root, "bin/hbi18n").canExecute()
                && new File(root, "bin/hbrun").canExecute()) return;
        try {
            deleteTree(root);
            if (!root.mkdirs() && !root.isDirectory()) {
                throw new IllegalStateException("Cannot create " + root);
            }
            try (InputStream raw = context.getAssets().open("harbour.tar.xz");
                 XZCompressorInputStream xz = new XZCompressorInputStream(raw);
                 TarArchiveInputStream tar = new TarArchiveInputStream(xz)) {
                TarArchiveEntry entry;
                byte[] buffer = new byte[32768];
                while ((entry = tar.getNextTarEntry()) != null) {
                    String name = entry.getName();
                    if (name.equals(".") || name.equals("./")) continue;
                    File out = new File(root, name);
                    String base = root.getCanonicalPath() + File.separator;
                    if (!out.getCanonicalPath().startsWith(base)) {
                        throw new SecurityException("Invalid archive path: " + name);
                    }
                    if (entry.isDirectory()) {
                        if (!out.mkdirs() && !out.isDirectory()) {
                            throw new IllegalStateException("mkdir failed: " + out);
                        }
                    } else if (entry.isSymbolicLink()) {
                        String target = entry.getLinkName();
                        if (new File(target).isAbsolute()
                                || !new File(out.getParentFile(), target).getCanonicalPath().startsWith(base)) {
                            throw new SecurityException("Invalid symlink target: " + target);
                        }
                        File parent = out.getParentFile();
                        if (!parent.mkdirs() && !parent.isDirectory()) {
                            throw new IllegalStateException("mkdir failed: " + parent);
                        }
                        Os.symlink(target, out.getAbsolutePath());
                    } else if (entry.isFile()) {
                        File parent = out.getParentFile();
                        if (!parent.mkdirs() && !parent.isDirectory()) {
                            throw new IllegalStateException("mkdir failed: " + parent);
                        }
                        try (FileOutputStream stream = new FileOutputStream(out)) {
                            int count;
                            while ((count = tar.read(buffer)) != -1) stream.write(buffer, 0, count);
                        }
                        if ((entry.getMode() & 0111) != 0 && !out.setExecutable(true, true)) {
                            throw new IllegalStateException("Cannot mark executable: " + out);
                        }
                    }
                }
            }
            for (String tool : new String[] {"harbour", "hbpp", "hbmk2", "hbtest", "hbi18n", "hbrun"}) {
                File executable = new File(root, "bin/" + tool);
                if (!executable.isFile() || !executable.canExecute()) {
                    throw new IllegalStateException("Missing executable Harbour tool: " + tool);
                }
            }
            if (!marker.createNewFile() && !marker.isFile()) {
                throw new IllegalStateException("Cannot write install marker");
            }
        } catch (Exception e) {
            Log.e(TAG, "Harbour runtime installation failed", e);
            deleteTree(root);
            throw new IllegalStateException("Harbour runtime installation failed", e);
        }
    }

    private static void deleteTree(File file) {
        if (file == null || !file.exists()) return;
        File[] children = file.listFiles();
        if (children != null) for (File child : children) deleteTree(child);
        //noinspection ResultOfMethodCallIgnored
        file.delete();
    }
}
JAVA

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
            try {
                Intent intent = new Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                        Uri.parse("package:" + getPackageName()));
                startActivityForResult(intent, 2401);
            } catch (Exception e) {
                try {
                    startActivityForResult(new Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION), 2401);
                } catch (Exception ignored) {
                    launchTerminal();
                }
            }
        } else {
            launchTerminal();
        }
    }

    @Override protected void onResume() {
        super.onResume();
        if (Build.VERSION.SDK_INT < 30 || Environment.isExternalStorageManager()) launchTerminal();
    }

    @Override protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        // Do not trap the user if the special permission is declined.
        launchTerminal();
    }

    private void launchTerminal() {
        if (launched || isFinishing()) return;
        launched = true;
        startActivity(new Intent(this, Term.class));
        finish();
    }
}
JAVA

# Move the launcher entry to the permission gate; keep the terminal itself
# available as the normal terminal Activity once the gate launches it.
perl -0pi -e 's#<category android:name="android.intent.category.LAUNCHER"\s*/>##' "$MANIFEST"
perl -0pi -e 's#(<application\b[^>]*>)#$1\n        <activity android:name=".HarbourPermissionActivity" android:exported="true" android:theme="@style/App_Theme_Light">\n            <intent-filter>\n                <action android:name="android.intent.action.MAIN"/>\n                <category android:name="android.intent.category.LAUNCHER"/>\n            </intent-filter>\n        </activity>#s' "$MANIFEST"
grep -q 'android:name=".HarbourPermissionActivity"' "$MANIFEST"
grep -q 'android:name="android.permission.MANAGE_EXTERNAL_STORAGE"' "$MANIFEST"
grep -q 'android:name="android.intent.category.LAUNCHER"' "$MANIFEST"
grep -q 'android:name="android.intent.category.MULTIWINDOW_LAUNCHER"' "$MANIFEST"
 "$WORK/harbour-archive.list"

SERVICE="$APP/term/src/main/java/jackpal/androidterm/TermService.java"
SHELL="$APP/term/src/main/java/jackpal/androidterm/ShellTermSession.java"
MANIFEST="$APP/term/src/main/AndroidManifest.xml"

# Install into app-private storage immediately after resolving filesDir.
perl -0pi -e 's/mAPPFILES = context\.getFilesDir\(\)\.toString\(\);/mAPPFILES = context.getFilesDir().toString();\n        HarbourInstaller.install(context);/' "$SERVICE"
grep -q 'HarbourInstaller.install(context);' "$SERVICE"

# Put Harbour first in the interactive terminal PATH.
perl -0pi -e 's#mPATH = mAPPFILES \+ "/bin:" \+ mAPPFILES \+ "/usr/bin" \+ ":" \+ System.getenv\("PATH"\);#mPATH = mAPPFILES + "/harbour/bin:" + mAPPFILES + "/bin:" + mAPPFILES + "/usr/bin" + ":" + System.getenv("PATH");#' "$SERVICE"
grep -q 'mAPPFILES + "/harbour/bin:"' "$SERVICE"

# Export Harbour's runtime relocation directories to every shell session.
perl -0pi -e 's/envList\.add\("PATH=" \+ TermService\.getPATH\(\)\);/envList.add("PATH=" + TermService.getPATH());\n        envList.add("HB_INSTALL_PREFIX=" + TermService.getAPPFILES() + "\/harbour");\n        envList.add("HB_INSTALL_BIN=" + TermService.getAPPFILES() + "\/harbour\/bin");\n        envList.add("HB_INSTALL_LIB=" + TermService.getAPPFILES() + "\/harbour\/lib");\n        envList.add("HB_INSTALL_INC=" + TermService.getAPPFILES() + "\/harbour\/include");/' "$SHELL"
grep -q 'HB_INSTALL_PREFIX=' "$SHELL"
grep -q 'HB_INSTALL_BIN=' "$SHELL"
grep -q 'HB_INSTALL_LIB=' "$SHELL"
grep -q 'HB_INSTALL_INC=' "$SHELL"

cat > "$APP/term/src/main/java/jackpal/androidterm/HarbourInstaller.java" <<'JAVA'
package jackpal.androidterm;

import android.content.Context;
import android.system.Os;
import android.util.Log;
import org.apache.commons.compress.archivers.tar.TarArchiveEntry;
import org.apache.commons.compress.archivers.tar.TarArchiveInputStream;
import org.apache.commons.compress.compressors.xz.XZCompressorInputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;

final class HarbourInstaller {
    private static final String TAG = "HarbourInstaller";
    private HarbourInstaller() {}

    static void install(Context context) {
        File root = new File(context.getFilesDir(), "harbour");
        File marker = new File(root, ".installed-v3.2.0-arm64-contrib-v3");
        if (marker.isFile()
                && new File(root, "bin/harbour").canExecute()
                && new File(root, "bin/hbpp").canExecute()
                && new File(root, "bin/hbmk2").canExecute()
                && new File(root, "bin/hbtest").canExecute()
                && new File(root, "bin/hbi18n").canExecute()
                && new File(root, "bin/hbrun").canExecute()) return;
        try {
            deleteTree(root);
            if (!root.mkdirs() && !root.isDirectory()) {
                throw new IllegalStateException("Cannot create " + root);
            }
            try (InputStream raw = context.getAssets().open("harbour.tar.xz");
                 XZCompressorInputStream xz = new XZCompressorInputStream(raw);
                 TarArchiveInputStream tar = new TarArchiveInputStream(xz)) {
                TarArchiveEntry entry;
                byte[] buffer = new byte[32768];
                while ((entry = tar.getNextTarEntry()) != null) {
                    String name = entry.getName();
                    if (name.equals(".") || name.equals("./")) continue;
                    File out = new File(root, name);
                    String base = root.getCanonicalPath() + File.separator;
                    if (!out.getCanonicalPath().startsWith(base)) {
                        throw new SecurityException("Invalid archive path: " + name);
                    }
                    if (entry.isDirectory()) {
                        if (!out.mkdirs() && !out.isDirectory()) {
                            throw new IllegalStateException("mkdir failed: " + out);
                        }
                    } else if (entry.isSymbolicLink()) {
                        String target = entry.getLinkName();
                        if (new File(target).isAbsolute()
                                || !new File(out.getParentFile(), target).getCanonicalPath().startsWith(base)) {
                            throw new SecurityException("Invalid symlink target: " + target);
                        }
                        File parent = out.getParentFile();
                        if (!parent.mkdirs() && !parent.isDirectory()) {
                            throw new IllegalStateException("mkdir failed: " + parent);
                        }
                        Os.symlink(target, out.getAbsolutePath());
                    } else if (entry.isFile()) {
                        File parent = out.getParentFile();
                        if (!parent.mkdirs() && !parent.isDirectory()) {
                            throw new IllegalStateException("mkdir failed: " + parent);
                        }
                        try (FileOutputStream stream = new FileOutputStream(out)) {
                            int count;
                            while ((count = tar.read(buffer)) != -1) stream.write(buffer, 0, count);
                        }
                        if ((entry.getMode() & 0111) != 0 && !out.setExecutable(true, true)) {
                            throw new IllegalStateException("Cannot mark executable: " + out);
                        }
                    }
                }
            }
            for (String tool : new String[] {"harbour", "hbpp", "hbmk2", "hbtest", "hbi18n", "hbrun"}) {
                File executable = new File(root, "bin/" + tool);
                if (!executable.isFile() || !executable.canExecute()) {
                    throw new IllegalStateException("Missing executable Harbour tool: " + tool);
                }
            }
            if (!marker.createNewFile() && !marker.isFile()) {
                throw new IllegalStateException("Cannot write install marker");
            }
        } catch (Exception e) {
            Log.e(TAG, "Harbour runtime installation failed", e);
            deleteTree(root);
            throw new IllegalStateException("Harbour runtime installation failed", e);
        }
    }

    private static void deleteTree(File file) {
        if (file == null || !file.exists()) return;
        File[] children = file.listFiles();
        if (children != null) for (File child : children) deleteTree(child);
        //noinspection ResultOfMethodCallIgnored
        file.delete();
    }
}
JAVA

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
            try {
                Intent intent = new Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                        Uri.parse("package:" + getPackageName()));
                startActivityForResult(intent, 2401);
            } catch (Exception e) {
                try {
                    startActivityForResult(new Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION), 2401);
                } catch (Exception ignored) {
                    launchTerminal();
                }
            }
        } else {
            launchTerminal();
        }
    }

    @Override protected void onResume() {
        super.onResume();
        if (Build.VERSION.SDK_INT < 30 || Environment.isExternalStorageManager()) launchTerminal();
    }

    @Override protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        // Do not trap the user if the special permission is declined.
        launchTerminal();
    }

    private void launchTerminal() {
        if (launched || isFinishing()) return;
        launched = true;
        startActivity(new Intent(this, Term.class));
        finish();
    }
}
JAVA

# Move the launcher entry to the permission gate; keep the terminal itself
# available as the normal terminal Activity once the gate launches it.
perl -0pi -e 's#<category android:name="android.intent.category.LAUNCHER"\s*/>##' "$MANIFEST"
perl -0pi -e 's#(<application\b[^>]*>)#$1\n        <activity android:name=".HarbourPermissionActivity" android:exported="true" android:theme="@style/App_Theme_Light">\n            <intent-filter>\n                <action android:name="android.intent.action.MAIN"/>\n                <category android:name="android.intent.category.LAUNCHER"/>\n            </intent-filter>\n        </activity>#s' "$MANIFEST"
grep -q 'android:name=".HarbourPermissionActivity"' "$MANIFEST"
grep -q 'android:name="android.permission.MANAGE_EXTERNAL_STORAGE"' "$MANIFEST"
grep -q 'android:name="android.intent.category.LAUNCHER"' "$MANIFEST"
grep -q 'android:name="android.intent.category.MULTIWINDOW_LAUNCHER"' "$MANIFEST"
