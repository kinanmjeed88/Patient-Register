import { describe, expect, it } from 'vitest';
import {
  createEmptyReport,
  findingValue,
  isPatientReady,
  newReportId,
  parseReport,
  todayIsoDate,
  validatePatient,
  validateReport,
  withFilterFindings,
} from '@/core/report';
import { filterById } from '@/data/filters';

describe('todayIsoDate', () => {
  it('uses the local calendar date, not UTC', () => {
    // 23:30 local on 31 Dec must stay on 31 Dec even where UTC is already Jan 1.
    const date = new Date(2026, 11, 31, 23, 30, 0);
    expect(todayIsoDate(date)).toBe('2026-12-31');
  });

  it('zero-pads month and day', () => {
    expect(todayIsoDate(new Date(2026, 0, 5))).toBe('2026-01-05');
  });
});

describe('newReportId', () => {
  it('produces unique RFC-4122 v4 shaped identifiers', () => {
    const ids = new Set(Array.from({ length: 200 }, () => newReportId()));
    expect(ids.size).toBe(200);
    for (const id of ids) {
      expect(id).toMatch(/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/);
    }
  });
});

describe('withFilterFindings', () => {
  const base = createEmptyReport(new Date('2026-01-01T00:00:00Z'));

  it('seeds one finding per field of the filter', () => {
    const report = withFilterFindings(base, 'valvular');
    expect(report.findings).toHaveLength(filterById('valvular').fieldIds.length);
    expect(report.filterId).toBe('valvular');
  });

  it('preserves measurements when switching filters', () => {
    const adult = withFilterFindings(base, 'adult-general').findings.map((finding) =>
      finding.fieldId === 'lvef' ? { ...finding, value: '55' } : finding,
    );
    const seed = { ...base, filterId: 'adult-general' as const, findings: adult };
    const switched = withFilterFindings(seed, 'post-op');
    expect(findingValue(switched, 'lvef')).toBe('55');
    // A field outside the new filter with a value is kept, blank ones are dropped.
    expect(switched.findings.some((finding) => finding.fieldId === 'lvef')).toBe(true);
    expect(switched.findings.filter((finding) => finding.value === '').length).toBeGreaterThan(0);
  });

  it('never duplicates an existing finding', () => {
    const once = withFilterFindings(base, 'adult-general');
    const twice = withFilterFindings(once, 'adult-general');
    expect(twice.findings).toHaveLength(once.findings.length);
  });
});

describe('validatePatient', () => {
  const valid = { name: 'Ahmad Ali', age: '54', referredBy: '', studyDate: '2026-03-14', fileNumber: '' };

  it('accepts a complete patient', () => {
    expect(validatePatient(valid)).toEqual({});
  });

  it('requires a name of at least two characters', () => {
    expect(validatePatient({ ...valid, name: ' ' })['patient.name']).toBe('patientNameRequired');
    expect(validatePatient({ ...valid, name: ' A ' })['patient.name']).toBe('patientNameRequired');
  });

  it('bounds the age and allows it to be blank', () => {
    expect(validatePatient({ ...valid, age: '٥٤' })).toEqual({});
    expect(validatePatient({ ...valid, age: '' })).toEqual({});
    expect(validatePatient({ ...valid, age: '200' })['patient.age']).toBe('patientAgeInvalid');
    expect(validatePatient({ ...valid, age: '-1' })['patient.age']).toBe('patientAgeInvalid');
    expect(validatePatient({ ...valid, age: 'abc' })['patient.age']).toBe('patientAgeInvalid');
  });

  it('rejects malformed dates', () => {
    expect(validatePatient({ ...valid, studyDate: '14/03/2026' })['patient.studyDate']).toBe(
      'studyDateInvalid',
    );
    expect(validatePatient({ ...valid, studyDate: '2026-13-45' })['patient.studyDate']).toBe(
      'studyDateInvalid',
    );
  });
});

describe('validateReport', () => {
  it('flags non-numeric measurements by field id', () => {
    const report = withFilterFindings(createEmptyReport(), 'adult-general');
    const broken = {
      ...report,
      findings: report.findings.map((f) => (f.fieldId === 'lvef' ? { ...f, value: 'abc' } : f)),
    };
    expect(validateReport(broken)['finding.lvef']).toBe('notANumber');
  });

  it('passes for a valid report', () => {
    const report = { ...withFilterFindings(createEmptyReport(), 'adult-general') };
    report.patient = { ...report.patient, name: 'Ahmad Ali' };
    expect(validateReport(report)).toEqual({});
  });
});

