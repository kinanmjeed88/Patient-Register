import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import {
  checkDesktopUpdate,
  desktopUpdatesAvailable,
  downloadAndInstallDesktopUpdate,
  type DesktopUpdate,
} from '@/platform/desktopUpdater';
import type { EchoBridge } from '@/platform/electronAdapter';

const BASE = 'https://github.com/kinanmjeed88/D.hassan/releases/download';
const installer = 'Echo Report Studio Setup 1.0.14.exe';
const installerUrl = `${BASE}/v1.0.14%2B27/${encodeURIComponent(installer)}`;

interface BridgeStub {
  bridge: EchoBridge;
  checkUpdate: ReturnType<typeof vi.fn>;
  downloadUpdate: ReturnType<typeof vi.fn>;
  installUpdate: ReturnType<typeof vi.fn>;
  unsubscribe: ReturnType<typeof vi.fn>;
  emitProgress: (percent: number | null) => void;
}

function installBridge(overrides: Partial<Record<keyof EchoBridge, unknown>> = {}): BridgeStub {
  let listener: ((percent: number | null) => void) | null = null;
  const unsubscribe = vi.fn(() => {
    listener = null;
  });
  const checkUpdate = vi.fn(async () => releasePayload());
  const downloadUpdate = vi.fn(
    async () => 'C:\\Users\\clinic\\AppData\\Local\\Temp\\echo-report-studio-updates\\setup.exe',
  );
  const installUpdate = vi.fn(async () => undefined);
  const bridge = {
    platform: 'desktop',
    saveExport: vi.fn(),
    saveBackup: vi.fn(),
    pickFile: vi.fn(),
    print: vi.fn(),
    readClipboardText: vi.fn(async () => ''),
    revealPath: vi.fn(),
    appVersion: vi.fn(async () => '1.0.14'),
    checkUpdate,
    downloadUpdate,
    installUpdate,
    onUpdateProgress: vi.fn((next: (percent: number | null) => void) => {
      listener = next;
      return unsubscribe;
    }),
    ...overrides,
  } as unknown as EchoBridge;
  window.echoBridge = bridge;
  return {
    bridge,
    checkUpdate: checkUpdate as unknown as ReturnType<typeof vi.fn>,
    downloadUpdate: downloadUpdate as unknown as ReturnType<typeof vi.fn>,
    installUpdate: installUpdate as unknown as ReturnType<typeof vi.fn>,
    unsubscribe: unsubscribe as unknown as ReturnType<typeof vi.fn>,
    emitProgress: (percent) => listener?.(percent),
  };
}

function releasePayload(version = 'v1.0.14+27') {
  return {
    tag_name: version,
    body: 'Formatted narrative and a signature line',
    assets: [
      { name: 'app-release.apk', browser_download_url: `${BASE}/${version}/app-release.apk` },
      { name: installer, browser_download_url: installerUrl },
      {
        name: 'Echo Report Studio 1.0.14.exe',
        browser_download_url: `${BASE}/${version}/Echo%20Report%20Studio%201.0.14.exe`,
      },
    ],
  };
}

