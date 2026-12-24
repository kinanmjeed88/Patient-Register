import { describe, expect, it } from 'vitest';
import {
  PATIENT_REGISTER_PLATFORM_ANDROID,
  PATIENT_REGISTER_PLATFORM_WINDOWS,
  patientRegisterHostFromMarker,
  readPatientRegisterHost,
  usesWindowsEditorLayout,
} from '@/platform/patientRegisterHost';

/**
 * The side-rail editor belongs to the WINDOWS program only. The owner of the
 * app asked for exactly that on 2026-12-24 («التعديل الأخير يخص برنامج
 * الوندوز فقط الاندرويد يبقى كما هو»). These tests pin the rule down, and in
 * particular that no kind of Android — real, spoofed or merely pretended —
 * can end up with the Windows layout.
 */
describe('usesWindowsEditorLayout', () => {
  it('is true for the Patient Register Windows shell, which marks the served page', () => {
    expect(usesWindowsEditorLayout({ platformKind: 'browser', hostMarker: 'windows' })).toBe(true);
  });

  it('is true for the Electron desktop build', () => {
    expect(usesWindowsEditorLayout({ platformKind: 'desktop' })).toBe(true);
    expect(usesWindowsEditorLayout({ platformKind: 'desktop', hostMarker: null })).toBe(true);
  });

  it('is false for the Android app (Capacitor adapter and the Android host mark)', () => {
    expect(usesWindowsEditorLayout({ platformKind: 'android' })).toBe(false);
    expect(usesWindowsEditorLayout({ platformKind: 'android', hostMarker: 'android' })).toBe(false);
    // Android never gets the Windows layout, whatever else it claims.
    expect(usesWindowsEditorLayout({ platformKind: 'android', hostMarker: 'windows' })).toBe(false);
  });

  it('is false for a page served by the Android asset interceptor, even when its platform kind is unknown', () => {
    // Defence in depth: the interceptor's mark wins over anything else.
    expect(usesWindowsEditorLayout({ platformKind: 'browser', hostMarker: 'android' })).toBe(false);
    expect(usesWindowsEditorLayout({ platformKind: 'desktop', hostMarker: 'android' })).toBe(false);
  });

  it('is false for a plain browser and for the standalone Echo Studio (no host mark)', () => {
    expect(usesWindowsEditorLayout({ platformKind: 'browser' })).toBe(false);
    expect(usesWindowsEditorLayout({ platformKind: 'browser', hostMarker: null })).toBe(false);
  });

  it('ignores unknown or malformed marks instead of guessing', () => {
    for (const marker of ['Windows', 'WINDOWS', 'windows ', ' win', 'win32', 'desktop', '', 'browser']) {
      expect(usesWindowsEditorLayout({ platformKind: 'browser', hostMarker: marker })).toBe(false);
    }
  });
});

describe('Patient Register host marker', () => {
  it('names the two Patient Register shells and nothing else', () => {
    expect(patientRegisterHostFromMarker(PATIENT_REGISTER_PLATFORM_WINDOWS)).toBe('windows');
    expect(patientRegisterHostFromMarker(PATIENT_REGISTER_PLATFORM_ANDROID)).toBe('android');
    for (const marker of [undefined, null, '', 'Windows', 'ios', 'patient-register-windows']) {
      expect(patientRegisterHostFromMarker(marker)).toBeNull();
    }
  });

  it('reads the mark the host wrote on <html>', () => {
    const root = document.documentElement;
    try {
      delete root.dataset.patientRegisterPlatform;
      expect(readPatientRegisterHost()).toBeNull();

      root.dataset.patientRegisterPlatform = 'windows';
      expect(readPatientRegisterHost()).toBe('windows');

      root.dataset.patientRegisterPlatform = 'android';
      expect(readPatientRegisterHost()).toBe('android');

      root.dataset.patientRegisterPlatform = 'something-else';
      expect(readPatientRegisterHost()).toBeNull();
    } finally {
      delete root.dataset.patientRegisterPlatform;
    }
  });
});
