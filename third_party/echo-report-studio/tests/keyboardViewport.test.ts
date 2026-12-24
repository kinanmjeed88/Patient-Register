import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { describe, expect, it } from 'vitest';

/**
 * Regression guards for the on-screen keyboard behaviour.
 *
 * Typing in a sheet field used to shrink the whole paper to a tiny
 * thumbnail: `interactive-widget=resizes-content` shrank the layout
 * viewport when the keyboard opened, and the paper width is derived from
 * the viewport height (`100svh`), so the sheet collapsed with it. The
 * keyboard must instead FLOAT OVER the page (`overlays-content`) and the
 * paper must be sized from `100lvh`, which the keyboard never changes.
 */

const ROOT = process.cwd();
const INDEX_HTML = readFileSync(join(ROOT, 'index.html'), 'utf8');
const APP_CSS = readFileSync(join(ROOT, 'src/styles/app.css'), 'utf8');
const RICH_EDITOR = readFileSync(join(ROOT, 'src/ui/components/RichTextEditor.tsx'), 'utf8');

describe('keyboard viewport behaviour', () => {
  it('lets the keyboard overlay the page instead of resizing it', () => {
    expect(INDEX_HTML).toContain('interactive-widget=overlays-content');
    expect(INDEX_HTML).not.toContain('interactive-widget=resizes-content');
  });

  it('sizes the editable paper by available width, immune to the keyboard', () => {
    expect(APP_CSS).toContain('max-width: min(1200px, 100%)');
    // Height-derived sizing (`100lvh`/`100svh` calc()s) shrank the sheet
    // on wide windows and could follow the keyboard; width never changes
    // while typing. The words may still appear in explanatory comments.
    expect(APP_CSS).not.toContain('(100svh');
    expect(APP_CSS).not.toContain('100lvh - var(--shell-top)');
  });

  it('clamps the floating editing bar into the visible (above-keyboard) area', () => {
    expect(RICH_EDITOR).toContain('visualViewport');
  });
});
