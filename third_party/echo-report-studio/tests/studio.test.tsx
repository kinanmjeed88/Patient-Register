import { renderHook, act, waitFor } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { deleteStudioDatabase, ReportRepository, SettingsRepository } from '@/services/database';
import { useStudio } from '@/ui/hooks/useStudio';
import type { PlatformAdapter } from '@/platform/types';
import { readBackupArchive } from '@/core/backup';
import type { EchoReport } from '@/core/report';
import type { AppSettings } from '@/core/settings';

/** In-memory platform double that records everything the app persists. */
function createPlatform() {
  const saved: { name: string; bytes: Uint8Array; mimeType: string }[] = [];
  const backups: { name: string; bytes: Uint8Array }[] = [];
  const print = vi.fn(async () => undefined);
  let pickedFile: { name: string; bytes: Uint8Array } | null = null;

  const platform: PlatformAdapter = {
    kind: 'desktop',
    saveExport: vi.fn(async (name: string, bytes: Uint8Array, mimeType: string) => {
      saved.push({ name, bytes, mimeType });
      return { location: 'C:/Docs' };
    }),
    saveBackup: vi.fn(async (name: string, bytes: Uint8Array) => {
      backups.push({ name, bytes });
      return { location: 'C:/Docs/Backups' };
    }),
    pickFile: vi.fn(async () => pickedFile),
    print,
  };

  return {
    platform,
    saved,
    backups,
    print,
    setPickedFile(file: { name: string; bytes: Uint8Array } | null) {
      pickedFile = file;
    },
  };
}

async function seedSavedReport(report: EchoReport): Promise<void> {
  const repo = new ReportRepository();
  await repo.saveReport(report);
}

