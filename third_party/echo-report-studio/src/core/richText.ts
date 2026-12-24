import { estimateTextWidth, startsArabic } from '@/core/render/textMetrics';

/**
 * Character formatting for the two narrative boxes (`Report` and `Conclusion`).
 *
 * The model is deliberately a *plain string + non-overlapping ranges* rather
 * than a tree of runs: the clinic's archive, search, backup and export code all
 * work on strings, so adding emphasis can never change what a report *is*. A
 * range is a half-open `[start, end)` slice of the text and carries the whole
 * style of that slice, which keeps every consumer (canvas, Word, on-page editor)
 * deterministic and cheap to render.
 */

/** Size multipliers offered by the formatting toolbar, smallest first. */
export const SIZE_STEPS = [1, 1.3, 1.6] as const;
export type SizeStep = (typeof SIZE_STEPS)[number];

export interface TextFormat {
  readonly bold: boolean;
  readonly underline: boolean;
  /** Multiplier of the box's body size; one of {@link SIZE_STEPS}. */
  readonly scale: number;
}

/** Style of text that has not been formatted. */
export const PLAIN_FORMAT: TextFormat = { bold: false, underline: false, scale: 1 };

export interface FormatSpan {
  readonly start: number;
  readonly end: number;
  readonly format: TextFormat;
}

export interface RichText {
  readonly text: string;
  readonly spans: readonly FormatSpan[];
}

/** One contiguous piece of text sharing a single style. */
export interface RichTextRun {
  readonly text: string;
  readonly format: TextFormat;
}

/** A wrapped line of rich text, ready to be painted or written to Word. */
export interface RichLine {
  readonly runs: readonly RichTextRun[];
  /** Largest type size on the line, in px at the layout's base size. */
  readonly size: number;
  readonly rtl: boolean;
}

/** The formatting carried by one narrative box. */
export interface NarrativeFormatting {
  readonly report: readonly FormatSpan[];
  readonly conclusion: readonly FormatSpan[];
}

export function plainRichText(text = ''): RichText {
  return { text, spans: [] };
}

/**
 * The range with any line break taken out of it: formatting never covers a
 * `\n`, which lives in the model but not on screen.
 */
export function rangeWithoutLineBreaks(
  text: string,
  start: number,
  end: number,
): { start: number; end: number } {
  const range = clampRange(text, start, end);
  let from = range.start;
  let to = range.end;
  while (from < to && text[from] === '\n') from += 1;
  while (to > from && text[to - 1] === '\n') to -= 1;
  return { start: from, end: to };
}

/** Builds a validated `RichText`; spans outside the text are dropped. */
export function richTextOf(text: string, spans?: readonly FormatSpan[] | null): RichText {
  return { text, spans: normaliseSpans(spans, text.length) };
}

export function isPlainFormat(format: TextFormat): boolean {
  return !format.bold && !format.underline && format.scale === 1;
}

export function formatsEqual(left: TextFormat, right: TextFormat): boolean {
  return left.bold === right.bold && left.underline === right.underline && left.scale === right.scale;
}

/** Snaps an arbitrary number onto the supported size steps. */
export function snapScale(value: number): number {
  if (!Number.isFinite(value) || value <= 0) return 1;
  let best: number = SIZE_STEPS[0]!;
  for (const step of SIZE_STEPS) {
    if (Math.abs(step - value) < Math.abs(best - value)) best = step;
  }
  return best;
}

/** Defensive parse of a persisted/untrusted format. */
export function normaliseFormat(value: unknown): TextFormat {
  const record = typeof value === 'object' && value !== null ? (value as Record<string, unknown>) : {};
  return {
    bold: record['bold'] === true,
    underline: record['underline'] === true,
    scale: snapScale(Number(record['scale'])),
  };
}

function clampIndex(value: unknown, length: number): number {
  const numeric = Math.trunc(Number(value));
  if (!Number.isFinite(numeric) || numeric <= 0) return 0;
  return Math.min(length, numeric);
}

/**
 * Normalises spans for `length` characters: clipped, sorted, non-overlapping and
 * merged whenever neighbours share a style. Later spans win over earlier ones on
 * overlap, which makes a hand-edited backup deterministic instead of ambiguous.
 */
