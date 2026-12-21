import type { EchoReport } from './report';

/**
 * Characters that are illegal in file names on Windows, Android and exFAT.
 * Control characters are stripped separately (see `stripControlChars`) to keep
 * the intent explicit and the pattern readable.
 */
const ILLEGAL = /[\\/:*?"<>|]/g;
// eslint-disable-next-line no-control-regex -- control characters must be removed from file names.
const CONTROL = /[\u0000-\u001F\u007F]/g;

function stripControlChars(value: string): string {
  return value.replace(CONTROL, ' ');
}
const MAX_SEGMENT = 60;

export function sanitiseSegment(value: string, fallback: string): string {
  const cleaned = stripControlChars(value).replace(ILLEGAL, ' ').replace(/\s+/g, ' ').trim();
  const segment = cleaned === '' ? fallback : cleaned;
  // Reject Windows reserved device names ("CON", "NUL", "COM1" …).
  if (/^(con|prn|aux|nul|com[1-9]|lpt[1-9])$/i.test(segment)) return `_${segment}`;
  return segment.slice(0, MAX_SEGMENT);
}

export function reportFolderPath(report: EchoReport): string {
  const patient = sanitiseSegment(report.patient.name, 'Unknown patient');
  const year = report.patient.studyDate.slice(0, 4) || 'undated';
  const month = report.patient.studyDate.slice(5, 7) || '00';
  return `${patient}/${year}/${month}`;
}

/** `2026-03-14_Ahmad-Ali_1a2b3c4d.json` — date first so folders sort chronologically. */
export function reportFileName(report: EchoReport, extension: 'png' | 'json'): string {
  const date = report.patient.studyDate || 'undated';
  const name = sanitiseSegment(report.patient.name, 'patient').replace(/\s+/g, '-');
  const shortId = report.id.replace(/-/g, '').slice(0, 8);
  return `${date}_${name}_${shortId}.${extension}`;
}

export function reportFilePath(report: EchoReport, extension: 'png' | 'json' = 'json'): string {
  return `${reportFolderPath(report)}/${reportFileName(report, extension)}`;
}
