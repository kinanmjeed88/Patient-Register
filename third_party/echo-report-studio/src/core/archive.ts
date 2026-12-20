import type { EchoReport } from './report';

export interface PatientFolder {
  /** Normalised key used for grouping (case/whitespace insensitive). */
  readonly key: string;
  readonly displayName: string;
  readonly reports: readonly EchoReport[];
  readonly latestStudyDate: string;
  readonly studyCount: number;
}

export interface DateGroup {
  /** `YYYY-MM` bucket. */
  readonly month: string;
  readonly label: string;
  readonly reports: readonly EchoReport[];
}

/** Lower-cases, collapses whitespace and strips Arabic diacritics for matching. */
export function normaliseKey(value: string): string {
  return value
    .replace(/[\u064B-\u065F\u0670\u06D6-\u06ED]/g, '')
    .replace(/[\u0640]/g, '')
    .replace(/[أإآ]/g, 'ا')
    .replace(/ى/g, 'ي')
    .replace(/ة/g, 'ه')
    .replace(/\s+/g, ' ')
    .trim()
    .toLowerCase();
}

/**
 * Files every report under a patient folder keyed by the normalised patient
 * name. Reports inside a folder are sorted newest-first by study date, with
 * `updatedAt` as a deterministic tie-breaker.
 */
export function buildPatientFolders(reports: readonly EchoReport[]): PatientFolder[] {
  const buckets = new Map<string, EchoReport[]>();
  for (const report of reports) {
    const key = normaliseKey(report.patient.name) || unknownPatientKey(report);
    const bucket = buckets.get(key);
    if (bucket) bucket.push(report);
    else buckets.set(key, [report]);
  }

  return [...buckets.entries()]
    .map(([key, bucket]) => {
      const sorted = sortByStudyDateDesc(bucket);
      const first = sorted[0]!;
      return {
        key,
        displayName: first.patient.name.trim() === '' ? 'Unknown patient' : first.patient.name.trim(),
        reports: sorted,
        latestStudyDate: first.patient.studyDate,
        studyCount: sorted.length,
      } satisfies PatientFolder;
    })
    .sort((a, b) => {
      const dateDelta = b.latestStudyDate.localeCompare(a.latestStudyDate);
      if (dateDelta !== 0) return dateDelta;
      return a.displayName.localeCompare(b.displayName);
    });
}

function unknownPatientKey(report: EchoReport): string {
  return `__unknown__:${report.id}`;
}

/** Groups reports of one patient folder into `YYYY-MM` buckets, newest first. */
export function buildDateGroups(reports: readonly EchoReport[]): DateGroup[] {
  const buckets = new Map<string, EchoReport[]>();
  for (const report of reports) {
    const month = report.patient.studyDate.slice(0, 7);
    const bucket = buckets.get(month);
    if (bucket) bucket.push(report);
    else buckets.set(month, [report]);
  }
  return [...buckets.entries()]
    .sort((a, b) => b[0].localeCompare(a[0]))
    .map(([month, bucket]) => ({
      month,
      label: monthLabel(month),
      reports: sortByStudyDateDesc(bucket),
    }));
}

export function sortByStudyDateDesc(reports: readonly EchoReport[]): EchoReport[] {
  return [...reports].sort((a, b) => {
    const dateDelta = b.patient.studyDate.localeCompare(a.patient.studyDate);
    if (dateDelta !== 0) return dateDelta;
    return b.updatedAt.localeCompare(a.updatedAt);
  });
}

/**
 * Full-text search across patient identity, narrative and captured values.
 *
 * Search is diacritic- and hamza-insensitive for Arabic input and matches on
 * every whitespace-separated token (AND semantics) so `"ahmad 2026"` narrows
 * rather than widens the result set.
 */
export function searchReports(reports: readonly EchoReport[], query: string): EchoReport[] {
  const tokens = normaliseKey(query)
    .split(' ')
    .filter((token) => token.length > 0);
  if (tokens.length === 0) return [...reports];

  return reports.filter((report) => {
    const haystack = normaliseKey(
      [
        report.patient.name,
        report.patient.referredBy,
        report.patient.fileNumber,
        report.patient.studyDate,
        report.reportText,
        report.conclusion,
        ...report.findings.map((finding) => finding.note),
      ].join(' '),
    );
    return tokens.every((token) => haystack.includes(token));
  });
}

/** `2026-03` → `March 2026` (fallback to the raw bucket for invalid input). */
export function monthLabel(month: string): string {
  const match = /^(\d{4})-(\d{2})$/.exec(month);
  if (!match) return month;
  const year = Number(match[1]);
  const monthIndex = Number(match[2]) - 1;
  const formatter = new Intl.DateTimeFormat('en-GB', { month: 'long', year: 'numeric' });
  const date = new Date(Date.UTC(year, monthIndex, 1));
  if (Number.isNaN(date.getTime())) return month;
  return formatter.format(date);
}