export function normaliseSpans(spans: unknown, length: number): FormatSpan[] {
  if (!Array.isArray(spans) || length <= 0) return [];
  // Filled, not sparse: `forEach` skips holes, which would silently extend the
  // last span to the end of the text.
  const formats: (TextFormat | undefined)[] = new Array(length).fill(undefined);
  for (const entry of spans) {
    if (typeof entry !== 'object' || entry === null) continue;
    const record = entry as Record<string, unknown>;
    const start = clampIndex(record['start'], length);
    const end = clampIndex(record['end'], length);
    if (end <= start) continue;
    const format = normaliseFormat(record['format']);
    if (isPlainFormat(format)) continue;
    for (let index = start; index < end; index += 1) formats[index] = format;
  }
  return spansFromFormats(formats);
}

/** Turns a per-character style map into the minimal list of spans. */
export function spansFromFormats(formats: readonly (TextFormat | undefined)[]): FormatSpan[] {
  const spans: FormatSpan[] = [];
  let start = -1;
  let current: TextFormat | undefined;

  const close = (end: number): void => {
    if (start >= 0 && current && end > start) spans.push({ start, end, format: current });
    start = -1;
    current = undefined;
  };

  formats.forEach((format, index) => {
    const active = format && !isPlainFormat(format) ? format : undefined;
    if (!active) {
      close(index);
      return;
    }
    if (current && formatsEqual(current, active)) return;
    close(index);
    start = index;
    current = active;
  });
  close(formats.length);
  return spans;
}

/** Resolved style of every character (index-aligned with `text`). */
export function characterFormats(rich: RichText): TextFormat[] {
  const formats: TextFormat[] = new Array(rich.text.length).fill(PLAIN_FORMAT);
  for (const span of rich.spans) {
    const start = Math.max(0, Math.min(rich.text.length, span.start));
    const end = Math.max(start, Math.min(rich.text.length, span.end));
    for (let index = start; index < end; index += 1) formats[index] = span.format;
  }
  return formats;
}

/** Style of the character at `index` (plain outside the text). */
export function formatAt(rich: RichText, index: number): TextFormat {
  if (index < 0 || index >= rich.text.length) return PLAIN_FORMAT;
  for (const span of rich.spans) {
    if (index >= span.start && index < span.end) return span.format;
  }
  return PLAIN_FORMAT;
}

/** Style shown by the toolbar for a range: the style of its first character. */
export function rangeFormat(rich: RichText, start: number, end: number): TextFormat {
  const first = rangeWithoutLineBreaks(rich.text, start, end);
  if (first.start === first.end) return formatAt(rich, start);
  return formatAt(rich, first.start);
}

function clampRange(text: string, start: number, end: number): { start: number; end: number } {
  const length = text.length;
  const from = Math.max(0, Math.min(length, Math.trunc(start)));
  const to = Math.max(from, Math.min(length, Math.trunc(end)));
  return { start: from, end: to };
}

/**
 * Word under a collapsed caret, so formatting a single word needs no dragging.
 * A caret in whitespace keeps an empty range (nothing to format).
 */
export function wordRangeAround(text: string, start: number, end: number): { start: number; end: number } {
  const range = clampRange(text, start, end);
  if (range.end > range.start) return range;
  const caret = range.start;
  const isWordChar = (char: string | undefined): boolean => !!char && !/\s/.test(char);
  let from = caret;
  let to = caret;
  while (from > 0 && isWordChar(text[from - 1])) from -= 1;
  while (to < text.length && isWordChar(text[to])) to += 1;
  return { start: from, end: to };
}

/** Applies `update` to every character inside `[start, end)`. */
export function applyFormat(
  rich: RichText,
  start: number,
  end: number,
  update: (current: TextFormat) => TextFormat,
): RichText {
  const range = rangeWithoutLineBreaks(rich.text, start, end);
  if (range.end <= range.start) return rich;
  const formats = characterFormats(rich);
  for (let index = range.start; index < range.end; index += 1) {
    formats[index] = update(formats[index] ?? PLAIN_FORMAT);
  }
  return { text: rich.text, spans: spansFromFormats(formats) };
}

/** `true` when every character of the range already carries `predicate`. */
function everyFormat(
  rich: RichText,
  start: number,
  end: number,
  predicate: (format: TextFormat) => boolean,
): boolean {
  const range = rangeWithoutLineBreaks(rich.text, start, end);
  if (range.end <= range.start) return false;
  const formats = characterFormats(rich);
  for (let index = range.start; index < range.end; index += 1) {
    if (!predicate(formats[index] ?? PLAIN_FORMAT)) return false;
  }
  return true;
}

