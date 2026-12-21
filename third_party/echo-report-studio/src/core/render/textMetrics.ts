/**
 * Deterministic text measurement for the report layout.
 *
 * The layout must be identical in three places: the JSDOM tests, the browser
 * preview and the canvas export. Relying on `CanvasRenderingContext2D.measureText`
 * would make the first two disagree with the browser (jsdom has no font engine)
 * and would make exported page heights machine-dependent. Instead we use the
 * advance widths of Times New Roman (the template's font) expressed in em, which
 * is accurate to a few percent and, more importantly, stable everywhere.
 */

/** Times New Roman advance widths (in em) for printable ASCII. */
const TIMES_WIDTHS: readonly number[] = (() => {
  const widths = new Array<number>(128).fill(0.5);
  const table: Record<string, number> = {
    ' ': 0.25,
    '!': 0.333,
    '"': 0.408,
    '#': 0.5,
    $: 0.5,
    '%': 0.833,
    '&': 0.778,
    "'": 0.18,
    '(': 0.333,
    ')': 0.333,
    '*': 0.5,
    '+': 0.564,
    ',': 0.25,
    '-': 0.333,
    '.': 0.25,
    '/': 0.278,
    ':': 0.278,
    ';': 0.278,
    '<': 0.564,
    '=': 0.564,
    '>': 0.564,
    '?': 0.444,
    '@': 0.921,
    '[': 0.333,
    '\\': 0.278,
    ']': 0.333,
    '^': 0.469,
    _: 0.5,
    '`': 0.333,
    '{': 0.48,
    '|': 0.2,
    '}': 0.48,
    '~': 0.541,
  };
  for (const [char, width] of Object.entries(table)) widths[char.charCodeAt(0)] = width;
  // Digits are uniform in Times (tabular figures).
  for (let code = 48; code <= 57; code += 1) widths[code] = 0.5;
  // Lowercase.
  const lower: Record<string, number> = {
    a: 0.444,
    b: 0.5,
    c: 0.444,
    d: 0.5,
    e: 0.444,
    f: 0.333,
    g: 0.5,
    h: 0.5,
    i: 0.278,
    j: 0.278,
    k: 0.5,
    l: 0.278,
    m: 0.778,
    n: 0.5,
    o: 0.5,
    p: 0.5,
    q: 0.5,
    r: 0.333,
    s: 0.389,
    t: 0.278,
    u: 0.5,
    v: 0.5,
    w: 0.722,
    x: 0.5,
    y: 0.5,
    z: 0.444,
  };
  for (const [char, width] of Object.entries(lower)) widths[char.charCodeAt(0)] = width;
  // Uppercase.
  const upper: Record<string, number> = {
    A: 0.722,
    B: 0.667,
    C: 0.667,
    D: 0.722,
    E: 0.611,
    F: 0.556,
    G: 0.722,
    H: 0.722,
    I: 0.333,
    J: 0.389,
    K: 0.722,
    L: 0.611,
    M: 0.889,
    N: 0.722,
    O: 0.722,
    P: 0.556,
    Q: 0.722,
    R: 0.667,
    S: 0.556,
    T: 0.611,
    U: 0.722,
    V: 0.722,
    W: 0.944,
    X: 0.722,
    Y: 0.722,
    Z: 0.611,
  };
  for (const [char, width] of Object.entries(upper)) widths[char.charCodeAt(0)] = width;
  return widths;
})();

/** Average advance for non-Latin scripts (Arabic Naskh sits near 0.5 em). */
const NON_LATIN_WIDTH = 0.5;

/** Extra advance applied to Arabic letters that connect on both sides. */
const ARABIC_JOIN_BONUS = 0.02;

export function isArabicText(value: string): boolean {
  return /[\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF\uFB50-\uFDFF\uFE70-\uFEFF]/.test(value);
}

/** Estimated advance width of `text` rendered at `sizePx`. */
export function estimateTextWidth(text: string, sizePx: number): number {
  let em = 0;
  for (const char of text) {
    const code = char.codePointAt(0) ?? 0;
    if (code < 128) {
      em += TIMES_WIDTHS[code]!;
    } else {
      em += NON_LATIN_WIDTH + ARABIC_JOIN_BONUS;
    }
  }
  return em * sizePx;
}

/** Leave room for Arabic marks and descenders on adjacent lines. */
export function lineHeightFor(sizePx: number): number {
  return Math.ceil(sizePx * 1.18);
}

/**
 * Wraps `text` to `maxWidth` px. Words longer than the line are broken by
 * character so clinical abbreviations can never overflow their box.
 */
export function wrapToWidth(text: string, maxWidth: number, sizePx: number): string[] {
  const paragraphs = text.split(/\r?\n/);
  const lines: string[] = [];

  for (const paragraph of paragraphs) {
    const trimmed = paragraph.trimEnd();
    if (trimmed === '') {
      lines.push('');
      continue;
    }
    const words = trimmed.split(/\s+/);
    let current = '';
    for (const word of words) {
      const candidate = current === '' ? word : `${current} ${word}`;
      if (estimateTextWidth(candidate, sizePx) <= maxWidth) {
        current = candidate;
        continue;
      }
      if (current !== '') lines.push(current);
      if (estimateTextWidth(word, sizePx) <= maxWidth) {
        current = word;
        continue;
      }
      // Break an over-long token by character.
      let chunk = '';
      for (const char of word) {
        if (estimateTextWidth(chunk + char, sizePx) > maxWidth && chunk !== '') {
          lines.push(chunk);
          chunk = char;
        } else {
          chunk += char;
        }
      }
      current = chunk;
    }
    lines.push(current);
  }

  return lines.length > 0 ? lines : [''];
}

/** Number of visual lines a text block occupies inside `maxWidth`. */
export function countLines(text: string, maxWidth: number, sizePx: number): number {
  return wrapToWidth(text, maxWidth, sizePx).length;
}

export function startsArabic(text: string): boolean {
  return isArabicText(text.match(/\p{L}/u)?.[0] ?? '');
}
