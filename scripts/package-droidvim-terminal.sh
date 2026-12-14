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

# Apply explicit Android/ABI settings and fail if the pinned upstream layout
# changes. This makes source drift visible instead of silently packaging wrong.
perl -0pi -e "s/'targetSdk'\s*:\s*28/'targetSdk'   : 34/; s/'minSdk'\s*:\s*21/'minSdk'      : 23/; s/abiX86 = true/abiX86 = false/" "$APP/build.gradle"
grep -q "'targetSdk'[[:space:]]*:[[:space:]]*34" "$APP/build.gradle"
grep -q "'minSdk'[[:space:]]*:[[:space:]]*23" "$APP/build.gradle"
perl -0pi -e "s#// 'NDK'[[:space:]]*:[[:space:]]*'[^']*'#'NDK' : '26.3.11579264'#" "$APP/build.gradle"
grep -q "'NDK'[[:space:]]*:[[:space:]]*'26.3.11579264'" "$APP/build.gradle"
grep -q 'abiX86 = false' "$APP/build.gradle"

# Give the terminal flavor its own package identity. Keep both existing
# defaultConfig blocks and inject applicationId only once.
perl -0pi -e 's/defaultConfig \{/defaultConfig {\n        applicationId "de.harbour.android"/' "$APP/term/build.gradle"
perl -0pi -e "s/if \(abiArm\) abiFilters 'arm64-v8a', 'armeabi-v7a'/abiFilters 'arm64-v8a'/; s/if \(abiArm\) include 'arm64-v8a', 'armeabi-v7a'/include 'arm64-v8a'/" "$APP/term/build.gradle"
grep -q 'applicationId "de.harbour.android"' "$APP/term/build.gradle"
grep -q "abiFilters 'arm64-v8a'" "$APP/term/build.gradle"
grep -q "include 'arm64-v8a'" "$APP/term/build.gradle"

# Bundle the complete staged Harbour prefix. Keep symlinks and executable bits.
mkdir -p "$APP/term/src/main/assets"
test -x "$HARBOUR_PREFIX/bin/hbrun"
tar -cJf "$APP/term/src/main/assets/harbour.tar.xz" -C "$HARBOUR_PREFIX" .
tar -tJf "$APP/term/src/main/assets/harbour.tar.xz" | grep -Eq '(^|/)bin/hbrun

SERVICE="$APP/term/src/main/java/jackpal/androidterm/TermService.java"
SHELL="$APP/term/src/main/java/jackpal/androidterm/ShellTermSession.java"

# TermService constructs PATH in getInitialCommand(); prepend Harbour before
# the normal terminal directories, retaining the upstream PATH tail.
perl -0pi -e 's#mPATH = mAPPFILES \+ "/bin:" \+ mAPPFILES \+ "/usr/bin" \+ ":" \+ System.getenv\("PATH"\);#mPATH = mAPPFILES + "/harbour/bin:" + mAPPFILES + "/bin:" + mAPPFILES + "/usr/bin" + ":" + System.getenv("PATH");#' "$SERVICE"
grep -q 'mAPPFILES + "/harbour/bin:"' "$SERVICE"

# Install into app-private storage before the service starts its sessions.
perl -0pi -e 's/mAPPFILES = context\.getFilesDir\(\)\.toString\(\);/mAPPFILES = context.getFilesDir().toString();\n        HarbourInstaller.install(context);/' "$SERVICE"
grep -q 'HarbourInstaller.install(context);' "$SERVICE"