describe('Windows in-app updates', () => {
  beforeEach(() => {
    vi.useRealTimers();
  });

  afterEach(() => {
    delete window.echoBridge;
  });

  it('is unavailable outside the packaged desktop shell', () => {
    expect(desktopUpdatesAvailable()).toBe(false);
    installBridge();
    expect(desktopUpdatesAvailable()).toBe(true);
  });

  it('reports a newer release with its Windows installer', async () => {
    const stub = installBridge();
    const update = await checkDesktopUpdate('1.0.13');

    expect(stub.checkUpdate).toHaveBeenCalledTimes(1);
    expect(update).toEqual<DesktopUpdate>({
      version: '1.0.14+27',
      assetName: installer,
      downloadUrl: installerUrl,
      notes: 'Formatted narrative and a signature line',
    });
  });

  it('stays quiet when the installed version is current or newer', async () => {
    installBridge();
    expect(await checkDesktopUpdate('1.0.14+27')).toBeNull();
    expect(await checkDesktopUpdate('1.0.15')).toBeNull();
    installBridge({ checkUpdate: vi.fn(async () => releasePayload('v1.0.14')) });
    expect(await checkDesktopUpdate('1.0.14+27')).toBeNull();
  });

  it('refuses a release whose metadata cannot be trusted', async () => {
    installBridge({ checkUpdate: vi.fn(async () => ({ tag_name: 'latest', assets: [] })) });
    await expect(checkDesktopUpdate('1.0.13')).rejects.toThrow('invalid-release-metadata');

    installBridge({ checkUpdate: vi.fn(async () => null) });
    expect(await checkDesktopUpdate('1.0.13')).toBeNull();
  });

  it('refuses to update from an untrusted download url', async () => {
    installBridge({
      checkUpdate: vi.fn(async () => ({
        tag_name: 'v1.0.14',
        assets: [
          {
            name: installer,
            browser_download_url: 'https://evil.example/Echo%20Report%20Studio%20Setup.exe',
          },
        ],
      })),
    });
    await expect(checkDesktopUpdate('1.0.13')).rejects.toThrow('untrusted-release-asset');
  });

  it('reports a release without a Windows installer', async () => {
    installBridge({
      checkUpdate: vi.fn(async () => ({
        tag_name: 'v1.0.14',
        assets: [
          {
            name: 'app-release.apk',
            browser_download_url: `${BASE}/v1.0.14/app-release.apk`,
          },
        ],
      })),
    });
    await expect(checkDesktopUpdate('1.0.13')).rejects.toThrow('release-installer-not-found');
  });

  it('rejects an unreadable installed version instead of nagging', async () => {
    installBridge();
    await expect(checkDesktopUpdate('dev')).rejects.toThrow('invalid-installed-version');
  });

  it('downloads, reports progress and launches the installer in the main process', async () => {
    const stub = installBridge();
    const update = await checkDesktopUpdate('1.0.13');
    const progress = vi.fn();
    const download = downloadAndInstallDesktopUpdate(update!, progress);

    stub.emitProgress(0);
    stub.emitProgress(42.5);
    stub.emitProgress(100);
    await download;

    expect(stub.downloadUpdate).toHaveBeenCalledWith(installerUrl, installer);
    expect(stub.installUpdate).toHaveBeenCalledWith(
      'C:\\Users\\clinic\\AppData\\Local\\Temp\\echo-report-studio-updates\\setup.exe',
    );
    expect(progress.mock.calls.map(([percent]) => percent)).toEqual([0, 42.5, 100]);
    // The subscription is always released, finished or failed.
    expect(stub.unsubscribe).toHaveBeenCalledTimes(1);
  });

  it('surfaces a failed download and still releases the listener', async () => {
    const stub = installBridge({
      downloadUpdate: vi.fn(async () => {
        throw new Error('download-failed');
      }),
    });
    const update = {
      version: '1.0.14',
      assetName: installer,
      downloadUrl: installerUrl,
      notes: '',
    };
    await expect(downloadAndInstallDesktopUpdate(update)).rejects.toThrow('download-failed');
    expect(stub.installUpdate).not.toHaveBeenCalled();
    expect(stub.unsubscribe).toHaveBeenCalledTimes(1);
  });

  it('never launches a package that was not validated', async () => {
    const stub = installBridge();
    const forged = {
      version: '1.0.14',
      assetName: 'setup.exe',
      downloadUrl: 'https://evil.example/setup.exe',
      notes: '',
    };
    await expect(downloadAndInstallDesktopUpdate(forged)).rejects.toThrow('invalid-update-package');
    expect(stub.downloadUpdate).not.toHaveBeenCalled();

    const unversioned = { ...forged, downloadUrl: installerUrl, version: 'latest' };
    await expect(downloadAndInstallDesktopUpdate(unversioned)).rejects.toThrow('invalid-update-package');
    expect(stub.downloadUpdate).not.toHaveBeenCalled();
  });

  it('explains that the browser build cannot self-update', async () => {
    await expect(
      downloadAndInstallDesktopUpdate({
        version: '1.0.14',
        assetName: installer,
        downloadUrl: installerUrl,
        notes: '',
      }),
    ).rejects.toThrow('desktop-update-unavailable');
    expect(await checkDesktopUpdate('1.0.13')).toBeNull();
  });
});
