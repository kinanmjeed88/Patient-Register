import { PlatformError, type PlatformAdapter, type SaveResult, type SavedFile } from './types';

/** Mirrors `window.echoBridge` exposed by `electron/preload.cjs`. */
export interface EchoBridge {
  readonly platform: 'desktop';
  saveExport(fileName: string, data: Uint8Array, mimeType: string): Promise<SaveResult>;
  saveBackup(fileName: string, data: Uint8Array): Promise<SaveResult>;
  pickFile(accept: string): Promise<SavedFile | null>;
  /** Opens the native Windows print dialog (every installed printer). */
  print(): Promise<void>;
  /** Reads plain text from the system clipboard (main process, no prompts). */
  readClipboardText(): Promise<string>;
  revealPath(path: string): Promise<void>;
  appVersion(): Promise<string>;
  /** Latest GitHub release payload (fetched by the main process, never the renderer). */
  checkUpdate(): Promise<unknown>;
  /** Downloads the release installer into the app's update folder; resolves its path. */
  downloadUpdate(url: string, fileName: string): Promise<string>;
  /** Launches a downloaded installer; the app quits so the upgrade can proceed. */
  installUpdate(installerPath: string): Promise<void>;
  /** Subscribe to download progress; returns the unsubscribe function. */
  onUpdateProgress(listener: (percent: number | null) => void): () => void;
}

declare global {
  interface Window {
    echoBridge?: EchoBridge;
  }
}

export function getBridge(): EchoBridge | null {
  if (typeof window === 'undefined') return null;
  return window.echoBridge ?? null;
}

/**
 * Windows adapter. All filesystem work happens in the main process so the
 * renderer keeps `nodeIntegration: false` and `contextIsolation: true`.
 */
export class ElectronAdapter implements PlatformAdapter {
  readonly kind = 'desktop' as const;

  constructor(private readonly bridge: EchoBridge) {}

  static isAvailable(): boolean {
    return getBridge() !== null;
  }

  async saveExport(fileName: string, bytes: Uint8Array, mimeType: string): Promise<SaveResult> {
    return this.guard(() => this.bridge.saveExport(fileName, bytes, mimeType));
  }

  async saveBackup(fileName: string, bytes: Uint8Array): Promise<SaveResult> {
    return this.guard(() => this.bridge.saveBackup(fileName, bytes));
  }

  async pickFile(accept: string): Promise<SavedFile | null> {
    return this.guard(() => this.bridge.pickFile(accept));
  }

  async print(): Promise<void> {
    await this.guard(() => this.bridge.print());
  }

  async revealPath(path: string): Promise<void> {
    await this.guard(() => this.bridge.revealPath(path));
  }

  appVersion(): Promise<string> {
    return this.bridge.appVersion();
  }

  private async guard<T>(action: () => Promise<T>): Promise<T> {
    try {
      return await action();
    } catch (error) {
      const message = error instanceof Error ? error.message : String(error);
      throw new PlatformError(message, message.includes('cancel') ? 'cancelled' : 'io');
    }
  }
}
