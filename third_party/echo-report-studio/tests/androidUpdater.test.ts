const { updaterMocks, capacitorMocks, filesystemMocks, installerMocks } = vi.hoisted(() => ({
  updaterMocks: {
    notifyAppReady: vi.fn(async () => undefined),
    getBuiltinVersion: vi.fn(async () => ({ version: '1.0.3' })),
    download: vi.fn(async () => ({ id: 'bundle-1' })),
    set: vi.fn(async () => undefined),
  },
  capacitorMocks: {
    isNativePlatform: vi.fn(() => true),
    isPluginAvailable: vi.fn(() => true),
    getPlatform: vi.fn(() => 'android'),
  },
  filesystemMocks: {
    addListener: vi.fn(async (_event: string, _listener: (event: unknown) => void) => ({ remove: vi.fn() })),
    downloadFile: vi.fn(async () => ({ path: 'echo-report-1.0.4+57.apk' })),
  },
  installerMocks: {
    installApk: vi.fn(async () => undefined),
  },
}));

vi.mock('@capgo/capacitor-updater', () => ({
  CapacitorUpdater: updaterMocks,
}));
vi.mock('@capacitor/core', () => ({
  Capacitor: capacitorMocks,
}));
vi.mock('@capacitor/filesystem', () => ({
  Directory: { Cache: 'CACHE' },
  Filesystem: filesystemMocks,
}));
vi.mock('@echo-report/android-apk-installer', () => ({
  ApkInstaller: installerMocks,
}));

import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import {
  checkAndroidUpdate,
  compareVersions,
  downloadAndInstallAndroidUpdate,
} from '@/platform/androidUpdater';

const releaseUrl = 'https://github.com/kinanmjeed88/D.hassan/releases/download/v1.0.4%2B57/app-release.apk';

function release(tag_name = 'v1.0.4+57') {
  return {
    tag_name,
    assets: [{ name: 'app-release.apk', browser_download_url: releaseUrl }],
  };
}