function maxScale(rich: RichText, start: number, end: number): number {
  const range = rangeWithoutLineBreaks(rich.text, start, end);
  const formats = characterFormats(rich);
  let max = 1;
  for (let index = range.start; index < range.end; index += 1) {
    max = Math.max(max, formats[index]?.scale ?? 1);
  }
  return max;
}

export function toggleBold(rich: RichText, start: number, end: number): RichText {
  const bold = !everyFormat(rich, start, end, (format) => format.bold);
  return applyFormat(rich, start, end, (format) => ({ ...format, bold }));
}

export function toggleUnderline(rich: RichText, start: number, end: number): RichText {
  const underline = !everyFormat(rich, start, end, (format) => format.underline);
  return applyFormat(rich, start, end, (format) => ({ ...format, underline }));
}

/**
 * Grows the range to the next size step (Normal → Large → Larger).
 *
 * Stepping, not cycling: the toolbar offers separate enlarge and shrink
 * buttons, so pressing "enlarge" at the largest size must simply stay there
 * instead of jumping back to normal.
 */
export function growScale(rich: RichText, start: number, end: number): RichText {
  const current = maxScale(rich, start, end);
  const next = SIZE_STEPS.find((step) => step > current + 0.01) ?? SIZE_STEPS[SIZE_STEPS.length - 1]!;
  if (next === current) return rich;
  return applyFormat(rich, start, end, (format) => ({ ...format, scale: next }));
}

/** Shrinks the range to the previous size step (Larger → Large → Normal). */
export function shrinkScale(rich: RichText, start: number, end: number): RichText {
  const current = maxScale(rich, start, end);
  const reversed = [...SIZE_STEPS].reverse();
  const next = reversed.find((step) => step < current - 0.01) ?? SIZE_STEPS[0]!;
  if (next === current) return rich;
  return applyFormat(rich, start, end, (format) => ({ ...format, scale: next }));
}

export function clearFormat(rich: RichText, start: number, end: number): RichText {
  return applyFormat(rich, start, end, () => PLAIN_FORMAT);
}

/**
 * Keeps formatting attached to its text after an edit.
 *
 * Edits are described by their common prefix and suffix; everything between is
 * the replaced region. A span that crosses the region stays attached to the text
 * around it, a span inside a deletion disappears, and text typed inside a styled
 * span inherits that style — which is what a clinician expects from an editor.
 */
export function reconcile(previous: RichText, nextText: string): RichText {
  const before = previous.text;
  if (before === nextText) return previous;

  const limit = Math.min(before.length, nextText.length);
  let prefix = 0;
  while (prefix < limit && before[prefix] === nextText[prefix]) prefix += 1;
  let suffix = 0;
  while (
    suffix < limit - prefix &&
    before[before.length - 1 - suffix] === nextText[nextText.length - 1 - suffix]
  ) {
    suffix += 1;
  }

  const replacedEnd = before.length - suffix;
  const delta = nextText.length - before.length;
  if (previous.spans.length === 0) return { text: nextText, spans: [] };

  // A boundary strictly before the edit keeps its offset; a boundary after it
  // shifts by the length difference. Boundaries inside the replaced region
  // collapse onto the edit point, so a span that loses all its characters is
  // dropped instead of being stretched over the new text.
  const mapStart = (index: number): number => {
    if (index < prefix) return index;
    if (index >= replacedEnd) return index + delta;
    return prefix;
  };
  const mapEnd = (index: number): number => {
    if (index < prefix) return index;
    if (index >= replacedEnd) return index + delta;
    // The caret sat inside the span, so whatever was typed inherits its style.
    return prefix + Math.max(0, delta);
  };

  const spans: FormatSpan[] = [];
  for (const span of previous.spans) {
    const start = mapStart(span.start);
    const end = mapEnd(span.end);
    if (end > start) spans.push({ start, end, format: span.format });
  }
  return richTextOf(nextText, spans);
}

/**
 * A formatting action, as offered by the toolbar. Formatting is limited to the
 * two narrative boxes, so this vocabulary is intentionally tiny.
 */
export type FormatAction = 'bold' | 'underline' | 'grow' | 'shrink' | 'clear';

/**
 * Applies a toolbar action to a selection.
 *
 * A collapsed caret formats the word it sits in, which is the behaviour a
 * clinician gets from every word processor: click a word, press bold.
 */
