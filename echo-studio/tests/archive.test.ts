import { describe, expect, it } from 'vitest';
import {
  buildDateGroups,
  buildPatientFolders,
  monthLabel,
  normaliseKey,
  searchReports,
  sortByStudyDateDesc,
} from '@/core/archive';
import { createEmptyReport } from '@/core/report';
import type { EchoReport } from '@/core/report';

function report(overrides: {
  name: string;
  date: string;
  updated?: string;
  conclusion?: string;
  id?: string;
}): EchoReport {
  const base = createEmptyReport(new Date('2026-01-01T00:00:00Z'));
  return {
    ...base,
    id: overrides.id ?? `${overrides.name}-${overrides.date}`,
    patient: { ...base.patient, name: overrides.name, studyDate: overrides.date },
    conclusion: overrides.conclusion ?? '',
    updatedAt: overrides.updated ?? '2026-01-01T00:00:00.000Z',
  };
}

describe('normaliseKey', () => {
  it('unifies Arabic letter variants and diacritics', () => {
    expect(normaliseKey('أحمد')).toBe(normaliseKey('احمد'));
    expect(normaliseKey('مُحَمَّد')).toBe(normaliseKey('محمد'));
    expect(normaliseKey('علي  حسن')).toBe(normaliseKey('علي حسن'));
    expect(normaliseKey('  Fatima   Ali ')).toBe('fatima ali');
  });
});

describe('buildPatientFolders', () => {
  const reports = [
    report({ name: 'Ahmad Ali', date: '2026-01-10' }),
    report({ name: 'ahmad  ali', date: '2026-03-14' }),
    report({ name: 'Fatima Hassan', date: '2026-02-02' }),
    report({ name: 'Zahraa', date: '2025-12-31' }),
  ];

  it('groups by normalised patient name and counts studies', () => {
    const folders = buildPatientFolders(reports);
    expect(folders).toHaveLength(3);
    const ahmad = folders.find((folder) => folder.key === 'ahmad ali');
    expect(ahmad?.studyCount).toBe(2);
    expect(ahmad?.reports).toHaveLength(2);
  });

  it('sorts patients by most recent study', () => {
    const folders = buildPatientFolders(reports);
    expect(folders.map((folder) => folder.displayName)).toEqual(['ahmad  ali', 'Fatima Hassan', 'Zahraa']);
  });

  it('files unnamed reports under a per-report key instead of merging them', () => {
    const folders = buildPatientFolders([
      report({ name: '', date: '2026-01-01', id: 'a' }),
      report({ name: '   ', date: '2026-01-02', id: 'b' }),
    ]);
    expect(folders).toHaveLength(2);
    expect(folders.every((folder) => folder.displayName === 'Unknown patient')).toBe(true);
  });
});

describe('sortByStudyDateDesc', () => {
  it('orders newest first and breaks ties by updatedAt', () => {
    const sorted = sortByStudyDateDesc([
      report({ name: 'A', date: '2026-01-01', updated: '2026-01-01T10:00:00.000Z' }),
      report({ name: 'A', date: '2026-01-01', updated: '2026-01-05T10:00:00.000Z' }),
      report({ name: 'A', date: '2026-02-01' }),
    ]);
    expect(sorted[0]!.patient.studyDate).toBe('2026-02-01');
    expect(sorted[1]!.updatedAt).toBe('2026-01-05T10:00:00.000Z');
  });
});

describe('buildDateGroups', () => {
  it('buckets studies by month, newest first', () => {
    const groups = buildDateGroups([
      report({ name: 'A', date: '2026-01-05' }),
      report({ name: 'A', date: '2026-03-05' }),
      report({ name: 'A', date: '2026-03-20' }),
    ]);
    expect(groups.map((group) => group.month)).toEqual(['2026-03', '2026-01']);
    expect(groups[0]!.reports).toHaveLength(2);
  });

  it('labels months readably', () => {
    expect(monthLabel('2026-03')).toContain('2026');
    expect(monthLabel('bad-input')).toBe('bad-input');
  });
});

describe('searchReports', () => {
  const reports = [
    report({ name: 'Ahmad Ali', date: '2026-01-10', conclusion: 'Normal LV function' }),
    report({ name: 'Fatima Hassan', date: '2026-02-02', conclusion: 'Moderate mitral regurgitation' }),
    report({ name: 'أحمد علي', date: '2026-03-01', conclusion: 'تضخم البطين الأيسر' }),
  ];

  it('returns everything for an empty query', () => {
    expect(searchReports(reports, '   ')).toHaveLength(3);
  });

  it('matches names case-insensitively', () => {
    expect(searchReports(reports, 'ahmad')).toHaveLength(1);
    expect(searchReports(reports, 'FATIMA')).toHaveLength(1);
  });

  it('matches narrative text and dates', () => {
    expect(searchReports(reports, 'mitral')).toHaveLength(1);
    expect(searchReports(reports, '2026-03')).toHaveLength(1);
  });

  it('ignores Arabic hamza differences', () => {
    expect(searchReports(reports, 'احمد')).toHaveLength(1);
    expect(searchReports(reports, 'البطين')).toHaveLength(1);
  });

  it('applies AND semantics across tokens', () => {
    expect(searchReports(reports, 'ahmad 2026-01')).toHaveLength(1);
    expect(searchReports(reports, 'ahmad 2026-02')).toHaveLength(0);
  });
});
