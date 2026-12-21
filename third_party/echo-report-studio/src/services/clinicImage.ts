import { clinicLogoDataUrl, type ClinicLogo } from '@/core/clinic';
import type { PaintImages } from '@/core/template/paint';
import type { ImageBlock } from '@/core/template/layout';

/**
 * Decodes clinic logos for the canvas.
 *
 * `core` cannot touch the DOM, so decoding lives here and is handed to the
 * painter as a `PaintImages` decoder. Three consumers share one cache:
 *  - the on-screen sheet (synchronous: paints without the logo, repaints when it
 *    arrives — the listener below is what triggers that repaint),
 *  - the PNG/JPEG export (awaits the decode so a printed page never loses the
 *    logo),
 *  - the Word writer, which embeds the original bytes and needs no decode.
 */

type Entry = {
  image: HTMLImageElement | null;
  settled: Promise<HTMLImageElement | null>;
  resolve: (image: HTMLImageElement | null) => void;
  done: boolean;
};

const cache = new Map<string, Entry>();
/** Bounded so trying many logos cannot grow the heap without limit. */
const CACHE_LIMIT = 6;
/** A broken or huge image must never block the page: paint without it. */
const LOAD_TIMEOUT_MS = 4000;

const listeners = new Set<() => void>();

function keyOf(logo: ClinicLogo): string {
  // Cheap identity: the payload tail differs for different images and the
  // length/size pair avoids hashing a multi-megabyte string on every repaint.
  return `${logo.mimeType}:${logo.width}x${logo.height}:${logo.data.length}:${logo.data.slice(-64)}`;
}

function createEntry(logo: ClinicLogo): Entry {
  let resolve: (image: HTMLImageElement | null) => void = () => undefined;
  const settled = new Promise<HTMLImageElement | null>((done) => {
    resolve = done;
  });
  const entry: Entry = { image: null, settled, resolve, done: false };

  const finish = (image: HTMLImageElement | null): void => {
    if (entry.done) return;
    entry.done = true;
    entry.image = image;
    entry.resolve(image);
    for (const listener of listeners) listener();
  };

  if (typeof Image === 'undefined') {
    finish(null);
    return entry;
  }

  const image = new Image();
  image.decoding = 'async';
  image.alt = '';
  image.onload = () => finish(image);
  // A broken payload settles as "no image" once; the cached entry then keeps
  // the page from retrying the decode on every repaint.
  image.onerror = () => finish(null);
  image.src = clinicLogoDataUrl(logo);
  window.setTimeout(() => finish(entry.image), LOAD_TIMEOUT_MS);
  return entry;
}

function entryFor(logo: ClinicLogo): Entry {
  const key = keyOf(logo);
  const existing = cache.get(key);
  if (existing) return existing;
  const entry = createEntry(logo);
  cache.set(key, entry);
  if (cache.size > CACHE_LIMIT) {
    const oldest = cache.keys().next();
    if (!oldest.done) cache.delete(oldest.value);
  }
  return entry;
}

/** Synchronous lookup used by the painter: ready image, or `null` + background load. */
function load(block: ImageBlock): CanvasImageSource | null {
  return entryFor(block.source).image;
}

/** Awaits the decode; resolves `null` when the image cannot be displayed. */
export function ensureClinicLogo(logo: ClinicLogo): Promise<HTMLImageElement | null> {
  return entryFor(logo).settled;
}

/** Notifies when a logo finished decoding, so the sheet can repaint once. */
export function subscribeToClinicImages(listener: () => void): () => void {
  listeners.add(listener);
  return () => {
    listeners.delete(listener);
  };
}

const DECODER: PaintImages = { load };

/** Stable `PaintImages` singleton (a new object per render would repaint forever). */
export function clinicImageCache(): PaintImages {
  return DECODER;
}

/** Test seam — drops decoded logos between cases. */
export function resetClinicImageCache(): void {
  cache.clear();
  listeners.clear();
}
