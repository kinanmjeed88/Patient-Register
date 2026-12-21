import { act, renderHook, waitFor } from '@testing-library/react';
import { beforeEach, describe, expect, it, vi } from 'vitest';

const mocks = vi.hoisted(() => ({
  checkAndroidUpdate: vi.fn(),
  downloadAndInstallAndroidUpdate: vi.fn(),
  checkDesktopUpdate: vi.fn(),
  downloadAndInstallDesktopUpdate: vi.fn(),
}));

vi.mock('@/platform/androidUpdater', () => ({
  checkAndroidUpdate: mocks.checkAndroidUpdate,
  downloadAndInstallAndroidUpdate: mocks.downloadAndInstallAndroidUpdate,
}));
vi.mock('@/platform/desktopUpdater', () => ({
  checkDesktopUpdate: mocks.checkDesktopUpdate,
  downloadAndInstallDesktopUpdate: mocks.downloadAndInstallDesktopUpdate,
}));

import { useAppUpdate } from '@/ui/hooks/useAppUpdate';
import { useRuntimeVersion } from '@/ui/hooks/useRuntimeVersion';
import { APP_VERSION } from '@/ui/hooks/useStudio';
import type { PlatformAdapter } from '@/platform/types';

const androidUpdate = {
  version: '1.0.14+27',
  apkUrl: 'https://github.com/kinanmjeed88/D.hassan/releases/download/v1.0.14%2B27/app-release.apk',
  apkName: 'app-release.apk',
  notes: 'Signed APK',
};

const desktopUpdate = {
  version: '1.0.14+27',
  assetName: 'Echo Report Studio Setup 1.0.14.exe',
  downloadUrl:
    'https://github.com/kinanmjeed88/D.hassan/releases/download/v1.0.14%2B27/Echo%20Report%20Studio%20Setup%201.0.14.exe',
  notes: 'Signed installer',
};

beforeEach(() => {
  vi.clearAllMocks();
  mocks.checkAndroidUpdate.mockResolvedValue(null);
  mocks.checkDesktopUpdate.mockResolvedValue(null);
  mocks.downloadAndInstallAndroidUpdate.mockResolvedValue(undefined);
  mocks.downloadAndInstallDesktopUpdate.mockResolvedValue(undefined);
});

