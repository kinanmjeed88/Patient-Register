import type { EchoReport } from '@/core/report';
import { sanitiseSegment } from '@/core/paths';
import type { AppSettings } from '@/core/settings';

/**
 * Builds the user-facing export file name.
 *
 * `2026-03-14_Ahmad-Ali_EchoReport.png` — date first so a plain folder listing
 * is already chronological; the patient name is included unless the clinician
 * turned it off for privacy.
 */
export function exportFileName(
  report: EchoReport,
  extension: 'png' | 'jpg' | 'zip',
  settings?: Pick<AppSettings, 'includePatientNameInFileName'>,
  patientFirst = false,
): string {
  const parts = [sanitiseSegment(report.patient.studyDate, 'undated')];
  if (settings?.includePatientNameInFileName !== false) {
    const name = sanitiseSegment(report.patient.name, 'patient');
    if (patientFirst) parts.unshift(name);
    else parts.push(name.replace(/\s+/g, '-'));
  }
  parts.push('EchoReport');
  const shortId = sanitiseSegment(report.id, 'report').replace(/-/g, '').slice(0, 6);
  return `${parts.join('_')}_${shortId}.${extension}`;
}

export function backupFileName(now: Date = new Date()): string {
  const stamp = [
    now.getFullYear(),
    `${now.getMonth() + 1}`.padStart(2, '0'),
    `${now.getDate()}`.padStart(2, '0'),
    `${now.getHours()}`.padStart(2, '0'),
    `${now.getMinutes()}`.padStart(2, '0'),
  ].join('-');
  return `echo-backup_${stamp}.zip`;
}
