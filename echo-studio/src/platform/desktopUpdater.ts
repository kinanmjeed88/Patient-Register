import {
  compareVersions,
  isTrustedReleaseAssetUrl,
  parseRelease,
  parseReleaseVersion,
  pickWindowsInstaller,
} from '@/core/releases';
import { getBridge } from './electronAdapter';

/**
 * Windows in-app updates.
 *
 * This is the desktop counterpart of {@link ./androidUpdater}: the same GitHub
 * release drives both shells, so a clinician sees one version number and one
 * release note whichever platform they are on. The download and the launch of
 * the installer happen in the Electron main process (the renderer has no
 * filesystem or process access), and the payload is validated here before the
 * bridge is ever asked to touch the network.
 */
export interface DesktopUpdate {
  readonly version: string;
  readonly assetName: string;
  readonly downloadUrl: string;
  readonly notes: string;
}

const UPDATE_SUPPORTED = (): boolean => getBridge() !== null;

/** `true` when this shell can update itself (packaged Windows app). */
export function desktopUpdatesAvailable(): boolean {
  return UPDATE_SUPPORTED();
}

/**
 * Asks the shell for the latest release and resolves the Windows installer.
 *
 * Returns `null` when the installed version is already current so the UI never
 * nags the clinician about a build they already run.
 */
export async function checkDesktopUpdate(currentVersion: string): Promise<DesktopUpdate | null> {
  const bridge = getBridge();
  if (!bridge) return null;

  const payload = await bridge.checkUpdate();
  if (!payload) return null;

  const release = parseRelease(payload);
  if (!release) throw new Error('invalid-release-metadata');
  if (!parseReleaseVersion(currentVersion)) throw new Error('invalid-installed-version');
  if (compareVersions(release.version, currentVersion) <= 0) return null;

  const asset = pickWindowsInstaller(release);
  if (!asset) throw new Error('release-installer-not-found');
  if (!isTrustedReleaseAssetUrl(asset.url)) throw new Error('untrusted-release-asset');

  return {
    version: release.version,
    assetName: asset.name,
    downloadUrl: asset.url,
    notes: release.notes,
  };
}

/**
 * Downloads the installer and starts it.
 *
 * The shell quits once the installer is running so the NSIS upgrade is not
 * blocked by a locked executable; the clinician's reports live in the app's own
 * data folder and in `Documents/Echo Report Studio`, so an update never removes
 * any clinical data.
 */
export async function downloadAndInstallDesktopUpdate(
  update: DesktopUpdate,
  onProgress?: (percent: number | null) => void,
): Promise<void> {
  const bridge = getBridge();
  if (!bridge) throw new Error('desktop-update-unavailable');
  if (!parseReleaseVersion(update.version) || !isTrustedReleaseAssetUrl(update.downloadUrl)) {
    throw new Error('invalid-update-package');
  }

  const unsubscribe = bridge.onUpdateProgress((percent) => onProgress?.(percent));
  try {
    const installerPath = await bridge.downloadUpdate(update.downloadUrl, update.assetName);
    await bridge.installUpdate(installerPath);
  } finally {
    unsubscribe();
  }
}
