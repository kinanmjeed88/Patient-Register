import { BrowserAdapter } from './browserAdapter';
import { CapacitorAdapter } from './capacitorAdapter';
import { ElectronAdapter, getBridge } from './electronAdapter';
import type { PlatformAdapter } from './types';

export * from './types';
export { exportFileName, backupFileName } from './fileName';

let cached: PlatformAdapter | null = null;

/**
 * Resolves the adapter for the current shell, most specific first:
 * Electron → Capacitor Android → plain browser.
 */
export function getPlatform(): PlatformAdapter {
  if (cached) return cached;
  const bridge = getBridge();
  if (bridge) {
    cached = new ElectronAdapter(bridge);
  } else if (CapacitorAdapter.isAvailable()) {
    cached = new CapacitorAdapter();
  } else {
    cached = new BrowserAdapter();
  }
  return cached;
}

/** Test seam. */
export function setPlatform(adapter: PlatformAdapter | null): void {
  cached = adapter;
}
