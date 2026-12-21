import { FIELDS, fieldById } from '@/data/fields';
import { assessSeverity, parseMeasurement, severityRank } from './severity';
import type { EchoReport } from './report';

/**
 * Builds a review-only draft from the Echo Studio severity catalogue.
 * It never creates a diagnosis: only measured parameters outside their selected
 * reference bands are listed, and the clinician must edit/confirm the result.
 */
export function generateConclusionDraft(report: EchoReport): string | null {
  const measured = report.findings.filter((finding) => {
    return finding.value.trim() !== '' && Number.isFinite(parseMeasurement(finding.value));
  });
  if (measured.length === 0) return null;

  const abnormal = measured.flatMap((finding) => {
    const field = fieldById(finding.fieldId);
    if (!field) return [];
    const reading = assessSeverity(field, finding.value);
    if (!reading || severityRank(reading.severity) === 0) return [];
    const label = field.labelAr || field.labelEn;
    return [`• ${label}: ${finding.value} ${field.unit} (${reading.labelAr})`];
  });

  const summary =
    abnormal.length > 0 ? abnormal.join('\n') : 'القياسات الرقمية المُدخلة ضمن الحدود المرجعية المختارة.';
  return ['مسودة آلية للقياسات المسجلة فقط — مراجعة الطبيب وتأكيده مطلوبان:', summary].join('\n');
}

/** Exposes the exact clinical catalogue used when deriving the draft. */
export function measuredFieldCount(report: EchoReport): number {
  return report.findings.filter((finding) => {
    return (
      FIELDS.some((field) => field.id === finding.fieldId) &&
      finding.value.trim() !== '' &&
      Number.isFinite(parseMeasurement(finding.value))
    );
  }).length;
}
