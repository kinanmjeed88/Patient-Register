import { strToU8, strFromU8, unzipSync, zipSync, type Zippable } from 'fflate';
import { parseReport, SCHEMA_VERSION, type EchoReport } from './report';
import { reportFilePath } from './paths';

export const BACKUP_FORMAT = 'echo-report-studio-backup';
export const BACKUP_VERSION = 1;

export interface BackupSettings {
  /** Serialised application settings (language, export DPI, theme …). */
  readonly values: Record<string, unknown>;
}

export interface BackupManifest {
  readonly format: typeof BACKUP_FORMAT;
  readonly version: number;
  readonly schemaVersion: number;
  readonly createdAt: string;
  readonly appVersion: string;
  readonly reportCount: number;
  readonly settings: BackupSettings;
  /** Relative path of each report inside the archive. */
  readonly files: readonly string[];
}

export interface BackupBundle {
  readonly manifest: BackupManifest;
  readonly reports: readonly EchoReport[];
}

export interface CreateBackupOptions {
  readonly reports: readonly EchoReport[];
  readonly settings: Record<string, unknown>;
  readonly appVersion: string;
  readonly createdAt?: Date;
}

type Entry = { path: string; report: EchoReport };

/**
 * Produces a deterministic mapping of archive path → report. Paths follow the
 * same folder convention as on-disk exports (patient/year/month) so a backup can
 * be inspected by hand when necessary.
 */
function buildEntries(reports: readonly EchoReport[]): Entry[] {
  const used = new Map<string, number>();
  return reports.map((report) => {
    const base = reportFilePath(report);
    const seen = used.get(base) ?? 0;
    used.set(base, seen + 1);
    if (seen === 0) return { path: base, report };
    const dot = base.lastIndexOf('.');
    const path = `${base.slice(0, dot)}_${seen}${base.slice(dot)}`;
    return { path, report };
  });
}

export function createBackupArchive(options: CreateBackupOptions): {
  bytes: Uint8Array;
  manifest: BackupManifest;
} {
  const createdAt = (options.createdAt ?? new Date()).toISOString();
  const entries = buildEntries(options.reports);

  const files: Zippable = {};
  for (const entry of entries) {
    files[entry.path] = strToU8(JSON.stringify(entry.report, null, 2));
  }

  const manifest: BackupManifest = {
    format: BACKUP_FORMAT,
    version: BACKUP_VERSION,
    schemaVersion: SCHEMA_VERSION,
    createdAt,
    appVersion: options.appVersion,
    reportCount: entries.length,
    settings: { values: options.settings },
    files: entries.map((entry) => entry.path),
  };
  files['manifest.json'] = strToU8(JSON.stringify(manifest, null, 2));

  const bytes = zipSync(files, { level: 6 });
  return { bytes, manifest };
}

export class BackupError extends Error {
  constructor(
    message: string,
    readonly code: 'not-a-backup' | 'unsupported-version' | 'corrupt',
  ) {
    super(message);
    this.name = 'BackupError';
  }
}

/**
 * Parses and validates a backup archive.
 *
 * Every report is re-parsed through `parseReport`, so a malformed record is
 * rejected as a whole rather than half-imported. Unknown extra files are
 * ignored, which keeps forward compatibility for future format additions.
 */
export function readBackupArchive(bytes: Uint8Array): BackupBundle {
  let files: Record<string, Uint8Array>;
  try {
    files = unzipSync(bytes);
  } catch {
    throw new BackupError('archive-unreadable', 'corrupt');
  }

  const manifestBytes = files['manifest.json'];
  if (!manifestBytes) throw new BackupError('manifest-missing', 'not-a-backup');

  let manifest: BackupManifest;
  try {
    manifest = JSON.parse(strFromU8(manifestBytes)) as BackupManifest;
  } catch {
    throw new BackupError('manifest-invalid', 'corrupt');
  }
  if (manifest.format !== BACKUP_FORMAT) throw new BackupError('unexpected-format', 'not-a-backup');
  if (!Number.isInteger(manifest.version) || manifest.version > BACKUP_VERSION) {
    throw new BackupError('newer-backup-version', 'unsupported-version');
  }
  if (manifest.schemaVersion > SCHEMA_VERSION) {
    throw new BackupError('newer-schema-version', 'unsupported-version');
  }
  if (!Array.isArray(manifest.files)) throw new BackupError('manifest-invalid', 'corrupt');

  const reports: EchoReport[] = [];
  for (const path of manifest.files) {
    const content = files[path];
    if (!content) throw new BackupError(`missing-file:${path}`, 'corrupt');
    let parsed: unknown;
    try {
      parsed = JSON.parse(strFromU8(content));
    } catch {
      throw new BackupError(`invalid-json:${path}`, 'corrupt');
    }
    const report = parseReport(parsed);
    if (!report) throw new BackupError(`invalid-report:${path}`, 'corrupt');
    reports.push(report);
  }

  return {
    manifest: { ...manifest, reportCount: reports.length },
    reports,
  };
}
