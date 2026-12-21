vi.hoisted(() => vi.resetModules());
import { expect, it, vi } from 'vitest';
import { Filesystem, Directory } from '@capacitor/filesystem';
import { exportFileName } from '@/platform/fileName';
import { createEmptyReport } from '@/core/report';
vi.mock('@capacitor/filesystem', () => ({
  Filesystem: {
    mkdir: vi.fn(async () => ({})),
    writeFile: vi.fn(async () => ({ uri: 'file://saved' })),
  },
  Directory: { Documents: 'DOCUMENTS' },
}));
it.each(['png', 'jpg'] as const)('saves %s directly in Documents/echo', async (extension) => {
  const report = createEmptyReport();
  report.patient.name = 'أحمد علي';
  const filename = exportFileName(report, extension, undefined, true);
  expect(filename.startsWith('أحمد علي_')).toBe(true);
  expect(exportFileName(report, extension, { includePatientNameInFileName: false }, true)).not.toContain(
    'أحمد',
  );
  const { CapacitorAdapter } = await import('@/platform/capacitorAdapter');
  const saved = await new CapacitorAdapter().saveExport(filename, new Uint8Array([1]), '', 'حسن/علي');
  expect(saved.location).toBe('Documents/echo');
  expect(Filesystem.writeFile).toHaveBeenCalledWith(
    expect.objectContaining({ directory: Directory.Documents, path: `echo/${filename}`, data: 'AQ==' }),
  );
});