describe('editor presentation', () => {
  it('starts a new report with default box heights', () => {
    const report = createEmptyReport();
    expect(report.boxHeights).toBeNull();
  });

  it('round-trips the box heights and drops stale keys like the old mode', () => {
    const original = {
      ...createEmptyReport(),
      boxHeights: { report: 700, conclusion: 260 },
    };
    const legacy = JSON.parse(JSON.stringify(original)) as Record<string, unknown>;
    legacy['mode'] = 'form';
    const parsed = parseReport(legacy);
    expect(parsed).not.toBeNull();
    expect(parsed!.boxHeights).toEqual({ report: 700, conclusion: 260 });
    expect(Object.prototype.hasOwnProperty.call(parsed!, 'mode')).toBe(false);
  });

  it('ignores partial box heights', () => {
    expect(parseReport({ ...createEmptyReport(), boxHeights: { report: 700 } })!.boxHeights).toBeNull();
    expect(parseReport({ ...createEmptyReport(), boxHeights: 'tall' })!.boxHeights).toBeNull();
    expect(
      parseReport({ ...createEmptyReport(), boxHeights: { report: 10, conclusion: 10 } })!.boxHeights,
    ).toBeNull();
  });
});

describe('isPatientReady', () => {
  const patient = (name: string, age: string) => ({ ...createEmptyReport().patient, name, age });

  it('requires the patient name', () => {
    expect(isPatientReady(patient('Ahmad Ali', '55'))).toBe(true);
    expect(isPatientReady(patient('A', '55'))).toBe(false);
    expect(isPatientReady(patient('   ', '55'))).toBe(false);
    expect(isPatientReady(patient('', '55'))).toBe(false);
  });

  it('requires a plausible age', () => {
    expect(isPatientReady(patient('Ahmad Ali', ''))).toBe(false);
    expect(isPatientReady(patient('Ahmad Ali', 'abc'))).toBe(false);
    expect(isPatientReady(patient('Ahmad Ali', '131'))).toBe(false);
    expect(isPatientReady(patient('Ahmad Ali', '-1'))).toBe(false);
    expect(isPatientReady(patient('Ahmad Ali', '0'))).toBe(true);
    expect(isPatientReady(patient('Ahmad Ali', '130'))).toBe(true);
  });
});

describe('parseReport', () => {
  it('round-trips a serialised report', () => {
    const report = createEmptyReport(new Date('2026-05-01T10:00:00Z'));
    report.patient = { ...report.patient, name: 'Sara', age: '31' };
    const parsed = parseReport(JSON.parse(JSON.stringify(report)));
    expect(parsed).not.toBeNull();
    expect(parsed!.patient.name).toBe('Sara');
    expect(parsed!.patient.studyDate).toBe(report.patient.studyDate);
  });

  it('rejects structurally invalid input instead of throwing', () => {
    expect(parseReport(null)).toBeNull();
    expect(parseReport('nope')).toBeNull();
    expect(parseReport({})).toBeNull();
    expect(parseReport({ id: 'x' })).toBeNull();
    expect(parseReport({ id: 'x', createdAt: '2026-01-01', patient: 'bad' })).toBeNull();
  });

  it('repairs unknown filters and bad dates', () => {
    const parsed = parseReport({
      id: 'abc',
      createdAt: '2026-01-01T00:00:00.000Z',
      filterId: 'made-up',
      patient: { name: 'A', studyDate: '14-03-2026' },
      findings: [{ fieldId: 'lvef', value: 55 }],
    });
    expect(parsed).not.toBeNull();
    expect(parsed!.filterId).toBe('adult-general');
    expect(parsed!.patient.studyDate).toMatch(/^\d{4}-\d{2}-\d{2}$/);
    expect(parsed!.findings[0]).toEqual({ fieldId: 'lvef', value: '55', note: '' });
  });

  it('drops malformed findings but keeps the report', () => {
    const parsed = parseReport({
      id: 'abc',
      createdAt: '2026-01-01T00:00:00.000Z',
      patient: { name: 'A', studyDate: '2026-01-01' },
      findings: [null, { value: '5' }, { fieldId: 'lvef', value: '55' }],
    });
    expect(parsed!.findings).toEqual([{ fieldId: 'lvef', value: '55', note: '' }]);
  });
});
