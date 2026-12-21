import { Capacitor, registerPlugin } from '@capacitor/core';
import { Directory, Encoding, Filesystem } from '@capacitor/filesystem';
import { printPage } from '@/platform/browserAdapter';
import { PlatformError, type PlatformAdapter, type SaveResult, type SavedFile } from './types';

const EXPORT_FOLDER = 'echo';

/**
 * The native half of printing (native/android/.../EchoPrintPlugin.java).
 *
 * Android's WebView ignores `window.print()`, so the bundled plugin hands the
 * page to the platform's print service — the dialog that lists the installed
 * printers and "Save as PDF".
 */
interface EchoPrintPlugin {
  print(options: { jobName: string }): Promise<void>;
}

const echoPrint = registerPlugin<EchoPrintPlugin>('EchoPrint');

function toBase64(bytes: Uint8Array): string {
  let binary = '';
  // Chunked conversion avoids "Maximum call stack size exceeded" on large images.
  const chunk = 0x8000;
  for (let index = 0; index < bytes.length; index += chunk) {
    binary += String.fromCharCode(...bytes.subarray(index, index + chunk));
  }
  return btoa(binary);
}

function fromBase64(base64: string): Uint8Array {
  const binary = atob(base64);
  const bytes = new Uint8Array(binary.length);
  for (let index = 0; index < binary.length; index += 1) bytes[index] = binary.charCodeAt(index);
  return bytes;
}

/**
 * Android adapter built on Capacitor.
 *
 * Exports are written directly to Documents/echo without invoking Android's
 * share sheet. Capacitor's scoped-storage implementation writes through the
 * platform Documents API and does not require broad storage permissions.
 */
export class CapacitorAdapter implements PlatformAdapter {
  readonly kind = 'android' as const;

  static isAvailable(): boolean {
    return Capacitor.isNativePlatform() && Capacitor.getPlatform() === 'android';
  }

  async saveExport(
    fileName: string,
    bytes: Uint8Array,
    _mimeType: string,
    _doctorName = EXPORT_FOLDER,
  ): Promise<SaveResult> {
    return this.writeExport(fileName, bytes, EXPORT_FOLDER);
  }

  async saveBackup(fileName: string, bytes: Uint8Array): Promise<SaveResult> {
    return this.writeExport(fileName, bytes);
  }

  async print(): Promise<void> {
    // The plugin invokes Android's print service (the printer list) from the
    // platform's PrintManager — window.print() is a silent no-op in WebView.
    try {
      await echoPrint.print({ jobName: 'Echo Report' });
      return;
    } catch {
      // No native print service (web preview, plugin missing) — fall back to
      // the browser print path.
    }
    printPage();
  }

  private async writeExport(
    fileName: string,
    bytes: Uint8Array,
    folder = EXPORT_FOLDER,
  ): Promise<SaveResult> {
    try {
      await Filesystem.mkdir({ path: folder, directory: Directory.Documents, recursive: true }).catch(
        () => undefined,
      );
      const result = await Filesystem.writeFile({
        path: `${folder}/${fileName}`,
        data: toBase64(bytes),
        directory: Directory.Documents,
        recursive: true,
      });
      return { location: `Documents/${folder}`, path: result.uri };
    } catch (error) {
      throw new PlatformError(`android-write-failed:${String(error)}`, 'io');
    }
  }

  async pickFile(_accept: string): Promise<SavedFile | null> {
    // Capacitor's Filesystem has no document picker contract; importing a backup
    // on Android goes through the paste/file URI route in the UI instead.
    throw new PlatformError('file-picker-unsupported', 'unsupported');
  }

  /** Reads a backup previously written by this app (used by the import screen). */
  async readFromDocuments(fileName: string): Promise<SavedFile | null> {
    try {
      const result = await Filesystem.readFile({
        path: `${EXPORT_FOLDER}/${fileName}`,
        directory: Directory.Documents,
        encoding: Encoding.UTF8,
      });
      if (typeof result.data !== 'string') return null;
      return { name: fileName, bytes: fromBase64(result.data) };
    } catch {
      return null;
    }
  }
}