# Export Harbour's relocation paths to the shell alongside DroidVim's env.
perl -0pi -e 's/envList\.add\("PATH=" \+ TermService\.getPATH\(\)\);/envList.add("PATH=" + TermService.getPATH());\n        envList.add("HB_INSTALL_PREFIX=" + TermService.getAPPFILES() + "\/harbour");\n        envList.add("HB_LIB_INSTALL=" + TermService.getAPPFILES() + "\/harbour\/lib");\n        envList.add("HB_INC_INSTALL=" + TermService.getAPPFILES() + "\/harbour\/include");\n        envList.add("HB_LANG_INSTALL=" + TermService.getAPPFILES() + "\/harbour\/share");/' "$SHELL"
grep -q 'HB_INSTALL_PREFIX=' "$SHELL"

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
        File marker = new File(root, ".installed-v3.2.0-arm64");
        if (marker.isFile() && new File(root, "bin/hbmk2").canExecute()) return;
        try {
            deleteTree(root);
            if (!root.mkdirs() && !root.isDirectory()) throw new IllegalStateException("Cannot create " + root);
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
                    if (!out.getCanonicalPath().startsWith(base)) throw new SecurityException("Invalid archive path: " + name);
                    if (entry.isDirectory()) {
                        if (!out.mkdirs() && !out.isDirectory()) throw new IllegalStateException("mkdir failed: " + out);
                    } else if (entry.isSymbolicLink()) {
                        File parent = out.getParentFile();
                        if (!parent.mkdirs() && !parent.isDirectory()) throw new IllegalStateException("mkdir failed: " + parent);
                        Os.symlink(entry.getLinkName(), out.getAbsolutePath());
                    } else if (entry.isFile()) {
                        File parent = out.getParentFile();
                        if (!parent.mkdirs() && !parent.isDirectory()) throw new IllegalStateException("mkdir failed: " + parent);
                        try (FileOutputStream stream = new FileOutputStream(out)) {
                            int count;
                            while ((count = tar.read(buffer)) != -1) stream.write(buffer, 0, count);
                        }
                        if ((entry.getMode() & 0111) != 0) out.setExecutable(true, true);
                    }
                }
            }
            File hbmk2 = new File(root, "bin/hbmk2");
            File harbour = new File(root, "bin/harbour");
            if (!hbmk2.isFile() || !harbour.isFile() || (!hbmk2.setExecutable(true, true) && !hbmk2.canExecute())) {
                throw new IllegalStateException("Harbour compiler payload is incomplete");
            }
            if (!marker.createNewFile() && !marker.isFile()) throw new IllegalStateException("Cannot write install marker");
        } catch (Exception e) {
            Log.e(TAG, "Harbour runtime installation failed", e);
            deleteTree(root);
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

MANIFEST="$APP/term/src/main/AndroidManifest.xml"
# The upstream manifest already declares MANAGE_EXTERNAL_STORAGE. Move the
# launcher category from Term to the small permission gate. Insert the activity
# only after the complete application start tag (not inside its attributes).
perl -0pi -e 's/\s*<category android:name="android.intent.category.LAUNCHER"\s*\/>//' "$MANIFEST"
perl -0pi -e 's#(<application(?:(?!>).)*tools:ignore="DataExtractionRules">)#$1\n        <activity android:name=".HarbourPermissionActivity" android:exported="true" android:theme="@style/App_Theme_Light">\n            <intent-filter>\n                <action android:name="android.intent.action.MAIN"/>\n                <category android:name="android.intent.category.LAUNCHER"/>\n            </intent-filter>\n        </activity>#s' "$MANIFEST"
grep -q 'android:name=".HarbourPermissionActivity"' "$MANIFEST"
grep -q 'android:name="android.permission.MANAGE_EXTERNAL_STORAGE"' "$MANIFEST"
grep -q 'android:name="android.intent.category.LAUNCHER"' "$MANIFEST"
# Ensure the new activity is a child of application, after its opening tag.
grep -q 'tools:ignore="DataExtractionRules">' "$MANIFEST"

# Basic XML well-formedness check is done by the Android manifest merger in Gradle.


SERVICE="$APP/term/src/main/java/jackpal/androidterm/TermService.java"
SHELL="$APP/term/src/main/java/jackpal/androidterm/ShellTermSession.java"

# TermService constructs PATH in getInitialCommand(); prepend Harbour before
# the normal terminal directories, retaining the upstream PATH tail.
perl -0pi -e 's#mPATH = mAPPFILES \+ "/bin:" \+ mAPPFILES \+ "/usr/bin" \+ ":" \+ System.getenv\("PATH"\);#mPATH = mAPPFILES + "/harbour/bin:" + mAPPFILES + "/bin:" + mAPPFILES + "/usr/bin" + ":" + System.getenv("PATH");#' "$SERVICE"
grep -q 'mAPPFILES + "/harbour/bin:"' "$SERVICE"

# Install into app-private storage before the service starts its sessions.
perl -0pi -e 's/mAPPFILES = context\.getFilesDir\(\)\.toString\(\);/mAPPFILES = context.getFilesDir().toString();\n        HarbourInstaller.install(context);/' "$SERVICE"
grep -q 'HarbourInstaller.install(context);' "$SERVICE"

# Export Harbour's relocation paths to the shell alongside DroidVim's env.
perl -0pi -e 's/envList\.add\("PATH=" \+ TermService\.getPATH\(\)\);/envList.add("PATH=" + TermService.getPATH());\n        envList.add("HB_INSTALL_PREFIX=" + TermService.getAPPFILES() + "\/harbour");\n        envList.add("HB_LIB_INSTALL=" + TermService.getAPPFILES() + "\/harbour\/lib");\n        envList.add("HB_INC_INSTALL=" + TermService.getAPPFILES() + "\/harbour\/include");\n        envList.add("HB_LANG_INSTALL=" + TermService.getAPPFILES() + "\/harbour\/share");/' "$SHELL"
grep -q 'HB_INSTALL_PREFIX=' "$SHELL"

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
        File marker = new File(root, ".installed-v3.2.0-arm64");
        if (marker.isFile() && new File(root, "bin/hbmk2").canExecute()) return;
        try {
            deleteTree(root);
            if (!root.mkdirs() && !root.isDirectory()) throw new IllegalStateException("Cannot create " + root);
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
                    if (!out.getCanonicalPath().startsWith(base)) throw new SecurityException("Invalid archive path: " + name);
                    if (entry.isDirectory()) {
                        if (!out.mkdirs() && !out.isDirectory()) throw new IllegalStateException("mkdir failed: " + out);
                    } else if (entry.isSymbolicLink()) {
                        File parent = out.getParentFile();
                        if (!parent.mkdirs() && !parent.isDirectory()) throw new IllegalStateException("mkdir failed: " + parent);
                        Os.symlink(entry.getLinkName(), out.getAbsolutePath());
                    } else if (entry.isFile()) {
                        File parent = out.getParentFile();
                        if (!parent.mkdirs() && !parent.isDirectory()) throw new IllegalStateException("mkdir failed: " + parent);
                        try (FileOutputStream stream = new FileOutputStream(out)) {
                            int count;
                            while ((count = tar.read(buffer)) != -1) stream.write(buffer, 0, count);
                        }
                        if ((entry.getMode() & 0111) != 0) out.setExecutable(true, true);
                    }
                }
            }
            File hbmk2 = new File(root, "bin/hbmk2");
            File harbour = new File(root, "bin/harbour");
            if (!hbmk2.isFile() || !harbour.isFile() || (!hbmk2.setExecutable(true, true) && !hbmk2.canExecute())) {
                throw new IllegalStateException("Harbour compiler payload is incomplete");
            }
            if (!marker.createNewFile() && !marker.isFile()) throw new IllegalStateException("Cannot write install marker");
        } catch (Exception e) {
            Log.e(TAG, "Harbour runtime installation failed", e);
            deleteTree(root);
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

MANIFEST="$APP/term/src/main/AndroidManifest.xml"
# The upstream manifest already declares MANAGE_EXTERNAL_STORAGE. Move the
# launcher category from Term to the small permission gate. Insert the activity
# only after the complete application start tag (not inside its attributes).
perl -0pi -e 's/\s*<category android:name="android.intent.category.LAUNCHER"\s*\/>//' "$MANIFEST"
perl -0pi -e 's#(<application(?:(?!>).)*tools:ignore="DataExtractionRules">)#$1\n        <activity android:name=".HarbourPermissionActivity" android:exported="true" android:theme="@style/App_Theme_Light">\n            <intent-filter>\n                <action android:name="android.intent.action.MAIN"/>\n                <category android:name="android.intent.category.LAUNCHER"/>\n            </intent-filter>\n        </activity>#s' "$MANIFEST"
grep -q 'android:name=".HarbourPermissionActivity"' "$MANIFEST"
grep -q 'android:name="android.permission.MANAGE_EXTERNAL_STORAGE"' "$MANIFEST"
grep -q 'android:name="android.intent.category.LAUNCHER"' "$MANIFEST"
# Ensure the new activity is a child of application, after its opening tag.
grep -q 'tools:ignore="DataExtractionRules">' "$MANIFEST"

# Basic XML well-formedness check is done by the Android manifest merger in Gradle.
