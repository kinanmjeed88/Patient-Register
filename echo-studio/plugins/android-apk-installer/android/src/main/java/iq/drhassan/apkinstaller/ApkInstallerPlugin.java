package iq.drhassan.apkinstaller;

import android.content.Intent;
import android.net.Uri;
import android.os.Build;
import android.provider.Settings;
import androidx.activity.result.ActivityResult;
import androidx.core.content.FileProvider;
import com.getcapacitor.Plugin;
import com.getcapacitor.PluginCall;
import com.getcapacitor.PluginMethod;
import com.getcapacitor.annotation.ActivityCallback;
import com.getcapacitor.annotation.CapacitorPlugin;
import java.io.File;

@CapacitorPlugin(name = "ApkInstaller")
public class ApkInstallerPlugin extends Plugin {

    @PluginMethod
    public void installApk(PluginCall call) {
        String fileName = call.getString("fileName");
        if (fileName == null || !fileName.matches("[A-Za-z0-9.+_-]+\\.apk")) {
            call.reject("invalid-apk-name");
            return;
        }

        File apk = new File(getContext().getCacheDir(), fileName);
        if (!apk.isFile() || apk.length() == 0) {
            call.reject("apk-file-not-found");
            return;
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !getContext().getPackageManager().canRequestPackageInstalls()) {
            Intent settingsIntent = new Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:" + getContext().getPackageName())
            );
            startActivityForResult(call, settingsIntent, "onInstallPermissionResult");
            return;
        }

        launchPackageInstaller(apk, call);
    }

    @ActivityCallback
    private void onInstallPermissionResult(PluginCall call, ActivityResult result) {
        if (call == null) return;

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !getContext().getPackageManager().canRequestPackageInstalls()) {
            call.reject("install-permission-denied");
            return;
        }

        String fileName = call.getString("fileName");
        if (fileName == null || !fileName.matches("[A-Za-z0-9.+_-]+\\.apk")) {
            call.reject("invalid-apk-name");
            return;
        }
        File apk = new File(getContext().getCacheDir(), fileName);
        if (!apk.isFile() || apk.length() == 0) {
            call.reject("apk-file-not-found");
            return;
        }
        launchPackageInstaller(apk, call);
    }

    private void launchPackageInstaller(File apk, PluginCall call) {
        try {
            Uri apkUri = FileProvider.getUriForFile(
                getContext(),
                getContext().getPackageName() + ".fileprovider",
                apk
            );
            Intent installIntent = new Intent(Intent.ACTION_VIEW);
            installIntent.setDataAndType(apkUri, "application/vnd.android.package-archive");
            installIntent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_ACTIVITY_NEW_TASK);
            getContext().startActivity(installIntent);
            call.resolve();
        } catch (Exception error) {
            call.reject("could-not-open-android-installer", error);
        }
    }
}