export function applyFormatAction(
  rich: RichText,
  start: number,
  end: number,
  action: FormatAction,
): RichText {
  const range = wordRangeAround(rich.text, start, end);
  if (range.end <= range.start) return rich;
  switch (action) {
    case 'bold':
      return toggleBold(rich, range.start, range.end);
    case 'underline':
      return toggleUnderline(rich, range.start, range.end);
    case 'grow':
      return growScale(rich, range.start, range.end);
    case 'shrink':
      return shrinkScale(rich, range.start, range.end);
    case 'clear':
      return clearFormat(rich, range.start, range.end);
    default:
      return rich;
  }
}

/**
 * Capitalises the first letter of every line.
 *
 * Reports are dictated as sentences and every new line must open with a capital
 * letter. Only Latin letters carry case, so the transform is a no-op for Arabic
 * text; where it does apply (`a` → `A`) it is length-preserving, which keeps
 * caret offsets and formatting spans valid while the clinician types.
 *
 * Leading spaces and tabs are skipped so an indented line is capitalised too.
 */
export function uppercaseLineStarts(text: string): string {
  if (!/[a-z]/.test(text)) return text;
  let result = '';
  let atLineStart = true;
  for (const char of text) {
    if (char === '\n') {
      atLineStart = true;
      result += char;
      continue;
    }
    if (atLineStart) {
      if (char === ' ' || char === '\t') {
        result += char;
        continue;
      }
      atLineStart = false;
      const upper = char.toUpperCase();
      // Length-changing cases (e.g. ß → SS) are left alone: offsets must hold.
      result += upper.length === 1 ? upper : char;
      continue;
    }
    result += char;
  }
  return result;
}

/** Same transform for a rich value; spans stay valid (the length is unchanged). */
export function normaliseLineStarts(rich: RichText): RichText {
  const text = uppercaseLineStarts(rich.text);
  return text === rich.text ? rich : { text, spans: rich.spans };
}

/** Contiguous runs covering the whole text, styles merged. */
export function richTextRuns(rich: RichText): RichTextRun[] {
  const formats = characterFormats(rich);
  const runs: { text: string; format: TextFormat }[] = [];
  let text = '';
  let current: TextFormat = formats[0] ?? PLAIN_FORMAT;

  for (let index = 0; index < rich.text.length; index += 1) {
    const format = formats[index] ?? PLAIN_FORMAT;
    const char = rich.text[index]!;
    if (text === '') {
      current = format;
      text = char;
      continue;
    }
    if (formatsEqual(format, current)) {
      text += char;
      continue;
    }
    runs.push({ text, format: current });
    text = char;
    current = format;
  }
  if (text !== '') runs.push({ text, format: current });
  return runs;
}

/** Paragraphs (split on `\n`) of styled runs; an empty text yields one paragraph. */
export function richTextParagraphs(rich: RichText): RichTextRun[][] {
  const paragraphs: RichTextRun[][] = [[]];
  for (const run of richTextRuns(rich)) {
    const pieces = run.text.split('\n');
    pieces.forEach((piece, index) => {
      if (index > 0) paragraphs.push([]);
      if (piece !== '') paragraphs[paragraphs.length - 1]!.push({ text: piece, format: run.format });
    });
  }
  return paragraphs;
}

const BOLD_WIDTH_FACTOR = 1.03;
const SPACE_PATTERN = /\s/;

function runWidth(text: string, format: TextFormat, baseSize: number): number {
  return estimateTextWidth(text, baseSize * format.scale) * (format.bold ? BOLD_WIDTH_FACTOR : 1);
}

interface Atom {
  readonly text: string;
  readonly format: TextFormat;
  readonly space: boolean;
}

/**
 * Wraps rich text to `maxWidth` at `baseSize`, honouring explicit newlines.
 *
 * The algorithm is the same word wrapping the plain layout used, extended to
 * per-run type sizes: a line breaks when the next word would overflow, an
 * over-long token is broken by character, trailing spaces are dropped, and the
 * line height follows the largest run on that line.
 */
