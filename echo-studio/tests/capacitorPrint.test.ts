vi.hoisted(() => vi.resetModules());
import { describe, expect, it, vi } from 'vitest';

const mocks = vi.hoisted(() => ({
  print: vi.fn(async (_options: { jobName: string }) => {}),
}));

vi.mock('@capacitor/core', () => ({
  Capacitor: {
    isNativePlatform: () => true,
    getPlatform: () => 'android',
  },
  registerPlugin: (name: string) => (name === 'EchoPrint' ? { print: mocks.print } : {}),
}));

vi.mock('@capacitor/filesystem', () => ({
  Filesystem: {
    mkdir: vi.fn(async () => ({})),
    writeFile: vi.fn(async () => ({ uri: 'file://saved' })),
  },
  Directory: { Documents: 'DOCUMENTS' },
  Encoding: { UTF8: 'utf8' },
}));

import { CapacitorAdapter } from '@/platform/capacitorAdapter';

describe('CapacitorAdapter.print', () => {
  it('opens Android’s print service through the bundled plugin', async () => {
    mocks.print.mockClear();
    const windowPrint = vi.spyOn(window, 'print').mockImplementation(() => undefined);

    await new CapacitorAdapter().print();

    // The printer list lives in the platform print service, not in WebView.
    expect(mocks.print).toHaveBeenCalledWith({ jobName: 'Echo Report' });
    expect(windowPrint).not.toHaveBeenCalled();
  });

  it('falls back to the browser print path when the plugin is unavailable', async () => {
    mocks.print.mockRejectedValueOnce(new Error('plugin missing'));
    const windowPrint = vi.spyOn(window, 'print').mockImplementation(() => {
      window.dispatchEvent(new Event('beforeprint'));
    });

    await new CapacitorAdapter().print();

    expect(windowPrint).toHaveBeenCalledOnce();
  });
});
