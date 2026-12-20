import { PlatformError, type PlatformAdapter, type SaveResult, type SavedFile } from './types';

/** Turns bytes into an object URL that is revoked once the download starts. */
function downloadBytes(bytes: Uint8Array, fileName: string, mimeType: string): void {
  const blob = new Blob([bytes as BlobPart], { type: mimeType });
  const url = URL.createObjectURL(blob);
  try {
    const anchor = document.createElement('a');
    anchor.href = url;
    anchor.download = fileName;
    anchor.rel = 'noopener';
    document.body.append(anchor);
    anchor.click();
    anchor.remove();
  } finally {
    // Revoking immediately can cancel the download in some Chromium builds.
    setTimeout(() => URL.revokeObjectURL(url), 10_000);
  }
}

export function pickFileWithInput(accept: string): Promise<SavedFile | null> {
  return new Promise((resolve, reject) => {
    const input = document.createElement('input');
    input.type = 'file';
    input.accept = accept;
    input.style.display = 'none';
    document.body.append(input);

    const cleanup = (): void => {
      input.remove();
    };

    input.addEventListener(
      'change',
      async () => {
        const file = input.files?.[0];
        if (!file) {
          cleanup();
          resolve(null);
          return;
        }
        try {
          const bytes = new Uint8Array(await file.arrayBuffer());
          cleanup();
          resolve({ name: file.name, bytes });
        } catch (error) {
          cleanup();
          reject(new PlatformError(`read-failed:${String(error)}`, 'io'));
        }
      },
      { once: true },
    );

    // `cancel` is supported in modern Chromium/Firefox; when it is missing the
    // promise simply stays pending until the user picks a file.
    input.addEventListener('cancel', () => {
      cleanup();
      resolve(null);
    });

    input.click();
  });
}

/**
 * Browser adapter: downloads via the File System Access API when available
 * (desktop Chrome/Edge — the Electron-less Windows fallback) and falls back to
 * a plain anchor download elsewhere.
 */
export class BrowserAdapter implements PlatformAdapter {
  readonly kind = 'browser' as const;

  async saveExport(fileName: string, bytes: Uint8Array, mimeType: string): Promise<SaveResult> {
    downloadBytes(bytes, fileName, mimeType);
    return { location: 'Downloads' };
  }

  async saveBackup(fileName: string, bytes: Uint8Array): Promise<SaveResult> {
    downloadBytes(bytes, fileName, 'application/zip');
    return { location: 'Downloads' };
  }

  async pickFile(accept: string): Promise<SavedFile | null> {
    return pickFileWithInput(accept);
  }

  async print(): Promise<void> {
    printPage();
  }
}

/**
 * Opens the system print dialog for the current page.
 *
 * Shared by every WebView-based shell. Some sandboxed frames silently ignore
 * `window.print()` — the sentinel `beforeprint` event tells the two cases
 * apart, and a suppressed call falls back to a print window of its own (same
 * document, same print stylesheet, printed from a context that can open the
 * dialog).
 */
export function printPage(): void {
  if (typeof window.print === 'function') {
    let opened = false;
    const onBefore = (): void => {
      opened = true;
    };
    window.addEventListener('beforeprint', onBefore, { once: true });
    try {
      window.print();
    } finally {
      window.removeEventListener('beforeprint', onBefore);
    }
    if (opened) return;
  }
  if (openPrintWindow()) return;
  throw new PlatformError('printing is blocked in this frame', 'io');
}

/**
 * Prints a copy of the current document from a fresh window.
 *
 * The print stylesheet shapes the output exactly as `window.print()` would.
 * Canvas pixels do not survive HTML serialisation, so they are frozen into
 * images first; scripts are never carried over — the window is a printout,
 * not a second app.
 */
function openPrintWindow(): boolean {
  let target: Window | null = null;
  try {
    target = window.open('', '_blank');
  } catch {
    return false;
  }
  if (!target) return false;

  // The clone already carries the stylesheet links in its head.
  const clone = document.documentElement.cloneNode(true) as HTMLElement;
  for (const script of Array.from(clone.querySelectorAll('script'))) script.remove();
  const canvases = document.querySelectorAll('canvas');
  Array.from(clone.querySelectorAll('canvas')).forEach((copy, index) => {
    const source = canvases[index];
    const image = document.createElement('img');
    if (source) image.src = source.toDataURL('image/png');
    image.className = copy.className;
    image.setAttribute('style', copy.getAttribute('style') ?? '');
    image.setAttribute('aria-hidden', 'true');
    copy.replaceWith(image);
  });

  try {
    target.document.open();
    target.document.write(`<!doctype html>${clone.outerHTML}`);
    target.document.close();
    target.focus();
    target.print();
  } catch {
    try {
      target.close();
    } catch {
      // Nothing more to do — the caller raises the platform error.
    }
    return false;
  }
  return true;
}
