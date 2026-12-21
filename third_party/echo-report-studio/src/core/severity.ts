import type { FieldDefinition, Severity } from './types';

export interface SeverityReading {
  readonly severity: Severity;
  /** Normalised 0..1 position inside the abnormal band, used for the gauge UI. */
  readonly ratio: number;
  readonly labelEn: string;
  readonly labelAr: string;
}

const LABELS: Record<Severity, { en: string; ar: string }> = {
  normal: { en: 'Normal', ar: 'طبيعي' },
  low: { en: 'Below normal', ar: 'أقل من الطبيعي' },
  mild: { en: 'Mildly abnormal', ar: 'اضطراب خفيف' },
  moderate: { en: 'Moderately abnormal', ar: 'اضطراب متوسط' },
  severe: { en: 'Severely abnormal', ar: 'اضطراب شديد' },
  critical: { en: 'Critical', ar: 'حرج' },
};

const SEVERITY_RANK: Record<Severity, number> = {
  normal: 0,
  low: 1,
  mild: 1,
  moderate: 2,
  severe: 3,
  critical: 4,
};

export function severityRank(severity: Severity): number {
  return SEVERITY_RANK[severity];
}

export function isValidNumber(value: number | null | undefined): value is number {
  return typeof value === 'number' && Number.isFinite(value);
}

/**
 * Parses clinical input such as `"5.2"`, `"5,2"`, `" ٥٫٢ "` and rejects partially
 * numeric strings (`"12abc"`) that `Number()` would otherwise accept.
 */
export function parseMeasurement(input: string | number | null | undefined): number {
  if (typeof input === 'number') return Number.isFinite(input) ? input : Number.NaN;
  if (typeof input !== 'string') return Number.NaN;
  const normalised = input
    .replace(/[\u0660-\u0669]/g, (digit) => String(digit.charCodeAt(0) - 0x0660))
    .replace(/[\u06F0-\u06F9]/g, (digit) => String(digit.charCodeAt(0) - 0x06f0))
    .replace(/\u066B/g, '.')
    .replace(/[\u066C\s\u00A0]/g, '')
    .replace(/,/g, '.')
    .trim();
  if (normalised === '') return Number.NaN;
  if (!/^[+-]?(\d+(\.\d+)?|\.\d+)$/.test(normalised)) return Number.NaN;
  return Number(normalised);
}

/**
 * Normalises a raw input into the canonical string stored in a report.
 * Returns an empty string when the value is not a valid number.
 */
export function normaliseValue(input: string | number | null | undefined): string {
  const parsed = parseMeasurement(input);
  if (Number.isNaN(parsed)) return '';
  return String(parsed);
}

function clamp01(value: number): number {
  if (!Number.isFinite(value)) return 0;
  return Math.min(1, Math.max(0, value));
}

function make(severity: Severity, ratio: number): SeverityReading {
  const label = LABELS[severity];
  return { severity, ratio: clamp01(ratio), labelEn: label.en, labelAr: label.ar };
}

/**
 * Classifies a measurement against the reference band of its field.
 *
 * Direction-aware: fields flagged `higherIsWorse: false` (LVEF, TAPSE,
 * aortic-valve area, MAPSE) are graded from the lower bound downwards; all other
 * fields are graded from the upper bound upwards. Unparseable input returns
 * `null` so callers can distinguish "not measured" from "normal".
 */
export function assessSeverity(
  field: FieldDefinition,
  rawValue: string | number | null | undefined,
): SeverityReading | null {
  const value = parseMeasurement(rawValue);
  if (Number.isNaN(value)) return null;

  const { normalMin, normalMax, mildMax, moderateMax, mildMin, moderateMin } = field;

  if (field.higherIsWorse === false) {
    if (!isValidNumber(normalMin)) return make('normal', 0);
    if (value >= normalMin) return make('normal', 0);
    // Ascending clinical bands (e.g. aortic valve area: >1.5 mild, 1.0–1.5
    // moderate, <1.0 severe) win over the generic percentage fallback because
    // they encode the guideline cut-offs a cardiologist reports.
    if (isValidNumber(mildMin) && value > mildMin) {
      return make('low', 1 - (value - mildMin) / (normalMin - mildMin));
    }
    if (isValidNumber(moderateMin) && value > moderateMin) {
      const upper = isValidNumber(mildMin) ? mildMin : normalMin;
      return make('moderate', 1 - (value - moderateMin) / (upper - moderateMin));
    }
    if (isValidNumber(moderateMin))
      return make(value > 0 && value <= moderateMin * 0.5 ? 'critical' : 'severe', 1);
    // LVEF-style fields have no explicit lower bands: grade the relative deficit.
    const deficit = (normalMin - value) / normalMin;
    return make(deficit > 0.5 ? 'severe' : deficit > 0.25 ? 'moderate' : 'mild', Math.min(1, deficit * 2));
  }

  if (!isValidNumber(normalMax)) return make('normal', 0);
  if (value <= normalMax) return make('normal', 0);
  if (!isValidNumber(mildMax)) return make('severe', 1);
  if (value <= mildMax) return make('mild', (value - normalMax) / (mildMax - normalMax));
  if (!isValidNumber(moderateMax)) return make('moderate', 1);
  if (value <= moderateMax) return make('moderate', (value - mildMax) / (moderateMax - mildMax));
  const overshoot = value / moderateMax;
  return make(overshoot >= 1.6 ? 'critical' : 'severe', clamp01(overshoot - 1));
}
