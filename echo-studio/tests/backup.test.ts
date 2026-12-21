import { describe, expect, it } from 'vitest';
import { strFromU8, strToU8, unzipSync, zipSync } from 'fflate';
import {
  BACKUP_FORMAT,
  BACKUP_VERSION,
  BackupError,
  createBackupArchive,
  readBackupArchive,
} from '@/core/backup';
import { createEmptyReport, withFilterFindings } from '@/core/report';
import type { EchoReport } from '@/core/report';

function sample(name: string, date: string): EchoReport {
  const base = withFilterFindings(createEmptyReport(new Date('2026-01-01T00:00:00Z')), 'adult-general');
  return {
    ...base,
    patient: { ...base.patient, name, studyDate: date },
    reportText: `Findings for ${name}`,
    conclusion: 'Normal study',
  };
}

describe('createBackupArchive', () => {
  const reports = [sample('Ahmad Ali', '2026-03-14'), sample('Fatima', '2026-02-01')];
  const created = createBackupArchive({
    reports,
    settings: { language: 'ar', imageScale: 3 },
    appVersion: '1.0.0',
    createdAt: new Date('2026-03-20T10:00:00Z'),
  });

  it('writes a manifest with format, counts and settings', () => {
    expect(created.manifest.format).toBe(BACKUP_FORMAT);
    expect(created.manifest.version).toBe(BACKUP_VERSION);
    expect(created.manifest.reportCount).toBe(2);
    expect(created.manifest.settings.values).toEqual({ language: 'ar', imageScale: 3 });
    expect(created.manifest.files).toHaveLength(2);
    expect(created.manifest.createdAt).toBe('2026-03-20T10:00:00.000Z');
  });

  it('files reports under patient/year/month paths', () => {
    expect(created.manifest.files.every((path) => /\/\d{4}\/\d{2}\//.test(path))).toBe(true);
    expect(created.manifest.files[0]).toContain('Ahmad Ali');
    expect(created.manifest.files[0]).toContain('2026');
  });

  it('produces a readable zip archive', () => {
    const files = unzipSync(created.bytes);
    expect(Object.keys(files)).toContain('manifest.json');
    const manifest = JSON.parse(strFromU8(files['manifest.json']!));
    expect(manifest.format).toBe(BACKUP_FORMAT);
  });

  it('disambiguates reports that map to the same path', () => {
    const twins = [sample('Same', '2026-01-01'), { ...sample('Same', '2026-01-01') }];
    const twinBackup = createBackupArchive({ reports: twins, settings: {}, appVersion: '1.0.0' });
    const paths = new Set(twinBackup.manifest.files);
    expect(paths.size).toBe(2);
  });

  it('handles an empty archive', () => {
    const empty = createBackupArchive({ reports: [], settings: {}, appVersion: '1.0.0' });
    const read = readBackupArchive(empty.bytes);
    expect(read.reports).toEqual([]);
    expect(read.manifest.reportCount).toBe(0);
  });
});

describe('readBackupArchive', () => {
  const good = createBackupArchive({
    reports: [sample('Ahmad', '2026-03-14')],
    settings: { language: 'en' },
    appVersion: '1.0.0',
  });

  it('round-trips every report', () => {
    const bundle = readBackupArchive(good.bytes);
    expect(bundle.reports).toHaveLength(1);
    expect(bundle.reports[0]!.patient.name).toBe('Ahmad');
    expect(bundle.reports[0]!.conclusion).toBe('Normal study');
    expect(bundle.manifest.settings.values).toEqual({ language: 'en' });
  });

  it('rejects non-zip input', () => {
    expect(() => readBackupArchive(strToU8('definitely not a zip'))).toThrow(BackupError);
  });

  it('rejects a zip without a manifest', () => {
    const bytes = zipSync({ 'readme.txt': strToU8('hello') });
    expect(() => readBackupArchive(bytes)).toThrow(/manifest-missing/);
  });

  it('rejects a foreign manifest format', () => {
    const bytes = zipSync({
      'manifest.json': strToU8(JSON.stringify({ format: 'something-else', version: 1, files: [] })),
    });
    expect(() => readBackupArchive(bytes)).toThrow(/unexpected-format/);
  });

  it('refuses archives written by a newer app version', () => {
    const bytes = zipSync({
      'manifest.json': strToU8(
        JSON.stringify({
          format: BACKUP_FORMAT,
          version: BACKUP_VERSION + 1,
          schemaVersion: 1,
          createdAt: '2026-01-01T00:00:00.000Z',
          appVersion: '2.0.0',
          reportCount: 0,
          settings: { values: {} },
          files: [],
        }),
      ),
    });
    expect(() => readBackupArchive(bytes)).toThrow(/newer-backup-version/);
  });

  it('fails when a listed report file is missing', () => {
    const bytes = zipSync({
      'manifest.json': strToU8(
        JSON.stringify({
          format: BACKUP_FORMAT,
          version: BACKUP_VERSION,
          schemaVersion: 1,
          createdAt: '2026-01-01T00:00:00.000Z',
          appVersion: '1.0.0',
          reportCount: 1,
          settings: { values: {} },
          files: ['missing.json'],
        }),
      ),
    });
    expect(() => readBackupArchive(bytes)).toThrow(/missing-file/);
  });

  it('fails on a corrupt report instead of importing it partially', () => {
    const report = sample('Broken', '2026-01-01');
    const bytes = zipSync({
      'manifest.json': strToU8(
        JSON.stringify({
          format: BACKUP_FORMAT,
          version: BACKUP_VERSION,
          schemaVersion: 1,
          createdAt: '2026-01-01T00:00:00.000Z',
          appVersion: '1.0.0',
          reportCount: 1,
          settings: { values: {} },
          files: ['a.json'],
        }),
      ),
      'a.json': strToU8(JSON.stringify({ ...report, id: '' })),
    });
    expect(() => readBackupArchive(bytes)).toThrow(/invalid-report/);
  });
});
