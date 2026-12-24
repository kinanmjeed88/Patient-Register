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

/**
 * Forgets the adapter resolved for the current page.
 *
 * The browser resolves it once, per page load, from what the host injected
 * before the app booted (the Electron bridge, the Capacitor runtime). A page
 * that is mounted again in the same realm has to resolve it again, otherwise
 * it would keep serving the first page's shell — the test harness that boots
 * one real bundle as the Windows page, then as the Android page, needs exactly
 * that. The app itself never calls this: a loaded page never changes its shell.
 */
export function resetPlatformCache(): void {
  cached = null;
}
export {
  PATIENT_REGISTER_PLATFORM_ANDROID,
  PATIENT_REGISTER_PLATFORM_DATASET_KEY,
  PATIENT_REGISTER_PLATFORM_WINDOWS,
  patientRegisterHostFromMarker,
  readPatientRegisterHost,
  usesWindowsEditorLayout,
} from './patientRegisterHost';
export type { PatientRegisterHost, PatientRegisterHostEnvironment } from './patientRegisterHost';