export function wrapRichText(rich: RichText, maxWidth: number, baseSize: number): RichLine[] {
  const lines: RichLine[] = [];
  const formats = characterFormats(rich);

  const paragraphs: Atom[][] = [[]];
  let atom: { text: string; format: TextFormat; space: boolean } | null = null;

  for (let index = 0; index < rich.text.length; index += 1) {
    const char = rich.text[index]!;
    if (char === '\r') continue;
    if (char === '\n') {
      pushAtom(atom, paragraphs);
      atom = null;
      paragraphs.push([]);
      continue;
    }
    const format = formats[index] ?? PLAIN_FORMAT;
    const space = SPACE_PATTERN.test(char);
    if (atom && atom.space === space && formatsEqual(atom.format, format)) {
      atom.text += char;
      continue;
    }
    pushAtom(atom, paragraphs);
    atom = { text: char, format, space };
  }
  pushAtom(atom, paragraphs);

  for (const atoms of paragraphs) wrapParagraph(atoms, maxWidth, baseSize, lines);
  return lines.length > 0 ? lines : [{ runs: [], size: baseSize, rtl: false }];
}

function pushAtom(
  atom: { text: string; format: TextFormat; space: boolean } | null,
  paragraphs: Atom[][],
): void {
  if (!atom) return;
  paragraphs[paragraphs.length - 1]!.push(atom);
}

function wrapParagraph(atoms: readonly Atom[], maxWidth: number, baseSize: number, lines: RichLine[]): void {
  let current: { text: string; format: TextFormat }[] = [];
  let width = 0;

  const append = (text: string, format: TextFormat, advance: number): void => {
    const last = current[current.length - 1];
    if (last && formatsEqual(last.format, format)) {
      current[current.length - 1] = { text: last.text + text, format };
    } else {
      current.push({ text, format });
    }
    width += advance;
  };

  const flush = (): void => {
    // Trailing spaces must never widen a line or push it past the box.
    while (current.length > 0) {
      const last = current[current.length - 1]!;
      const trimmed = last.text.replace(/\s+$/u, '');
      if (trimmed !== '') {
        current[current.length - 1] = { text: trimmed, format: last.format };
        break;
      }
      current = current.slice(0, -1);
    }
    const text = current.map((run) => run.text).join('');
    let size = baseSize;
    for (const run of current) size = Math.max(size, baseSize * run.format.scale);
    lines.push({ runs: current, size, rtl: text.trim() === '' ? false : startsArabic(text) });
    current = [];
    width = 0;
  };

  // Group consecutive non-space atoms into words so a word split by two styles
  // still wraps as one word.
  const tokens: { atoms: Atom[]; width: number; space: boolean }[] = [];
  for (const atom of atoms) {
    const tokenWidth = runWidth(atom.text, atom.format, baseSize);
    const last = tokens[tokens.length - 1];
    if (last && last.space === atom.space && !atom.space) {
      last.atoms.push(atom);
      last.width += tokenWidth;
    } else {
      tokens.push({ atoms: [atom], width: tokenWidth, space: atom.space });
    }
  }

  for (const token of tokens) {
    if (token.space) {
      // Leading spaces of a line are dropped; inner spaces are kept.
      if (current.length === 0) continue;
      for (const atom of token.atoms)
        append(atom.text, atom.format, runWidth(atom.text, atom.format, baseSize));
      continue;
    }
    if (current.length > 0 && width + token.width > maxWidth) flush();
    if (token.width <= maxWidth) {
      for (const atom of token.atoms)
        append(atom.text, atom.format, runWidth(atom.text, atom.format, baseSize));
      continue;
    }
    // An over-long word is broken by character so clinical abbreviations never
    // overflow the printed box.
    let chunk = '';
    let chunkWidth = 0;
    for (const atom of token.atoms) {
      for (const char of atom.text) {
        const advance = runWidth(char, atom.format, baseSize);
        if (chunk !== '' && width + chunkWidth + advance > maxWidth) {
          // The chunk belongs to the atom's own style; flush the line then start
          // a new one that keeps the current character's style.
          append(chunk, atom.format, chunkWidth);
          flush();
          chunk = '';
          chunkWidth = 0;
        }
        chunk += char;
        chunkWidth += advance;
      }
      if (chunk !== '') {
        append(chunk, atom.format, chunkWidth);
        chunk = '';
        chunkWidth = 0;
      }
    }
  }

  flush();
}

/** Plain text of a rich value (search, file names, accessibility). */
export function plainText(rich: RichText): string {
  return rich.text;
}

/** `true` when the value has no text at all. */
export function isRichTextEmpty(rich: RichText): boolean {
  return rich.text.trim() === '';
}

/** Builds a `RichText` from a persisted string/object pair. */
export function richTextFrom(text: unknown, spans: unknown): RichText {
  const value = typeof text === 'string' ? text : typeof text === 'number' ? String(text) : '';
  return richTextOf(value, normaliseSpans(spans, value.length));
}