describe('Android in-app updates', () => {
  beforeEach(() => {
    capacitorMocks.isNativePlatform.mockReturnValue(true);
    capacitorMocks.getPlatform.mockReturnValue('android');
    updaterMocks.notifyAppReady.mockResolvedValue(undefined);
    updaterMocks.getBuiltinVersion.mockResolvedValue({ version: '1.0.3' });
    updaterMocks.download.mockResolvedValue({ id: 'bundle-1' });
    updaterMocks.set.mockResolvedValue(undefined);
    capacitorMocks.isPluginAvailable.mockReturnValue(true);
    filesystemMocks.addListener.mockResolvedValue({ remove: vi.fn() });
    filesystemMocks.downloadFile.mockResolvedValue({ path: 'echo-report-1.0.4+57.apk' });
    installerMocks.installApk.mockResolvedValue(undefined);
  });

  afterEach(() => {
    vi.unstubAllGlobals();
  });

  it('checks latest GitHub release and returns the named bundle when newer', async () => {
    const fetchMock = vi.fn(async () => Response.json(release()));
    vi.stubGlobal('fetch', fetchMock);

    await expect(checkAndroidUpdate('1.0.3')).resolves.toEqual({
      version: '1.0.4+57',
      downloadUrl: releaseUrl,
    });
    expect(updaterMocks.notifyAppReady).toHaveBeenCalledOnce();
    expect(updaterMocks.getBuiltinVersion).toHaveBeenCalledOnce();
    expect(fetchMock).toHaveBeenCalledWith(
      'https://api.github.com/repos/kinanmjeed88/D.hassan/releases/latest',
      expect.objectContaining({ cache: 'no-store' }),
    );
  });

  it('compares against the native APK version even when the web bundle is already current', async () => {
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => Response.json(release('v1.0.4+57'))),
    );
    updaterMocks.getBuiltinVersion.mockResolvedValue({ version: '1.0' });
    await expect(checkAndroidUpdate('1.0.4+57')).resolves.toMatchObject({ version: '1.0.4+57' });
  });

  it('finds a release build when the APK version omits its run number', async () => {
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => Response.json(release('v1.0.3+7'))),
    );
    await expect(checkAndroidUpdate('1.0.3')).resolves.toMatchObject({ version: '1.0.3+7' });
    updaterMocks.getBuiltinVersion.mockResolvedValue({ version: '1.0.3+7' });
    await expect(checkAndroidUpdate('1.0.3+7')).resolves.toBeNull();
  });

  it('treats stable releases as newer than prereleases', async () => {
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => Response.json(release('v1.1.0'))),
    );
    await expect(checkAndroidUpdate('1.1.0-rc.2')).resolves.toMatchObject({ version: '1.1.0' });
  });

  it('ignores non-Android builds', async () => {
    capacitorMocks.getPlatform.mockReturnValue('web');
    const fetchMock = vi.fn();
    vi.stubGlobal('fetch', fetchMock);
    await expect(checkAndroidUpdate('1.0.0')).resolves.toBeNull();
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it('rejects an asset URL outside this repository releases', async () => {
    const payload = release();
    payload.assets[0]!.browser_download_url = 'https://attacker.invalid/update.zip';
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => Response.json(payload)),
    );
    await expect(checkAndroidUpdate('1.0.0')).rejects.toThrow('untrusted-release-asset');
  });

  it('reports a broken release without an APK instead of falsely showing the app as current', async () => {
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => Response.json({ tag_name: 'v1.0.4', assets: [] })),
    );
    await expect(checkAndroidUpdate('1.0.3')).rejects.toThrow('release-apk-not-found');
  });

  it('fails when GitHub returns an HTTP error', async () => {
    vi.stubGlobal(
      'fetch',
      vi.fn(async () => new Response('{}', { status: 503 })),
    );
    await expect(checkAndroidUpdate('1.0.0')).rejects.toThrow('release-check-failed:503');
  });

  it('downloads the APK in the app cache and invokes the Android installer', async () => {
    await downloadAndInstallAndroidUpdate({ version: '1.0.4+57', downloadUrl: releaseUrl });
    expect(filesystemMocks.downloadFile).toHaveBeenCalledWith({
      url: releaseUrl,
      path: 'echo-report-1.0.4+57.apk',
      directory: 'CACHE',
      progress: true,
    });
    expect(installerMocks.installApk).toHaveBeenCalledWith({ fileName: 'echo-report-1.0.4+57.apk' });
  });

  it('refuses untrusted APK URLs before starting a download', async () => {
    await expect(
      downloadAndInstallAndroidUpdate({
        version: '1.0.4',
        downloadUrl: 'https://attacker.invalid/app-release.apk',
      }),
    ).rejects.toThrow('invalid-update-package');
    expect(filesystemMocks.downloadFile).not.toHaveBeenCalled();
    expect(installerMocks.installApk).not.toHaveBeenCalled();
  });

  it('requires the APK installer native capability before downloading', async () => {
    capacitorMocks.isPluginAvailable.mockReturnValue(false);
    await expect(
      downloadAndInstallAndroidUpdate({ version: '1.0.4', downloadUrl: releaseUrl }),
    ).rejects.toThrow('native-installer-unavailable');
    expect(filesystemMocks.downloadFile).not.toHaveBeenCalled();
  });
});

describe('semantic update version comparison', () => {
  it('orders release build metadata while treating an unnumbered version as older', () => {
    expect(compareVersions('1.2.3+21', '1.2.3+15')).toBeGreaterThan(0);
    expect(compareVersions('1.2.3+15', '1.2.3')).toBeGreaterThan(0);
    expect(compareVersions('1.2.3+15', '1.2.3+15')).toBe(0);
  });

  it('orders release candidates before the stable release', () => {
    expect(compareVersions('1.2.3', '1.2.3-rc.9')).toBeGreaterThan(0);
    expect(compareVersions('1.2.3-rc.10', '1.2.3-rc.9')).toBeGreaterThan(0);
  });

  it('orders numeric prerelease identifiers before text identifiers', () => {
    expect(compareVersions('1.2.3-1', '1.2.3-alpha')).toBeLessThan(0);
  });
});
