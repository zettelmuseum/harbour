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

# Keep the DroidVim terminal code and PTY implementation; exclude Vim UI/runtime.
# Set a modern target SDK and arm64-only ABI in the upstream project settings.
sed -i "s/'compileSdk'[[:space:]]*:[[:space:]]*34/'compileSdk'  : 34/" "$APP/build.gradle"
sed -i "s/'targetSdk'[[:space:]]*:[[:space:]]*28/'targetSdk'   : 34/" "$APP/build.gradle"
sed -i "s/'minSdk'[[:space:]]*:[[:space:]]*21/'minSdk'      : 23/" "$APP/build.gradle"
sed -i 's/abiX86 = true/abiX86 = false/' "$APP/build.gradle"
sed -i 's/abiArm = true/abiArm = true/' "$APP/build.gradle"
sed -i "s/if (abiArm) abiFilters 'arm64-v8a', 'armeabi-v7a'/abiFilters 'arm64-v8a'/" "$APP/term/build.gradle"
sed -i "s/if (abiArm) include 'arm64-v8a', 'armeabi-v7a'/include 'arm64-v8a'/" "$APP/term/build.gradle"
# The application identity is distinct from DroidVim.
sed -i '0,/defaultConfig {/s/defaultConfig {/defaultConfig {\n        applicationId "de.harbour.android"/' "$APP/term/build.gradle"

mkdir -p "$APP/term/src/main/assets"
tar -cJf "$APP/term/src/main/assets/harbour.tar.xz" -C "$HARBOUR_PREFIX" $(find "$HARBOUR_PREFIX" -mindepth 1 -maxdepth 1 -printf '%f\n' | sort)

# Extend the existing DroidVim PATH and expose Harbour's relocatable install tree.
SERVICE="$APP/term/src/main/java/jackpal/androidterm/TermService.java"
sed -i 's#mPATH = mAPPFILES + "/bin:" + mAPPFILES + "/usr/bin" + ":" + System.getenv("PATH");#mPATH = mAPPFILES + "/harbour/bin:" + mAPPFILES + "/bin:" + mAPPFILES + "/usr/bin" + ":" + System.getenv("PATH");#' "$SERVICE"

# The terminal already exports its own PATH/HOME/TMPDIR. Add Harbour's install
# metadata alongside those environment variables for hbmk2 and generated apps.
SHELL="$APP/term/src/main/java/jackpal/androidterm/ShellTermSession.java"
sed -i '/envList.add("PATH=" + TermService.getPATH());/a\        envList.add("HB_INSTALL_PREFIX=" + TermService.getAPPFILES() + "/harbour");\n        envList.add("HB_LIB_INSTALL=" + TermService.getAPPFILES() + "/harbour/lib");\n        envList.add("HB_INC_INSTALL=" + TermService.getAPPFILES() + "/harbour/include");' "$SHELL"

# Install the Harbour payload once, in app-private storage. The XZ/TAR
# dependencies are already part of the upstream terminal module.
cat > "$APP/term/src/main/java/jackpal/androidterm/HarbourInstaller.java" <<'JAVA'
package jackpal.androidterm;

import android.content.Context;
import android.util.Log;
import android.system.Os;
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
                    File out = new File(root, entry.getName());
                    String base = root.getCanonicalPath() + File.separator;
                    if (!out.getCanonicalPath().startsWith(base)) throw new SecurityException("Invalid archive path");
                    if (entry.isDirectory()) {
                        if (!out.mkdirs() && !out.isDirectory()) throw new IllegalStateException("mkdir failed: " + out);
                    } else if (entry.isSymbolicLink()) {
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
            if (!hbmk2.isFile() || !harbour.isFile() || !hbmk2.setExecutable(true, true) && !hbmk2.canExecute()) {
                throw new IllegalStateException("Harbour compiler payload is incomplete");
            }
            marker.createNewFile();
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

# Invoke extraction after app-private paths have been initialized in TermService.
sed -i '/mAPPFILES = context.getFilesDir().toString();/a\        HarbourInstaller.install(context);' "$SERVICE"

# Dedicated launcher gate for Android's special all-files-access permission.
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
    private static final int REQUEST_ALL_FILES = 2401;

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        continueToTerminal();
    }

    @Override protected void onResume() {
        super.onResume();
        if (Build.VERSION.SDK_INT < 30 || Environment.isExternalStorageManager()) {
            launchTerminal();
        }
    }

    private void continueToTerminal() {
        if (Build.VERSION.SDK_INT >= 30 && !Environment.isExternalStorageManager()) {
            try {
                Intent intent = new Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                        Uri.parse("package:" + getPackageName()));
                startActivityForResult(intent, REQUEST_ALL_FILES);
            } catch (Exception e) {
                try {
                    startActivityForResult(new Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION),
                            REQUEST_ALL_FILES);
                } catch (Exception ignored) {
                    launchTerminal();
                }
            }
        } else {
            launchTerminal();
        }
    }

    @Override protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        launchTerminal();
    }

    private void launchTerminal() {
        if (isFinishing()) return;
        Intent intent = new Intent(this, Term.class);
        startActivity(intent);
        finish();
    }
}
JAVA

MANIFEST="$APP/term/src/main/AndroidManifest.xml"
# Keep Term as the terminal Activity but move the launcher filter to the permission gate.
sed -i '/android:name=".Term"/,/android:windowSoftInputMode/ s#<category android:name="android.intent.category.LAUNCHER"/>##' "$MANIFEST"
sed -i '/<application$/a\        <activity android:name=".HarbourPermissionActivity" android:exported="true" android:theme="@style/App_Theme_Light">\n            <intent-filter>\n                <action android:name="android.intent.action.MAIN"/>\n                <category android:name="android.intent.category.LAUNCHER"/>\n            </intent-filter>\n        </activity>' "$MANIFEST"

# Ensure terminal flavor resources only; no Vim flavor is built.
