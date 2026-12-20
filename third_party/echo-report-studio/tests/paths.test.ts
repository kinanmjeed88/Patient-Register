import { describe, expect, it } from 'vitest';
import { reportFileName, reportFilePath, reportFolderPath, sanitiseSegment } from '@/core/paths';
import { backupFileName, exportFileName } from '@/platform/fileName';
import { createEmptyReport } from '@/core/report';
import type { EchoReport } from '@/core/report';

function report(
  overrides: Partial<EchoReport['patient']> = {},
  id = '1a2b3c4d-0000-4000-8000-000000000000',
): EchoReport {
  const base = createEmptyReport(new Date('2026-03-14T00:00:00Z'));
  return { ...base, id, patient: { ...base.patient, ...overrides } };
}

describe('sanitiseSegment', () => {
  it('removes characters forbidden on Windows and Android', () => {
    expect(sanitiseSegment('a/b\\c:d*e?f"g<h>i|j', 'x')).toBe('a b c d e f g h i j');
  });

  it('falls back for blank input', () => {
    expect(sanitiseSegment('   ', 'Unknown patient')).toBe('Unknown patient');
  });

  it('escapes Windows reserved device names', () => {
    expect(sanitiseSegment('CON', 'x')).toBe('_CON');
    expect(sanitiseSegment('com1', 'x')).toBe('_com1');
  });

  it('preserves Arabic names', () => {
    expect(sanitiseSegment('أحمد علي', 'x')).toBe('أحمد علي');
  });

  it('caps very long names', () => {
    expect(sanitiseSegment('a'.repeat(200), 'x').length).toBe(60);
  });
});

describe('folder and file naming', () => {
  it('files by patient, then year and month', () => {
    expect(reportFolderPath(report({ name: 'Ahmad Ali', studyDate: '2026-03-14' }))).toBe(
      'Ahmad Ali/2026/03',
    );
  });

  it('names files chronologically with a short id', () => {
    const name = reportFileName(report({ name: 'Ahmad Ali', studyDate: '2026-03-14' }), 'json');
    expect(name).toBe('2026-03-14_Ahmad-Ali_1a2b3c4d.json');
  });

  it('handles missing names and dates without producing empty segments', () => {
    const name = reportFileName(report({ name: '', studyDate: '' }), 'png');
    expect(name).not.toMatch(/^_/);
    expect(name).toContain('patient');
    expect(name.endsWith('.png')).toBe(true);
  });

  it('builds a full path for backups', () => {
    expect(reportFilePath(report({ name: 'Sara', studyDate: '2026-01-02' }))).toBe(
      'Sara/2026/01/2026-01-02_Sara_1a2b3c4d.json',
    );
  });
});

describe('exportFileName', () => {
  it('includes the patient name by default', () => {
    const name = exportFileName(report({ name: 'Ahmad Ali', studyDate: '2026-03-14' }), 'png');
    expect(name).toBe('2026-03-14_Ahmad-Ali_EchoReport_1a2b3c.png');
  });

  it('omits the patient name when privacy is requested', () => {
    const name = exportFileName(report({ name: 'Ahmad Ali', studyDate: '2026-03-14' }), 'png', {
      includePatientNameInFileName: false,
    });
    expect(name).toBe('2026-03-14_EchoReport_1a2b3c.png');
    expect(name).not.toContain('Ahmad');
  });

  it('supports every export extension', () => {
    const r = report({ name: 'X', studyDate: '2026-01-01' });
    expect(exportFileName(r, 'png').endsWith('.png')).toBe(true);
    expect(exportFileName(r, 'jpg').endsWith('.jpg')).toBe(true);
    expect(exportFileName(r, 'zip').endsWith('.zip')).toBe(true);
  });
});

describe('backupFileName', () => {
  it('stamps the file with a sortable timestamp', () => {
    expect(backupFileName(new Date(2026, 2, 14, 9, 5))).toBe('echo-backup_2026-03-14-09-05.zip');
  });
});
