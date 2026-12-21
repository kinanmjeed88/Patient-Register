import { CapacitorUpdater } from '@capgo/capacitor-updater';
import { Directory, Filesystem } from '@capacitor/filesystem';
import { ApkInstaller } from '@echo-report/android-apk-installer';
import { Capacitor } from '@capacitor/core';
import {
  RELEASES_API,
  compareVersions,
  isTrustedReleaseAssetUrl,
  parseRelease,
  parseReleaseVersion,
  pickApkAsset,
  type ReleaseInfo,
} from '@/core/releases';

export { compareVersions };

export interface AndroidUpdate {
  version: string;
  downloadUrl: string;
}

/** A signed APK update published on the latest GitHub release. */
export async function checkAndroidUpdate(currentAppVersion: string): Promise<AndroidUpdate | null> {
  if (!Capacitor.isNativePlatform() || Capacitor.getPlatform() !== 'android') return null;

  // Keep Capgo's rollback protection for any already-installed web bundle, but
  // compare releases against the native APK version, not the JS bundle version.
  await CapacitorUpdater.notifyAppReady().catch(() => undefined);
  let installedVersion = currentAppVersion;
  try {
    const nativeVersion = await CapacitorUpdater.getBuiltinVersion();
    if (typeof nativeVersion.version === 'string' && nativeVersion.version.trim()) {
      installedVersion = normalizeInstalledVersion(nativeVersion.version) ?? currentAppVersion;
    }
  } catch {
    // Older native shells may not expose this method; retain the JS version fallback.
  }

  const response = await fetch(RELEASES_API, {
    headers: {
      Accept: 'application/vnd.github+json',
      'X-GitHub-Api-Version': '2022-11-28',
    },
    cache: 'no-store',
    signal: AbortSignal.timeout(10_000),
  });
  if (!response.ok) throw new Error(`release-check-failed:${response.status}`);

  const payload: unknown = await response.json();
  const release: ReleaseInfo | null = parseRelease(payload);
  if (!release) throw new Error('invalid-release-metadata');

  const apk = pickApkAsset(release);
  const downloadUrl = apk?.url;

  if (!parseReleaseVersion(installedVersion)) throw new Error('invalid-installed-version');
  if (!downloadUrl) throw new Error('release-apk-not-found');
  if (compareVersions(release.version, installedVersion) <= 0) return null;
  if (!isTrustedReleaseAssetUrl(downloadUrl)) throw new Error('untrusted-release-asset');
  return { version: release.version, downloadUrl };
}

/** Downloads the signed APK privately in-app, then hands it to Android's installer for confirmation. */
export async function downloadAndInstallAndroidUpdate(
  update: AndroidUpdate,
  onProgress?: (percent: number | null) => void,
): Promise<void> {
  if (!isTrustedReleaseAssetUrl(update.downloadUrl) || !parseReleaseVersion(update.version)) {
    throw new Error('invalid-update-package');
  }
  if (!Capacitor.isPluginAvailable('ApkInstaller')) throw new Error('native-installer-unavailable');

  const fileName = `echo-report-${update.version}.apk`;
  const progressListener = await Filesystem.addListener('progress', (event) => {
    if (event.url !== update.downloadUrl) return;
    const total = event.contentLength;
    onProgress?.(total && total > 0 ? Math.min(100, Math.round(((event.bytes ?? 0) / total) * 100)) : null);
  });
  try {
    await Filesystem.downloadFile({
      url: update.downloadUrl,
      path: fileName,
      directory: Directory.Cache,
      progress: true,
    });
    await ApkInstaller.installApk({ fileName });
  } finally {
    await progressListener.remove();
  }
}

function normalizeInstalledVersion(value: string): string | null {
  const trimmed = value.trim().replace(/^v/i, '');
  // Older Capacitor builds often expose the Android versionName as "1.0".
  const normalized = /^\d+\.\d+$/.test(trimmed) ? `${trimmed}.0` : trimmed;
  return parseReleaseVersion(normalized);
}
