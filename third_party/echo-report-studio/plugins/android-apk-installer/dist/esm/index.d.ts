export interface InstallApkOptions {
  /** APK filename located directly in the app-private Android cache directory. */
  fileName: string;
}

export interface ApkInstallerPlugin {
  /** Opens Android's system APK installer for a downloaded app-private APK. */
  installApk(options: InstallApkOptions): Promise<void>;
}

export declare const ApkInstaller: ApkInstallerPlugin;
