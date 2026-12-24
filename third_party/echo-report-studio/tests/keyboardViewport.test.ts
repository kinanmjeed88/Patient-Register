import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { describe, expect, it } from 'vitest';

/**
 * Regression guards for the editor viewport behaviour.
 *
 * Typing in a sheet field used to shrink the whole paper to a tiny
 * thumbnail: `interactive-widget=resizes-content` shrank the layout
 * viewport when the keyboard opened, and the paper was sized from the
 * viewport height, so the sheet collapsed with it. The keyboard must
 * instead FLOAT OVER the page (`overlays-content`).
 *
 * The whole A4 sheet must also fit inside the fixed editor workspace
 * BESIDE the side rail that holds every control, with no pinch zoom and
 * no page scrolling underneath translucent sticky bars: EditableSheet
 * fits the sheet to BOTH dimensions of its viewport, and the editor
 * layout itself never scrolls.
 */

const ROOT = process.cwd();
const INDEX_HTML = readFileSync(join(ROOT, 'index.html'), 'utf8');
const APP_CSS = readFileSync(join(ROOT, 'src/styles/app.css'), 'utf8');
const RICH_EDITOR = readFileSync(join(ROOT, 'src/ui/components/RichTextEditor.tsx'), 'utf8');
const EDITABLE_SHEET = readFileSync(join(ROOT, 'src/ui/components/EditableSheet.tsx'), 'utf8');

describe('keyboard viewport behaviour', () => {
  it('lets the keyboard overlay the page instead of resizing it', () => {
    expect(INDEX_HTML).toContain('interactive-widget=overlays-content');
    expect(INDEX_HTML).not.toContain('interactive-widget=resizes-content');
  });

  it('fits the whole paper into the fixed editor viewport beside the side rail, immune to the keyboard', () => {
    // The editor is a clipped fixed-height row layout, not a scrolling
    // page: every control sits in the side rail and the sheet area clips
    // instead of scrolling under anything.
    expect(APP_CSS).toContain('.app-editor');
    expect(APP_CSS).toContain('.editor-rail');
    expect(APP_CSS).toContain('.main-editor');
    expect(APP_CSS).toContain('max-width: none');
    expect(APP_CSS).toContain('place-items: center');
    // Fit uses both viewport dimensions against the A4 aspect ratio...
    expect(EDITABLE_SHEET).toContain('entry.contentRect.height');
    expect(EDITABLE_SHEET).toContain('Math.min(width,');
    expect(EDITABLE_SHEET).toContain('TEMPLATE_HEIGHT');
    // ...and never the removed width-only cap or height-derived viewport
    // formulas that collapsed with the keyboard / shrank on wide windows.
    // (The words may still appear in explanatory comments.)
    expect(APP_CSS).not.toContain('max-width: min(1200px, 100%)');
    expect(APP_CSS).not.toContain('(100svh');
    expect(APP_CSS).not.toContain('100lvh - var(--shell-top)');
  });

  it('has no pinch zoom that could move the sheet over the bars', () => {
    expect(EDITABLE_SHEET).not.toContain('useSheetZoom');
  });

  it('clamps the floating editing bar into the visible (above-keyboard) area', () => {
    expect(RICH_EDITOR).toContain('visualViewport');
  });
});
