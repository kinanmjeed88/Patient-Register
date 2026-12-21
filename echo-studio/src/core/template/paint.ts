import type { ImageBlock, LineBlock, RectBlock, TemplateLayout, TextBlock, TextRun } from './layout';

/**
 * Structural subset of `CanvasRenderingContext2D` used by the painter.
 * Keeping it structural lets the same code paint a DOM canvas, an
 * `OffscreenCanvas`, and a recording stub in tests.
 */
export interface Canvas2D {
  fillStyle: string | CanvasGradient | CanvasPattern;
  strokeStyle: string | CanvasGradient | CanvasPattern;
  lineWidth: number;
  font: string;
  textAlign: CanvasTextAlign;
  textBaseline: CanvasTextBaseline;
  direction: CanvasDirection;
  fillRect(x: number, y: number, w: number, h: number): void;
  strokeRect(x: number, y: number, w: number, h: number): void;
  beginPath(): void;
  moveTo(x: number, y: number): void;
  lineTo(x: number, y: number): void;
  stroke(): void;
  fillText(text: string, x: number, y: number, maxWidth?: number): void;
  measureText(text: string): { width: number };
  save(): void;
  restore(): void;
  setTransform(a: number, b: number, c: number, d: number, e: number, f: number): void;
  /**
   * Optional: draws the clinic logo. Implementations that cannot decode images
   * (the recording stub used in tests, for instance) may omit it, in which case
   * the painter skips the logo instead of failing the whole page.
   */
  drawImage?(image: CanvasImageSource, x: number, y: number, width: number, height: number): void;
}

/**
 * Resolves the drawable for a logo block.
 *
 * The painter never touches the DOM itself: the caller supplies a decoder
 * (`loadImage`), which keeps `core` free of platform APIs and lets tests inject
 * a stub. Decoded images are cached by their data payload, because the preview
 * repaints on every keystroke.
 */
export interface PaintImages {
  readonly load?: (block: ImageBlock) => CanvasImageSource | null;
}

export const PAPER = '#ffffff';

export interface PaintTemplateOptions {
  /** Integer/half multiplier. 1 = on-screen A4 preview, 3 ≈ 288 dpi. */
  readonly scale?: number;
  readonly paper?: string;
  /** Decoded logo source, supplied by the platform layer (see `PaintImages`). */
  readonly images?: PaintImages;
}

export const MIN_SCALE = 1;
export const MAX_SCALE = 4;

export function clampScale(scale: number): number {
  if (!Number.isFinite(scale)) return 1;
  return Math.min(MAX_SCALE, Math.max(MIN_SCALE, Math.round(scale * 10) / 10));
}

/**
 * Paints a template layout.
 *
 * Arabic runs are written with `direction = 'rtl'` and `textAlign = 'center'`
 * (centred header) or `'right'` (labels), so the browser shapes and orders the
 * glyphs correctly instead of painting isolated letters.
 */
export function paintTemplate(
  context: Canvas2D,
  layout: TemplateLayout,
  options: PaintTemplateOptions = {},
): void {
  const scale = clampScale(options.scale ?? 1);
  const paper = options.paper ?? PAPER;

  context.save();
  context.setTransform(scale, 0, 0, scale, 0, 0);
  context.fillStyle = paper;
  context.fillRect(0, 0, layout.width, layout.height);

  for (const block of layout.blocks) {
    paintBlock(context, block, options.images);
  }

  context.restore();
}

function paintBlock(context: Canvas2D, block: TemplateLayout['blocks'][number], images?: PaintImages): void {
  switch (block.kind) {
    case 'rect':
      paintRect(context, block);
      return;
    case 'line':
      paintLine(context, block);
      return;
    case 'text':
      paintText(context, block);
      return;
    case 'image':
      paintImage(context, block, images);
      return;
    default: {
      const exhaustive: never = block;
      throw new Error(`Unsupported block ${JSON.stringify(exhaustive)}`);
    }
  }
}

function paintRect(context: Canvas2D, block: RectBlock): void {
  if (block.fill) {
    context.fillStyle = block.fill;
    context.fillRect(block.x, block.y, block.width, block.height);
  }
  if (!block.stroke) return;
  // Strokes are centred on the path, which would smear a 3 px border over 5 px
  // and make it blurry at 1×. Painting the four sides as integer-edge rectangles
  // keeps every border exactly as wide as the reference sheet, and the rect's
  // bounds stay the outer edge of the rule.
  const weight = Math.max(1, Math.round(block.lineWidth ?? 2));
  // `width`/`height` are outer extents, so the trailing rules sit one pixel
  // inside the far edge to keep the band the measured thickness.
  const x0 = Math.round(block.x);
  const y0 = Math.round(block.y);
  const x1 = Math.round(block.x + block.width);
  const y1 = Math.round(block.y + block.height);
  const edges: [number, number, number, number][] = [
    [x0, y0, x1 - x0, weight],
    [x0, y1 - weight, x1 - x0, weight],
    [x0, y0, weight, y1 - y0],
    [x1 - weight, y0, weight, y1 - y0],
  ];
  context.fillStyle = block.stroke;
  for (const [x, y, width, height] of edges) context.fillRect(x, y, width, height);
}