describe('useStudio', () => {
  beforeEach(async () => {
    await deleteStudioDatabase();
  });

  afterEach(async () => {
    await deleteStudioDatabase();
  });

  it('creates a filtered draft with one finding per parameter', async () => {
    const { platform } = createPlatform();
    const { result } = renderHook(() => useStudio({ platform }));
    await waitFor(() => expect(result.current.state.busy).toBe(false));

    act(() => result.current.actions.createReport());

    const report = result.current.state.activeReport;
    expect(report).not.toBeNull();
    expect(report!.filterId).toBe('adult-general');
    expect(report!.findings.length).toBeGreaterThan(20);
    // The referring physician is the clinician's call: the field starts empty.
    expect(report!.patient.referredBy).toBe('');
    expect(result.current.state.dirty).toBe(true);
  });

  it('printing saves the report automatically and opens the system dialog', async () => {
    const { platform, saved, print } = createPlatform();
    const repo = new ReportRepository();
    const { result } = renderHook(() => useStudio({ platform, reportRepository: repo }));
    await waitFor(() => expect(result.current.state.busy).toBe(false));

    act(() => result.current.actions.createReport());
    act(() =>
      result.current.actions.patchReport((current) => ({
        ...current,
        patient: { ...current.patient, name: 'Sara Kadhim', age: '33' },
      })),
    );
    let ready = false;
    await act(async () => {
      ready = await result.current.actions.printReport();
    });

    expect(ready).toBe(true);
    // The record is saved before the dialog — printing is the save.
    expect(result.current.state.dirty).toBe(false);
    const [record] = await repo.listReports();
    expect(record?.patient.name).toBe('Sara Kadhim');
    // The system print dialog is what carries the page to the printer…
    expect(print).toHaveBeenCalledOnce();
    // …and no document file is generated or saved anywhere.
    expect(saved).toHaveLength(0);
  });

  it('does not replace the last Arabic name with an earlier save snapshot', async () => {
    const { platform } = createPlatform();
    const repo = new ReportRepository();
    const { result } = renderHook(() => useStudio({ platform, reportRepository: repo }));
    await waitFor(() => expect(result.current.state.busy).toBe(false));
    const rename = (name: string) =>
      result.current.actions.patchReport((r) => ({ ...r, patient: { ...r.patient, name } }));
    act(() => {
      result.current.actions.createReport();
      rename('حيدر حسن فاهم');
    });
    const full = 'حيدر حسن فاهم كرار';
    let pending!: Promise<boolean>;
    act(() => {
      pending = result.current.actions.saveReport();
      rename(full);
    });
    await act(async () => {
      await pending;
    });
    expect(result.current.state.activeReport?.patient.name).toBe(full);
    expect(result.current.state.dirty).toBe(true);
    await act(async () => {
      await result.current.actions.saveReport();
    });
    const [saved] = await repo.listReports();
    expect(saved?.patient.name).toBe(full);
    act(() => result.current.actions.openReport(saved!.id));
    expect(result.current.state.activeReport?.patient.name).toBe(full);
  });
  it('saves a report and lists it in the patient archive', async () => {
    const { platform } = createPlatform();
    const { result } = renderHook(() => useStudio({ platform }));
    await waitFor(() => expect(result.current.state.busy).toBe(false));

    act(() => result.current.actions.createReport());
    act(() =>
      result.current.actions.patchReport((current) => ({
        ...current,
        patient: { ...current.patient, name: 'Ahmad Ali', age: '54' },
        conclusion: 'Normal study',
      })),
    );
    await act(async () => {
      await result.current.actions.saveReport();
    });

    expect(result.current.state.dirty).toBe(false);
    expect(result.current.state.reports).toHaveLength(1);
    expect(result.current.state.folders).toHaveLength(1);
    expect(result.current.state.folders[0]!.displayName).toBe('Ahmad Ali');

    // Round-trip through IndexedDB, not just React state.
    const persisted = await new ReportRepository().listReports();
    expect(persisted).toHaveLength(1);
    expect(persisted[0]!.conclusion).toBe('Normal study');
  });

  it('exports an image and saves the report automatically', async () => {
    const { platform, saved } = createPlatform();
    const repo = new ReportRepository();
    const createImage = vi.fn(async (_report: EchoReport, _settings: AppSettings) => ({
      bytes: new Uint8Array([1, 2, 3]),
      extension: 'png' as const,
    }));
    const { result } = renderHook(() => useStudio({ platform, createImage, reportRepository: repo }));
    await waitFor(() => expect(result.current.state.busy).toBe(false));

    act(() => result.current.actions.createReport());
    act(() =>
      result.current.actions.patchReport((current) => ({
        ...current,
        patient: { ...current.patient, name: 'Sara Kadhim', age: '33' },
      })),
    );
    await act(async () => {
      await result.current.actions.exportImage();
    });

    expect(createImage).toHaveBeenCalledTimes(1);
    expect(saved).toHaveLength(1);
    expect(saved[0]!.name).toMatch(/\.png$/);
    expect(saved[0]!.name).toContain('Sara-Kadhim');
    expect(saved[0]!.mimeType).toBe('image/png');
    // Exporting is one of the two save triggers: the record is already stored.
    expect(result.current.state.dirty).toBe(false);
    const [record] = await repo.listReports();
    expect(record?.patient.name).toBe('Sara Kadhim');
  });

  it('creates a backup containing every report and restores it', async () => {
    const { platform, backups } = createPlatform();
    const { result } = renderHook(() => useStudio({ platform }));
    await waitFor(() => expect(result.current.state.busy).toBe(false));

    for (const name of ['Ahmad Ali', 'Fatima Hassan']) {
      act(() => result.current.actions.createReport());
      act(() =>
        result.current.actions.patchReport((current) => ({
          ...current,
          patient: { ...current.patient, name },
        })),
      );
      await act(async () => {
        await result.current.actions.saveReport();
      });
    }
    expect(result.current.state.reports).toHaveLength(2);

    await act(async () => {
      await result.current.actions.createBackup();
    });
    expect(backups).toHaveLength(1);
    expect(backups[0]!.name).toMatch(/\.zip$/);

    const bundle = readBackupArchive(backups[0]!.bytes);
    expect(bundle.reports).toHaveLength(2);
    expect(bundle.manifest.settings.values['language']).toBe('en');

    // Wipe the database, then restore from the archive.
    await deleteStudioDatabase();
    const second = createPlatform();
    second.setPickedFile({ name: backups[0]!.name, bytes: backups[0]!.bytes });
    const restored = renderHook(() => useStudio({ platform: second.platform }));
    await waitFor(() => expect(restored.result.current.state.busy).toBe(false));

    await act(async () => {
      await restored.result.current.actions.restoreBackup();
    });

    await waitFor(() => expect(restored.result.current.state.reports).toHaveLength(2));
    expect(restored.result.current.state.reports.map((r) => r.patient.name).sort()).toEqual([
      'Ahmad Ali',
      'Fatima Hassan',
    ]);
  });

  it('persists and restores settings', async () => {
    const { platform } = createPlatform();
    const { result } = renderHook(() => useStudio({ platform }));
    await waitFor(() => expect(result.current.state.busy).toBe(false));

    await act(async () => {
      await result.current.actions.updateSettings({ language: 'ar', imageScale: 4 });
    });

    const stored = await new SettingsRepository().getAll();
    expect(stored['language']).toBe('ar');
    expect(stored['imageScale']).toBe(4);

    const reloaded = renderHook(() => useStudio({ platform }));
    await waitFor(() => expect(reloaded.result.current.state.busy).toBe(false));
    expect(reloaded.result.current.state.settings.language).toBe('ar');
  });

  it('carries the configured clinic identity into the exported page', async () => {
    const { platform } = createPlatform();
    const createImage = vi.fn(async (_report: EchoReport, _settings: AppSettings) => ({
      bytes: new Uint8Array([1]),
      extension: 'png' as const,
    }));
    const { result } = renderHook(() => useStudio({ platform, createImage }));
    await waitFor(() => expect(result.current.state.busy).toBe(false));

    await act(async () => {
      await result.current.actions.updateSettings({
        clinic: {
          ...result.current.state.settings.clinic,
          doctorName: 'Dr. Hassan A. Ajeel',
          reportTitle: 'Echocardiography Study',
        },
      });
    });

    // The profile survives a reload, in its own settings row.
    const stored = await new SettingsRepository().getAll();
    expect(stored['clinic']).toMatchObject({ doctorName: 'Dr. Hassan A. Ajeel' });

    act(() => result.current.actions.createReport());
    await act(async () => {
      await result.current.actions.exportImage();
    });

    // The same profile is handed to the page renderer for the export.
    expect(createImage).toHaveBeenCalledTimes(1);
    const [, settings] = createImage.mock.calls[0]!;
    expect(settings.clinic.doctorName).toBe('Dr. Hassan A. Ajeel');
    expect(settings.clinic.reportTitle).toBe('Echocardiography Study');
  });

  it('includes the clinic identity in backups and restores it', async () => {
    const { platform, backups } = createPlatform();
    const { result } = renderHook(() => useStudio({ platform }));
    await waitFor(() => expect(result.current.state.busy).toBe(false));

    await act(async () => {
      await result.current.actions.updateSettings({
        clinic: { ...result.current.state.settings.clinic, doctorName: 'Dr. Backup Test' },
      });
    });
    await act(async () => {
      await result.current.actions.createBackup();
    });

    const bundle = readBackupArchive(backups[0]!.bytes);
    expect(bundle.manifest.settings.values['clinic']).toMatchObject({
      doctorName: 'Dr. Backup Test',
    });
  });

  it('deletes and duplicates reports', async () => {
    const { platform } = createPlatform();
    const { result } = renderHook(() => useStudio({ platform }));
    await waitFor(() => expect(result.current.state.busy).toBe(false));

    act(() => result.current.actions.createReport());
    act(() => result.current.actions.patchReport((current) => ({ ...current, conclusion: 'Original' })));
    await act(async () => {
      await result.current.actions.saveReport();
    });
    const id = result.current.state.reports[0]!.id;

    act(() => result.current.actions.duplicateReport(id));
    expect(result.current.state.activeReport!.id).not.toBe(id);
    expect(result.current.state.activeReport!.conclusion).toBe('Original');

    await act(async () => {
      await result.current.actions.deleteReport(id);
    });
    expect(result.current.state.reports).toHaveLength(0);
    expect(await new ReportRepository().count()).toBe(0);
  });

  it('reports a failed restore without losing existing data', async () => {
    const { platform, setPickedFile } = createPlatform();
    const { result } = renderHook(() => useStudio({ platform }));
    await waitFor(() => expect(result.current.state.busy).toBe(false));

    act(() => result.current.actions.createReport());
    act(() =>
      result.current.actions.patchReport((current) => ({
        ...current,
        patient: { ...current.patient, name: 'Keep Me' },
      })),
    );
    await act(async () => {
      await result.current.actions.saveReport();
    });

    setPickedFile({ name: 'broken.zip', bytes: new Uint8Array([1, 2, 3, 4]) });
    await act(async () => {
      await result.current.actions.restoreBackup();
    });

    expect(result.current.state.toast?.tone).toBe('error');
    expect(result.current.state.reports).toHaveLength(1);
  });

  it('loads previously stored reports on start-up', async () => {
    const { createEmptyReport } = await import('@/core/report');
    const seeded = createEmptyReport(new Date('2026-01-01T00:00:00Z'));
    await seedSavedReport({ ...seeded, patient: { ...seeded.patient, name: 'Stored Patient' } });

    const { platform } = createPlatform();
    const { result } = renderHook(() => useStudio({ platform }));
    await waitFor(() => expect(result.current.state.busy).toBe(false));
    expect(result.current.state.reports).toHaveLength(1);
    expect(result.current.state.folders[0]!.displayName).toBe('Stored Patient');
  });
});
