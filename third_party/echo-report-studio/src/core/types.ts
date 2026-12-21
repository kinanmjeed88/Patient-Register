/** Measurement units recognised by the echo worksheet. */
export type MeasurementUnit = 'mm' | 'cm' | 'mmHg' | '%' | 'm/s' | 'g/m2' | 'cm2';

/**
 * Supported reference algorithms. A filter selects exactly one algorithm so the
 * printed worksheet stays internally consistent.
 */
export type ReferenceAlgorithm =
  'adult-general' | 'pediatric' | 'heart-failure' | 'valvular' | 'post-op' | 'constrained';

export type Severity = 'normal' | 'mild' | 'moderate' | 'severe' | 'critical' | 'low';

/** Section the field is rendered in inside the UI and the Word report. */
export type FieldSection = 'chamber' | 'valves' | 'doppler' | 'right-heart' | 'extras';

export interface FieldDefinition {
  /** Stable identifier persisted in reports and backups. Never change. */
  readonly id: string;
  readonly labelEn: string;
  readonly labelAr: string;
  readonly section: FieldSection;
  readonly unit: MeasurementUnit;
  /** Normal range expressed in the field's unit. */
  readonly normalMin?: number;
  readonly normalMax?: number;
  /** Bounds used by the severity engine, expressed in the field's unit. */
  readonly mildMax?: number;
  readonly moderateMax?: number;
  readonly mildMin?: number;
  readonly moderateMin?: number;
  /** Extra guidance displayed as helper text. */
  readonly hintEn?: string;
  readonly hintAr?: string;
  /** `false` for fields such as LVEF where lower values are abnormal. */
  readonly higherIsWorse?: boolean;
  /** Field is pre-selected when the filter is first applied. */
  readonly defaultValue?: string;
  /** Pinned fields appear in the summary table of the Word report. */
  readonly keyField?: boolean;
  /** Decimal digits rendered in exports and the UI. */
  readonly precision?: number;
}

export interface FilterDefinition {
  readonly id: ReferenceAlgorithm;
  readonly nameEn: string;
  readonly nameAr: string;
  readonly descriptionEn: string;
  readonly descriptionAr: string;
  readonly fieldIds: readonly string[];
}
