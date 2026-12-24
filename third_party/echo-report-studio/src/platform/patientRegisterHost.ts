/**
 * Which Patient Register shell is serving this page, if any.
 *
 * The Echo page is one bundle served by three hosts: the Patient Register app on
 * Windows (loopback HTTP server), the Patient Register app on Android (asset
 * interceptor on a virtual HTTPS host) and no host at all (standalone Echo
 * Studio APK/Electron or a plain browser). The two Patient Register hosts mark
 * `<html>` with `data-patient-register-platform` BEFORE this app boots, so the
 * page knows which app it lives in without guessing from the user agent.
 *
 * The Windows mark is the only thing that selects the Windows editor layout for
 * a `browser`-kind platform (see {@link usesWindowsEditorLayout}).
 */

/** `dataset` key of `<html data-patient-register-platform="…">`. */
export const PATIENT_REGISTER_PLATFORM_DATASET_KEY = 'patientRegisterPlatform';

/** Value the Windows loopback server injects into the served entry page. */
export const PATIENT_REGISTER_PLATFORM_WINDOWS = 'windows';

/** Value the Android asset interceptor injects into the served entry page. */
export const PATIENT_REGISTER_PLATFORM_ANDROID = 'android';

export type PatientRegisterHost =
  typeof PATIENT_REGISTER_PLATFORM_WINDOWS | typeof PATIENT_REGISTER_PLATFORM_ANDROID;

export interface PatientRegisterHostEnvironment {
  readonly platformKind: 'browser' | 'android' | 'desktop';
  /** `<html data-patient-register-platform>`, i.e. `document.documentElement.dataset.patientRegisterPlatform`. */
  readonly hostMarker?: string | null;
}

/** The Patient Register shell named by the marker, or `null` when absent/unknown. */
export function patientRegisterHostFromMarker(marker: string | null | undefined): PatientRegisterHost | null {
  if (marker === PATIENT_REGISTER_PLATFORM_WINDOWS || marker === PATIENT_REGISTER_PLATFORM_ANDROID)
    return marker;
  return null;
}

/** The Patient Register shell named by the marker on the current document, if any. */
export function readPatientRegisterHost(): PatientRegisterHost | null {
  if (typeof document === 'undefined') return null;
  return patientRegisterHostFromMarker(
    document.documentElement.dataset[PATIENT_REGISTER_PLATFORM_DATASET_KEY],
  );
}

/**
 * The side-rail editor — every control in one side column, the sheet in the
 * rest of the window — is for the WINDOWS program only.
 *
 * The owner of the app asked for exactly that on 2026-12-24 («التعديل الأخير
 * يخص برنامج الوندوز فقط الاندرويد يبقى كما هو»): Android keeps the editor it
 * had before the rail (horizontal top bar + horizontal action bar above the
 * sheet). So the rail is selected by exactly two things:
 *
 *  - the Electron desktop build of Echo Studio (`desktop`), and
 *  - the Windows Patient Register shell, which serves the page from its loopback
 *    server and marks it `data-patient-register-platform="windows"`. The
 *    Windows WebView otherwise reports the same `browser` platform kind as a
 *    plain browser, so the mark is the only reliable signal.
 *
 * Android never gets the rail. The Android program is marked `android` by the
 * asset interceptor, and the Capacitor Android runtime reports the `android`
 * platform kind — either one is enough to keep the old layout, whatever else
 * the document carries. A plain browser and the standalone Echo Studio are not
 * the Windows program either: they keep the editor layout they had before the
 * Windows rail.
 */
export function usesWindowsEditorLayout({
  platformKind,
  hostMarker,
}: PatientRegisterHostEnvironment): boolean {
  if (platformKind === 'android' || hostMarker === PATIENT_REGISTER_PLATFORM_ANDROID) return false;
  return platformKind === 'desktop' || hostMarker === PATIENT_REGISTER_PLATFORM_WINDOWS;
}
