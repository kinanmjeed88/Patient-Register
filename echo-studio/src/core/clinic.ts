/**
 * Clinic / doctor identity printed on every report.
 *
 * The values are *defaults*: the clinician edits them in Settings and the chosen
 * profile is persisted with the rest of the settings (and therefore included in
 * backups). Nothing below is hard-coded inside the renderers — the canvas sheet,
 * the PNG export and the Word writer all read this object.
 */

export type ClinicLogoMimeType = 'image/png' | 'image/jpeg';

/** Raster identity mark printed above the header block. */
export interface ClinicLogo {
  readonly mimeType: ClinicLogoMimeType;
  /** Base64 payload, without the `data:` URL prefix. */
  readonly data: string;
  /** Intrinsic pixel size of the source image; used to keep the aspect ratio. */
  readonly width: number;
  readonly height: number;
}

export interface ClinicProfile {
  /** Line above the doctor's name ("الدكتور"). */
  readonly doctorTitle: string;
  /** Doctor's name. */
  readonly doctorName: string;
  /** Specialty line under the name. */
  readonly specialty: string;
  /** Board / degree line under the specialty. */
  readonly boardLine: string;
  /** Title of the study ("Echocardiography Report"). */
  readonly reportTitle: string;
  /** Optional logo / icon; `null` prints the text-only header of the template. */
  readonly logo: ClinicLogo | null;
}

/**
 * The profile measured from the signed reference sheet
 * (`assets/reference/template.png`). Used until the clinician customises it and
 * as the per-field fallback when a stored profile is incomplete.
 */
export const DEFAULT_CLINIC_PROFILE: ClinicProfile = {
  doctorTitle: 'الدكتور',
  doctorName: 'حسن علي عجيل الجبوري',
  specialty: 'اختصاص دقيق بأمراض القلب وقسطرة الشرايين',
  boardLine: 'F.I.B.M.S.(Cardiol.) - CABM(Med.) - M.B.Ch.B.',
  reportTitle: 'Echocardiography Report',
  logo: null,
};

/**
 * The name printed before the surname was added.
 *
 * The signed wording gained "الجبوري"; any stored profile still carrying the
 * short form is migrated to the complete name on load, so every report — old
 * or new — prints the corrected signature without the clinician re-typing it.
 */
export const LEGACY_DOCTOR_NAME = 'حسن علي عجيل';

/** Longest text field accepted for the identity block (printed, not stored raw). */
export const CLINIC_TEXT_MAX = 120;

/** Hard ceiling for the embedded logo (base64 characters ≈ 1.5 MB decoded). */
export const CLINIC_LOGO_MAX_CHARS = 2_200_000;

/** Smallest useful logo; anything below is rejected as a mis-picked file. */
export const CLINIC_LOGO_MIN_WIDTH = 16;

const MIME_TYPES: readonly ClinicLogoMimeType[] = ['image/png', 'image/jpeg'];
const BASE64_PATTERN = /^[A-Za-z0-9+/]+={0,2}$/;

/** `ClinicLogo` → an `img`-safe data URL. */
export function clinicLogoDataUrl(logo: ClinicLogo): string {
  return `data:${logo.mimeType};base64,${logo.data}`;
}

/** Decodes a base64 payload (no `data:` prefix) into bytes. */
export function decodeBase64(data: string): Uint8Array {
  const binary = atob(data);
  const bytes = new Uint8Array(binary.length);
  for (let index = 0; index < binary.length; index += 1) {
    bytes[index] = binary.charCodeAt(index);
  }
  return bytes;
}

/** Decodes the logo payload for binary consumers (image encoders). */
export function clinicLogoBytes(logo: ClinicLogo): Uint8Array {
  return decodeBase64(logo.data);
}

/**
 * Intrinsic pixel size read straight from the file header.
 *
 * Reading PNG's `IHDR` and JPEG's `SOFn` markers avoids a decode round-trip: the
 * size is known synchronously, in every environment (no `Image`, no canvas), and
 * an unusable payload is rejected before it is ever stored.
 */
export function readImageSize(bytes: Uint8Array): { width: number; height: number } | null {
  // PNG: 89 50 4E 47 0D 0A 1A 0A then a 4-byte length, "IHDR", width, height.
  if (
    bytes.length >= 24 &&
    bytes[0] === 0x89 &&
    bytes[1] === 0x50 &&
    bytes[2] === 0x4e &&
    bytes[3] === 0x47 &&
    bytes[12] === 0x49 &&
    bytes[13] === 0x48 &&
    bytes[14] === 0x44 &&
    bytes[15] === 0x52
  ) {
    const width = readUint32(bytes, 16);
    const height = readUint32(bytes, 20);
    return width > 0 && height > 0 ? { width, height } : null;
  }

  // JPEG: SOI, then marker segments; a start-of-frame carries the dimensions.
  if (bytes.length > 4 && bytes[0] === 0xff && bytes[1] === 0xd8) {
    let offset = 2;
    while (offset + 9 < bytes.length) {
      if (bytes[offset] !== 0xff) {
        offset += 1;
        continue;
      }
      const marker = bytes[offset + 1] ?? 0;
      // Standalone markers (RSTn, SOI, TEM) carry no length field.
      if (marker === 0xd8 || marker === 0x01 || (marker >= 0xd0 && marker <= 0xd7)) {
        offset += 2;
        continue;
      }
      const length = ((bytes[offset + 2] ?? 0) << 8) | (bytes[offset + 3] ?? 0);
      if (length < 2) return null;
      const isStartOfFrame =
        marker >= 0xc0 && marker <= 0xcf && marker !== 0xc4 && marker !== 0xc8 && marker !== 0xcc;
      if (isStartOfFrame) {
        const height = ((bytes[offset + 5] ?? 0) << 8) | (bytes[offset + 6] ?? 0);
        const width = ((bytes[offset + 7] ?? 0) << 8) | (bytes[offset + 8] ?? 0);
        return width > 0 && height > 0 ? { width, height } : null;
      }
      offset += 2 + length;
    }
  }

  return null;
}

