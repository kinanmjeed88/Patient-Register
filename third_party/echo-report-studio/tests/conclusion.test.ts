import { describe, expect, it } from 'vitest';
import { createEmptyReport } from '../src/core/report';
import { generateConclusionDraft, measuredFieldCount } from '../src/core/conclusion';

describe('generated conclusion draft', () => {
  it('returns null when no numeric measurements have been entered', () => {
    const report = createEmptyReport();
    expect(generateConclusionDraft(report)).toBeNull();
    expect(measuredFieldCount(report)).toBe(0);
  });

  it('lists only abnormal captured values and clearly marks the result as a draft', () => {
    const report = createEmptyReport();
    report.findings = [
      { fieldId: 'lvef', value: '35', note: '' },
      { fieldId: 'lvedd', value: '48', note: '' },
      { fieldId: 'unknown-field', value: '100', note: '' },
    ];

    const draft = generateConclusionDraft(report);
    expect(draft).toContain('مسودة آلية');
    expect(draft).toContain('الكسر القذفي للبطين الأيسر');
    expect(draft).not.toContain('القطر الانبساطي للبطين الأيسر');
    expect(draft).not.toContain('unknown-field');
    expect(measuredFieldCount(report)).toBe(2);
  });

  it('does not state that unmeasured parameters are normal', () => {
    const report = createEmptyReport();
    report.findings = [{ fieldId: 'lvef', value: '60', note: '' }];

    const draft = generateConclusionDraft(report);
    expect(draft).toContain('القياسات الرقمية المُدخلة ضمن الحدود المرجعية المختارة');
    expect(draft).not.toContain('الفحص طبيعي');
  });
});
