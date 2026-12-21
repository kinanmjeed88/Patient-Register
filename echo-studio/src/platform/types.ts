/** Result of a save operation, ready to be shown to the clinician. */
export interface SaveResult {
  /** Human readable location (folder path, URI or "Downloads"). */
  readonly location: string;
  /** Optional absolute path usable by "open folder" actions. */
  readonly path?: string;
}

export interface SavedFile {
  readonly name: string;
  readonly bytes: Uint8Array;
}

/**
 * Platform boundary. Every shell (browser, Capacitor Android, Electron) provides
 * one implementation, so the UI and core never branch on platform.
 */
export interface PlatformAdapter {
  readonly kind: 'browser' | 'android' | 'desktop';

  /** Saves a generated report image and reports where it landed. */
  saveExport(fileName: string, bytes: Uint8Array, mimeType: string, doctorName?: string): Promise<SaveResult>;

  /** Opens the document/file picker and returns the picked file (or null). */
  pickFile(accept: string): Promise<SavedFile | null>;

  /** Saves a backup archive. */
  saveBackup(fileName: string, bytes: Uint8Array): Promise<SaveResult>;

  /**
   * Opens the system print dialog, listing every installed printer. On the web
   * and Android this is `window.print()`; the Windows shell prints through its
   * main process so the native printer dialog is what appears.
   */
  print(): Promise<void>;

  /** Opens a previously saved backup location (desktop only). */
  revealPath?(path: string): Promise<void>;

  /** Application version reported by the shell (desktop only). */
  appVersion?(): Promise<string>;
}

export class PlatformError extends Error {
  constructor(
    message: string,
    readonly code: 'cancelled' | 'unsupported' | 'permission' | 'io',
  ) {
    super(message);
    this.name = 'PlatformError';
  }
}