function paintLine(context: Canvas2D, block: LineBlock): void {
  const weight = Math.max(1, Math.round(block.width));
  const colour = block.color;
  context.fillStyle = colour;

  // Snapped to whole pixels so a 3 px rule covers exactly 3 raster rows instead
  // of spreading over 4 with soft edges — this is what keeps the sheet crisp at
  // 1× (screen) and clean at 4× (export).
  if (Math.abs(block.x1 - block.x2) <= Math.abs(block.y1 - block.y2)) {
    const left = Math.round(block.x1);
    const top = Math.round(Math.min(block.y1, block.y2));
    const bottom = Math.round(Math.max(block.y1, block.y2));
    context.fillRect(left, top, weight, Math.max(1, bottom - top));
    return;
  }
  const top = Math.round(block.y1);
  const left = Math.round(Math.min(block.x1, block.x2));
  const right = Math.round(Math.max(block.x1, block.x2));
  context.fillRect(left, top, Math.max(1, right - left), weight);
}

function paintText(context: Canvas2D, block: TextBlock): void {
  context.fillStyle = '#111111';
  // Arabic must be shaped right-to-left; set the paragraph direction explicitly
  // so the browser performs bidi resolution instead of painting raw order.
  context.direction = block.rtl ? 'rtl' : 'ltr';
  context.textAlign = block.align;
  context.textBaseline = 'alphabetic';

  if (block.runs && block.runs.length > 0) {
    paintRuns(context, block, block.runs);
    context.direction = 'ltr';
    return;
  }

  context.font = fontFor(block.weight === 'bold', block.size, block.font);
  if (block.maxWidth) context.fillText(block.text, block.x, block.y, block.maxWidth);
  else context.fillText(block.text, block.x, block.y);
  context.direction = 'ltr';
}

/**
 * Paints a formatted line run by run.
 *
 * Each run is measured with the same context that paints it, so the runs sit
 * flush against each other at every export scale. A right-to-left line is
 * anchored at its right edge and advances leftwards; an underline is drawn as a
 * whole-pixel band under the run, which keeps the PDF/PNG output crisp.
 */
function paintRuns(context: Canvas2D, block: TextBlock, runs: readonly TextRun[]): void {
  const rtl = block.rtl === true;
  context.textAlign = rtl ? 'right' : 'left';
  context.textBaseline = 'alphabetic';

  // Measure the whole line first: the layout wrapped it with the template's
  // font metrics, but the surface may substitute a wider font (Windows without
  // Times, Android, a Linux export). Condensing the line uniformly keeps it off
  // the box rule and keeps every run in proportion, instead of letting the last
  // run run over the border.
  const measured: { run: TextRun; width: number }[] = [];
  for (const run of runs) {
    if (run.text === '') continue;
    context.font = fontFor(run.bold, run.size, block.font);
    measured.push({ run, width: context.measureText(run.text).width });
  }
  const total = measured.reduce((sum, item) => sum + item.width, 0);
  const limit = block.maxWidth ?? 0;
  const factor = limit > 0 && total > limit ? limit / total : 1;

  let cursor = block.x;
  for (const { run, width } of measured) {
    context.font = fontFor(run.bold, run.size, block.font);
    const advance = width * factor;
    context.fillText(run.text, cursor, block.y, advance);
    if (run.underline) {
      const thickness = Math.max(1, Math.round(run.size / 14));
      const offset = Math.max(2, Math.round(run.size * 0.12));
      const left = rtl ? cursor - advance : cursor;
      context.fillRect(Math.round(left), Math.round(block.y + offset), Math.round(advance), thickness);
    }
    cursor += rtl ? -advance : advance;
  }
}

function fontFor(bold: boolean, size: number, family: string): string {
  return `${bold ? '700' : '400'} ${size}px ${family}`;
}

/**
 * Draws the logo when the surface supports it and a decoded source is provided.
 * A missing decoder or a failed decode leaves the header text intact, which is
 * the documented fallback for the text-only template.
 */
function paintImage(context: Canvas2D, block: ImageBlock, images?: PaintImages): void {
  if (!context.drawImage || !images?.load) return;
  const source = images.load(block);
  if (!source) return;
  context.save();
  try {
    context.drawImage(source, block.x, block.y, block.width, block.height);
  } finally {
    context.restore();
  }
}

/** Human-readable page dimensions for a given scale (used in the UI). */
export function exportSize(
  layout: TemplateLayout,
  scale: number,
): { width: number; height: number; dpi: number } {
  const clamped = clampScale(scale);
  return {
    width: Math.round(layout.width * clamped),
    height: Math.round(layout.height * clamped),
    dpi: Math.round(167.6 * clamped),
  };
}
