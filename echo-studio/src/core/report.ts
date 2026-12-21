import { parseMeasurement } from './severity';
import { normaliseSpans, type FormatSpan, type NarrativeFormatting } from './richText';
import { filterById, isFilterId, DEFAULT_FILTER_ID } from '@/data/filters';
import type { ReferenceAlgorithm } from './types';

/** Bump only when the persisted shape changes in a non-additive way. */
export const SCHEMA_VERSION = 3;

export interface PatientInfo {
  name: string;
  age: string;
  /** Referring physician. */
  referredBy: string;
  /** ISO-8601 date `YYYY-MM-DD` — the archive keys on this value. */
  studyDate: string;
  /** Optional MRN / file number. */
  fileNumber: string;
}

export interface ReportFinding {
  /** Field ID from the catalogue. */
  fieldId: string;
  /** Canonical numeric string (e.g. `"55"`), empty when not measured. */
  value: string;
  /** Clinician free-text note for this parameter. */
  note: string;
}

/** Heights of the two free-text areas, in template px. */
export interface BoxHeights {
  readonly report: number;
  readonly conclusion: number;
}

export interface EchoReport {
  /** Stable UUID v4. */
  id: string;
  schemaVersion: number;
  /** Resized free-text boxes; `null` = the template's own heights. */
  boxHeights: BoxHeights | null;
  patient: PatientInfo;
  filterId: ReferenceAlgorithm;
  findings: ReportFinding[];
  /** Narrative "Report" body. */
  reportText: string;
  /** Impression / conclusion. */
  conclusion: string;
  /**
   * Optional character formatting for the two narratives (bold, underline,
   * size). `null` = both boxes are plain text, which is what every report
   * created before formatting existed looks like.
   */
  narrativeFormat: NarrativeFormatting | null;
  createdAt: string;
  updatedAt: string;
}

export type ReportDraft = Omit<EchoReport, 'schemaVersion'>;

export type ValidationErrors = Record<string, string>;

const DATE_PATTERN = /^\d{4}-\d{2}-\d{2}$/;

export function todayIsoDate(now: Date = new Date()): string {
  // Local calendar date, not UTC: a study performed at 23:00 must not be filed
  // under tomorrow.
  const year = now.getFullYear();
  const month = `${now.getMonth() + 1}`.padStart(2, '0');
  const day = `${now.getDate()}`.padStart(2, '0');
  return `${year}-${month}-${day}`;
}

export function emptyPatient(now: Date = new Date()): PatientInfo {
  return { name: '', age: '', referredBy: '', studyDate: todayIsoDate(now), fileNumber: '' };
}

export function createEmptyReport(now: Date = new Date()): EchoReport {
  const timestamp = now.toISOString();
  return {
    id: newReportId(),
    schemaVersion: SCHEMA_VERSION,
    boxHeights: null,
    patient: emptyPatient(now),
    filterId: DEFAULT_FILTER_ID,
    findings: [],
    reportText: '',
    conclusion: '',
    narrativeFormat: null,
    createdAt: timestamp,
    updatedAt: timestamp,
  };
}

