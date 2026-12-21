import '@testing-library/jest-dom/vitest';
import 'fake-indexeddb/auto';
import { resetDatabaseConnection } from '@/services/database';
import { setPlatform } from '@/platform';
import { resetClinicImageCache } from '@/services/clinicImage';

/**
 * Global test hygiene: every test starts from an empty IndexedDB connection
 * cache, no banner cache and no platform override, so ordering never matters.
 */
beforeEach(async () => {
  await resetDatabaseConnection();
  setPlatform(null);
  resetClinicImageCache();
});

// jsdom has no canvas implementation; the report preview and image export call
// `getContext('2d')`. A minimal recorder keeps those code paths exercised
// without adding the native `canvas` dependency. jsdom's own stub logs
// "Not implemented" errors, so the stub is always replaced in tests.
if (typeof HTMLCanvasElement !== 'undefined') {
  HTMLCanvasElement.prototype.getContext = function getContext(this: HTMLCanvasElement) {
    return createRecorderContext() as unknown as CanvasRenderingContext2D;
  } as unknown as typeof HTMLCanvasElement.prototype.getContext;

  HTMLCanvasElement.prototype.toDataURL = function toDataURL(this: HTMLCanvasElement) {
    return 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';
  };
}

export function createRecorderContext(): Record<string, unknown> {
  const calls: string[] = [];
  const context = {
    calls,
    fillStyle: '#000',
    strokeStyle: '#000',
    lineWidth: 1,
    font: '',
    textAlign: 'left',
    textBaseline: 'alphabetic',
    fillRect: (x: number, y: number, w: number, h: number) => calls.push(`fillRect ${x} ${y} ${w} ${h}`),
    strokeRect: (x: number, y: number, w: number, h: number) => calls.push(`strokeRect ${x} ${y} ${w} ${h}`),
    beginPath: () => calls.push('beginPath'),
    moveTo: (x: number, y: number) => calls.push(`moveTo ${x} ${y}`),
    lineTo: (x: number, y: number) => calls.push(`lineTo ${x} ${y}`),
    stroke: () => calls.push('stroke'),
    fillText: (text: string, x: number, y: number) => calls.push(`fillText ${text} ${x} ${y}`),
    drawImage: () => calls.push('drawImage'),
    measureText: (text: string) => ({ width: text.length * 6 }),
    save: () => calls.push('save'),
    restore: () => calls.push('restore'),
    setTransform: () => calls.push('setTransform'),
    // Text measuring is a no-op in jsdom; the layout uses its own metrics engine.
    direction: 'ltr',
  };
  return context;
}