function readUint32(bytes: Uint8Array, offset: number): number {
  return (
    (bytes[offset] ?? 0) * 0x1000000 +
    (((bytes[offset + 1] ?? 0) << 16) | ((bytes[offset + 2] ?? 0) << 8) | (bytes[offset + 3] ?? 0))
  );
}

/** Trims and caps a free-text identity line. */
function text(value: unknown, fallback: string): string {
  if (typeof value !== 'string') return fallback;
  const cleaned = value.replace(/\s+/g, ' ').trim();
  if (cleaned === '') return fallback;
  return cleaned.slice(0, CLINIC_TEXT_MAX);
}

/** Defensive parse of one logo record; returns `null` for anything unusable. */
export function normaliseLogo(input: unknown): ClinicLogo | null {
  if (typeof input !== 'object' || input === null) return null;
  const record = input as Record<string, unknown>;
  const mimeType = record['mimeType'];
  const data = record['data'];
  const width = Number(record['width']);
  const height = Number(record['height']);
  if (!MIME_TYPES.includes(mimeType as ClinicLogoMimeType)) return null;
  if (typeof data !== 'string' || data === '') return null;
  if (data.length > CLINIC_LOGO_MAX_CHARS) return null;
  const payload = data.replace(/^data:[^,]+,/, '').replace(/\s+/g, '');
  if (!BASE64_PATTERN.test(payload)) return null;
  if (!Number.isFinite(width) || !Number.isFinite(height)) return null;
  if (width < CLINIC_LOGO_MIN_WIDTH || height < CLINIC_LOGO_MIN_WIDTH) return null;
  if (width > 10_000 || height > 10_000) return null;
  return {
    mimeType: mimeType as ClinicLogoMimeType,
    data: payload,
    width: Math.round(width),
    height: Math.round(height),
  };
}

/**
 * Merges untrusted persisted values over the defaults.
 *
 * A missing/blank line falls back to the signed template's wording, so a report
 * can never be printed with an empty identity block. The pre-surname name is
 * migrated to the complete signed name for the same reason.
 */
export function normaliseClinicProfile(input: unknown): ClinicProfile {
  if (typeof input !== 'object' || input === null) return { ...DEFAULT_CLINIC_PROFILE };
  const record = input as Record<string, unknown>;
  return {
    doctorTitle: text(record['doctorTitle'], DEFAULT_CLINIC_PROFILE.doctorTitle),
    doctorName: migrateDoctorName(text(record['doctorName'], DEFAULT_CLINIC_PROFILE.doctorName)),
    specialty: text(record['specialty'], DEFAULT_CLINIC_PROFILE.specialty),
    boardLine: text(record['boardLine'], DEFAULT_CLINIC_PROFILE.boardLine),
    reportTitle: text(record['reportTitle'], DEFAULT_CLINIC_PROFILE.reportTitle),
    logo: normaliseLogo(record['logo']),
  };
}

/** Completes the signed name when a stored profile still holds the short form. */
function migrateDoctorName(value: string): string {
  return value === LEGACY_DOCTOR_NAME ? DEFAULT_CLINIC_PROFILE.doctorName : value;
}

/** Serialisable form for settings / backups. */
export function clinicProfileToRecord(profile: ClinicProfile): Record<string, unknown> {
  return {
    doctorTitle: profile.doctorTitle,
    doctorName: profile.doctorName,
    specialty: profile.specialty,
    boardLine: profile.boardLine,
    reportTitle: profile.reportTitle,
    logo: profile.logo ? { ...profile.logo } : null,
  };
}

/** True when the profile still prints exactly the signed template. */
export function isDefaultClinicProfile(profile: ClinicProfile): boolean {
  return (
    profile.doctorTitle === DEFAULT_CLINIC_PROFILE.doctorTitle &&
    profile.doctorName === DEFAULT_CLINIC_PROFILE.doctorName &&
    profile.specialty === DEFAULT_CLINIC_PROFILE.specialty &&
    profile.boardLine === DEFAULT_CLINIC_PROFILE.boardLine &&
    profile.reportTitle === DEFAULT_CLINIC_PROFILE.reportTitle
  );
}