/** UUID v4 with a deterministic fallback for environments without crypto.randomUUID. */
export function newReportId(): string {
  const cryptoObj = globalThis.crypto as Crypto | undefined;
  if (cryptoObj?.randomUUID) return cryptoObj.randomUUID();
  const bytes = new Uint8Array(16);
  if (cryptoObj?.getRandomValues) {
    cryptoObj.getRandomValues(bytes);
  } else {
    for (let index = 0; index < bytes.length; index += 1) bytes[index] = Math.floor(Math.random() * 256);
  }
  bytes[6] = (bytes[6]! & 0x0f) | 0x40;
  bytes[8] = (bytes[8]! & 0x3f) | 0x80;
  const hex = [...bytes].map((byte) => byte.toString(16).padStart(2, '0')).join('');
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20)}`;
}

/** Fills missing findings from the filter's field list without dropping extras. */
export function withFilterFindings(report: EchoReport, filterId: ReferenceAlgorithm): EchoReport {
  const filter = filterById(filterId);
  const existing = new Map(report.findings.map((finding) => [finding.fieldId, finding]));
  const findings = filter.fieldIds.map(
    (fieldId) => existing.get(fieldId) ?? { fieldId, value: '', note: '' },
  );
  // Preserve measurements captured under a previous filter so switching filters
  // back and forth never destroys clinician input.
  for (const finding of report.findings) {
    if (!filter.fieldIds.includes(finding.fieldId) && finding.value !== '') findings.push(finding);
  }
  return { ...report, filterId: filter.id, findings };
}

export function findingValue(report: EchoReport, fieldId: string): string {
  return report.findings.find((finding) => finding.fieldId === fieldId)?.value ?? '';
}

export function validatePatient(patient: PatientInfo): ValidationErrors {
  const errors: ValidationErrors = {};
  if (patient.name.trim().length < 2) errors['patient.name'] = 'patientNameRequired';
  if (patient.age.trim() !== '') {
    const age = parseMeasurement(patient.age);
    if (!Number.isFinite(age) || age < 0 || age > 130) errors['patient.age'] = 'patientAgeInvalid';
  }
  if (!DATE_PATTERN.test(patient.studyDate) || Number.isNaN(Date.parse(patient.studyDate))) {
    errors['patient.studyDate'] = 'studyDateInvalid';
  }
  return errors;
}

/**
 * The report may be printed (and thereby saved) only once the two identity
 * facts every page must carry are written: the patient's name and age.
 */
export function isPatientReady(patient: PatientInfo): boolean {
  if (patient.name.trim().length < 2) return false;
  const age = parseMeasurement(patient.age);
  return Number.isFinite(age) && age >= 0 && age <= 130;
}

/** Validates a full report; measurement-level errors are keyed by field ID. */
export function validateReport(report: EchoReport): ValidationErrors {
  const errors = validatePatient(report.patient);
  for (const finding of report.findings) {
    if (finding.value.trim() === '') continue;
    const parsed = parseMeasurement(finding.value);
    if (!Number.isFinite(parsed)) errors[`finding.${finding.fieldId}`] = 'notANumber';
  }
  return errors;
}

export function hasErrors(errors: ValidationErrors): boolean {
  return Object.keys(errors).length > 0;
}

/**
 * Defensive parse of untrusted input (backup file, IndexedDB record).
 * Returns `null` instead of throwing so callers can surface a precise message.
 */
export function parseReport(input: unknown): EchoReport | null {
  if (typeof input !== 'object' || input === null) return null;
  const record = input as Record<string, unknown>;
  const patientRaw = record['patient'];
  if (typeof patientRaw !== 'object' || patientRaw === null) return null;
  const patient = patientRaw as Record<string, unknown>;

  const id = asString(record['id']);
  const filterIdRaw = asString(record['filterId']);
  const createdAt = asString(record['createdAt']);
  if (id === '' || createdAt === '') return null;

  const findingsRaw = Array.isArray(record['findings']) ? record['findings'] : [];
  const findings: ReportFinding[] = [];
  for (const entry of findingsRaw) {
    if (typeof entry !== 'object' || entry === null) continue;
    const finding = entry as Record<string, unknown>;
    const fieldId = asString(finding['fieldId']);
    if (fieldId === '') continue;
    findings.push({ fieldId, value: asString(finding['value']), note: asString(finding['note']) });
  }

  const studyDate = asString(patient['studyDate']);
  const reportText = asString(record['reportText']);
  const conclusion = asString(record['conclusion']);
  return {
    id,
    schemaVersion: SCHEMA_VERSION,
    boxHeights: parseBoxHeights(record['boxHeights']),
    patient: {
      name: asString(patient['name']),
      age: asString(patient['age']),
      referredBy: asString(patient['referredBy']),
      studyDate: DATE_PATTERN.test(studyDate) ? studyDate : todayIsoDate(),
      fileNumber: asString(patient['fileNumber']),
    },
    filterId: isFilterId(filterIdRaw) ? filterIdRaw : DEFAULT_FILTER_ID,
    findings,
    reportText,
    conclusion,
    narrativeFormat: parseNarrativeFormatting(record['narrativeFormat'], reportText, conclusion),
    createdAt,
    updatedAt: asString(record['updatedAt']) || createdAt,
  };
}

/**
 * Parses the persisted narrative formatting.
 *
 * Legacy reports (plain strings, or no field at all) parse to `null`, and a
 * formatting value whose ranges no longer match its text is clipped instead of
 * rejected — a hand-edited backup must never lose the clinical narrative.
 */
function parseNarrativeFormatting(
  value: unknown,
  reportText: string,
  conclusion: string,
): NarrativeFormatting | null {
  if (typeof value !== 'object' || value === null) return null;
  const record = value as Record<string, unknown>;
  const report = normaliseSpans(record['report'], reportText.length);
  const summary = normaliseSpans(record['conclusion'], conclusion.length);
  if (report.length === 0 && summary.length === 0) return null;
  return { report: report as FormatSpan[], conclusion: summary as FormatSpan[] };
}

/** Validates persisted box heights; a partial or invalid value becomes `null`. */
function parseBoxHeights(value: unknown): BoxHeights | null {
  if (typeof value !== 'object' || value === null) return null;
  const record = value as Record<string, unknown>;
  const report = Number(record['report']);
  const conclusion = Number(record['conclusion']);
  if (!Number.isFinite(report) || !Number.isFinite(conclusion)) return null;
  if (report < 60 || conclusion < 60) return null;
  return { report: Math.round(report), conclusion: Math.round(conclusion) };
}

function asString(value: unknown): string {
  if (typeof value === 'string') return value;
  if (typeof value === 'number' && Number.isFinite(value)) return String(value);
  return '';
}