describe('useAppUpdate', () => {
  it('offers updates only in the two packaged shells', async () => {
    const browser = renderHook(() =>
      useAppUpdate({ platformKind: 'browser', currentVersion: '1.0.13', language: 'en' }),
    );
    expect(browser.result.current.canCheck).toBe(false);
    await act(async () => {
      await browser.result.current.check();
    });
    expect(mocks.checkAndroidUpdate).not.toHaveBeenCalled();
    expect(mocks.checkDesktopUpdate).not.toHaveBeenCalled();

    const android = renderHook(() =>
      useAppUpdate({ platformKind: 'android', currentVersion: '1.0.13', language: 'en' }),
    );
    expect(android.result.current.canCheck).toBe(true);
  });

  it('finds a newer release quietly on start-up', async () => {
    mocks.checkDesktopUpdate.mockResolvedValue(desktopUpdate);
    const { result } = renderHook(() =>
      useAppUpdate({ platformKind: 'desktop', currentVersion: '1.0.13', language: 'en' }),
    );

    await waitFor(() => expect(result.current.update).not.toBeNull());
    expect(mocks.checkDesktopUpdate).toHaveBeenCalledWith('1.0.13');
    expect(result.current.update).toMatchObject({ kind: 'desktop', version: '1.0.14+27' });
    // The startup check never shows an error state on the same screen.
    expect(result.current.error).toBeNull();
  });

  it('says the app is up to date when a manual check finds nothing', async () => {
    const { result } = renderHook(() =>
      useAppUpdate({ platformKind: 'android', currentVersion: '1.0.13', language: 'en' }),
    );
    await waitFor(() => expect(mocks.checkAndroidUpdate).toHaveBeenCalled());

    await act(async () => {
      await result.current.check();
    });
    expect(result.current.update).toBeNull();
    expect(result.current.message).toBe('The app is up to date.');
    expect(result.current.checking).toBe(false);
  });

  it('speaks Arabic to an Arabic clinician', async () => {
    const { result } = renderHook(() =>
      useAppUpdate({ platformKind: 'desktop', currentVersion: '1.0.13', language: 'ar' }),
    );
    await waitFor(() => expect(mocks.checkDesktopUpdate).toHaveBeenCalled());
    await act(async () => {
      await result.current.check();
    });
    expect(result.current.message).toBe('التطبيق محدّث إلى أحدث إصدار.');
  });

  it('reports a failed check without pretending an update exists', async () => {
    mocks.checkAndroidUpdate.mockRejectedValue(new Error('release-check-failed:503'));
    const { result } = renderHook(() =>
      useAppUpdate({ platformKind: 'android', currentVersion: '1.0.13', language: 'en' }),
    );
    await waitFor(() => expect(mocks.checkAndroidUpdate).toHaveBeenCalled());

    await act(async () => {
      await result.current.check();
    });
    expect(result.current.update).toBeNull();
    expect(result.current.message).toContain('Could not check for updates');
    expect(result.current.checking).toBe(false);
  });

  it('installs an Android update through the Android installer', async () => {
    mocks.checkAndroidUpdate.mockResolvedValue(androidUpdate);
    const { result } = renderHook(() =>
      useAppUpdate({ platformKind: 'android', currentVersion: '1.0.13', language: 'en' }),
    );
    await waitFor(() => expect(result.current.update).not.toBeNull());
    expect(result.current.update).toMatchObject({ kind: 'android' });

    await act(async () => {
      await result.current.install();
    });
    expect(mocks.downloadAndInstallAndroidUpdate).toHaveBeenCalledWith(androidUpdate, expect.any(Function));
    expect(mocks.downloadAndInstallDesktopUpdate).not.toHaveBeenCalled();
    expect(result.current.update).toBeNull();
    expect(result.current.installing).toBe(false);
  });

  it('installs a Windows update through the desktop updater', async () => {
    mocks.checkDesktopUpdate.mockResolvedValue(desktopUpdate);
    const { result } = renderHook(() =>
      useAppUpdate({ platformKind: 'desktop', currentVersion: '1.0.13', language: 'en' }),
    );
    await waitFor(() => expect(result.current.update).not.toBeNull());

    await act(async () => {
      await result.current.install();
    });
    expect(mocks.downloadAndInstallDesktopUpdate).toHaveBeenCalledWith(desktopUpdate, expect.any(Function));
    expect(mocks.downloadAndInstallAndroidUpdate).not.toHaveBeenCalled();
    expect(result.current.update).toBeNull();
  });

  it('tracks the download progress reported by the platform', async () => {
    mocks.checkDesktopUpdate.mockResolvedValue(desktopUpdate);
    let report: ((percent: number | null) => void) | null = null;
    mocks.downloadAndInstallDesktopUpdate.mockImplementation(async (_update, onProgress) => {
      report = onProgress as (percent: number | null) => void;
      report(35);
    });

    const { result } = renderHook(() =>
      useAppUpdate({ platformKind: 'desktop', currentVersion: '1.0.13', language: 'en' }),
    );
    await waitFor(() => expect(result.current.update).not.toBeNull());

    await act(async () => {
      const install = result.current.install();
      await install;
    });
    expect(report).not.toBeNull();
    // Progress is kept for the final state of the dialog rather than reset.
    expect(result.current.progress).toBe(35);
  });

  it('translates each platform failure into advice', async () => {
    const cases: [string, RegExp][] = [
      ['native-installer-unavailable', /one-time APK installation/],
      ['install-permission-denied', /Enable installs for this app/],
      ['untrusted-release-asset', /not trusted and was not downloaded/],
      ['desktop-update-unavailable', /installed Windows build only/],
      ['install-download-failed', /Could not download the update/],
    ];

    for (const [reason, expected] of cases) {
      vi.clearAllMocks();
      mocks.checkDesktopUpdate.mockResolvedValue(desktopUpdate);
      mocks.downloadAndInstallDesktopUpdate.mockRejectedValue(new Error(reason));

      const { result, unmount } = renderHook(() =>
        useAppUpdate({ platformKind: 'desktop', currentVersion: '1.0.13', language: 'en' }),
      );
      await waitFor(() => expect(result.current.update).not.toBeNull());
      await act(async () => {
        await result.current.install();
      });
      expect(result.current.error).toMatch(expected);
      expect(result.current.installing).toBe(false);
      unmount();
    }
  });

  it('dismisses an offered update and its error', async () => {
    mocks.checkAndroidUpdate.mockResolvedValue(androidUpdate);
    mocks.downloadAndInstallAndroidUpdate.mockRejectedValue(new Error('install-download-failed'));
    const { result } = renderHook(() =>
      useAppUpdate({ platformKind: 'android', currentVersion: '1.0.13', language: 'en' }),
    );
    await waitFor(() => expect(result.current.update).not.toBeNull());
    await act(async () => {
      await result.current.install();
    });
    expect(result.current.error).not.toBeNull();

    act(() => {
      result.current.dismiss();
    });
    expect(result.current.update).toBeNull();
    expect(result.current.error).toBeNull();
  });

  it('ignores a re-entrant check while one is running', async () => {
    let release: (() => void) | null = null;
    mocks.checkAndroidUpdate.mockImplementation(
      () =>
        new Promise((resolve) => {
          release = () => resolve(null);
        }),
    );
    const { result } = renderHook(() =>
      useAppUpdate({ platformKind: 'android', currentVersion: '1.0.13', language: 'en' }),
    );
    await waitFor(() => expect(mocks.checkAndroidUpdate).toHaveBeenCalled());

    await act(async () => {
      void result.current.check();
    });
    await act(async () => {
      void result.current.check();
    });
    // Start-up check plus a single manual check: the second click is dropped.
    expect(mocks.checkAndroidUpdate.mock.calls.length).toBeLessThanOrEqual(2);
    await act(async () => {
      release?.();
    });
  });

  it('never checks twice when the shell cannot update', async () => {
    const { result } = renderHook(() =>
      useAppUpdate({ platformKind: 'browser', currentVersion: '1.0.13', language: 'en' }),
    );
    await act(async () => {
      await result.current.check();
      await result.current.install();
    });
    expect(result.current.update).toBeNull();
    expect(result.current.message).toBeNull();
    expect(mocks.downloadAndInstallAndroidUpdate).not.toHaveBeenCalled();
    expect(mocks.downloadAndInstallDesktopUpdate).not.toHaveBeenCalled();
  });
});

describe('useRuntimeVersion', () => {
  const adapter = (appVersion?: () => Promise<string>): PlatformAdapter =>
    ({
      kind: 'desktop',
      saveExport: vi.fn(),
      saveBackup: vi.fn(),
      print: vi.fn(),
      pickFile: vi.fn(),
      appVersion,
    }) as unknown as PlatformAdapter;

  it('reports the installed desktop version', async () => {
    const { result } = renderHook(() => useRuntimeVersion(adapter(async () => '1.0.14')));
    await waitFor(() => expect(result.current).toBe('1.0.14'));
  });

  it('falls back to the bundled version when the shell cannot answer', async () => {
    const noReader = renderHook(() => useRuntimeVersion(adapter()));
    expect(noReader.result.current).toBe(APP_VERSION);

    const failing = renderHook(() =>
      useRuntimeVersion(
        adapter(async () => {
          throw new Error('ipc-failed');
        }),
      ),
    );
    await act(async () => undefined);
    expect(failing.result.current).toBe(APP_VERSION);
  });

  it('ignores an empty answer from the shell', async () => {
    const { result } = renderHook(() => useRuntimeVersion(adapter(async () => '   ')));
    await act(async () => undefined);
    expect(result.current).toBe(APP_VERSION);
  });
});
