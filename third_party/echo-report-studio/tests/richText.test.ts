import { describe, expect, it } from 'vitest';
import {
  PLAIN_FORMAT,
  SIZE_STEPS,
  applyFormat,
  applyFormatAction,
  formatAt,
  growScale,
  normaliseLineStarts,
  normaliseSpans,
  plainRichText,
  rangeFormat,
  reconcile,
  richTextOf,
  richTextParagraphs,
  richTextRuns,
  shrinkScale,
  toggleBold,
  toggleUnderline,
  uppercaseLineStarts,
  wordRangeAround,
  wrapRichText,
  type FormatSpan,
} from '@/core/richText';

const bold = { bold: true, underline: false, scale: 1 };
const underlined = { bold: false, underline: true, scale: 1 };
const enlarged = { bold: false, underline: false, scale: 1.3 };

function spans(rich: { spans: readonly FormatSpan[] }): [number, number, string][] {
  return rich.spans.map((span) => [
    span.start,
    span.end,
    `${span.format.bold ? 'b' : '-'}${span.format.underline ? 'u' : '-'}@${span.format.scale}`,
  ]);
}

describe('rich text model', () => {
  it('starts plain and normalises unsafe spans', () => {
    const rich = plainRichText('Normal study');
    expect(rich.spans).toEqual([]);

    const cleaned = richTextOf('Normal study', [
      { start: 0, end: 6, format: bold },
      { start: -5, end: 2, format: underlined },
      { start: 40, end: 90, format: enlarged },
      { start: 3, end: 3, format: bold },
    ]);
    // Clipped to the text, merged where they touch, ordered by position.
    expect(cleaned.spans.every((span) => span.start >= 0 && span.end <= 12)).toBe(true);
    expect(formatAt(cleaned, 0)).toEqual(underlined);
    expect(formatAt(cleaned, 1)).toEqual(underlined);
    expect(formatAt(cleaned, 99)).toEqual(PLAIN_FORMAT);
  });

  it('drops default styles and rejects malformed persisted data', () => {
    expect(normaliseSpans([{ start: 0, end: 4, format: { bold: false } }], 10)).toEqual([]);
    expect(normaliseSpans('nonsense', 10)).toEqual([]);
    expect(normaliseSpans([null, 3, { start: 'a' }], 10)).toEqual([]);
    // An unknown size snaps onto the supported steps instead of breaking print.
    expect(normaliseSpans([{ start: 0, end: 2, format: { scale: 99 } }], 3)[0]!.format.scale).toBe(
      SIZE_STEPS.at(-1),
    );
  });

  it('toggles bold and underline independently on a range', () => {
    const text = 'Severe mitral regurgitation';
    const bolded = toggleBold(plainRichText(text), 0, 6);
    expect(spans(bolded)).toEqual([[0, 6, 'b-@1']]);
    const both = toggleUnderline(bolded, 0, 6);
    expect(spans(both)).toEqual([[0, 6, 'bu@1']]);
    // Toggling again removes only that decoration.
    const underlinedOnly = toggleBold(both, 0, 6);
    expect(spans(underlinedOnly)).toEqual([[0, 6, '-u@1']]);
    expect(toggleUnderline(underlinedOnly, 0, 6).spans).toEqual([]);
  });

  it('applies a style only to the selected characters', () => {
    const text = 'Severe mitral regurgitation';
    const rich = applyFormat(plainRichText(text), 7, 13, () => bold);
    expect(rich.text).toBe(text);
    expect(spans(rich)).toEqual([[7, 13, 'b-@1']]);
    expect(formatAt(rich, 6)).toEqual(PLAIN_FORMAT);
    expect(formatAt(rich, 13)).toEqual(PLAIN_FORMAT);
  });

  it('steps the type size up and back down with the two size actions', () => {
    const text = 'Important finding';
    let rich = growScale(plainRichText(text), 0, 9);
    expect(rangeFormat(rich, 0, 9).scale).toBe(1.3);
    rich = growScale(rich, 0, 9);
    expect(rangeFormat(rich, 0, 9).scale).toBe(1.6);
    // Growing at the largest step stays there — shrink is its own action.
    rich = growScale(rich, 0, 9);
    expect(rangeFormat(rich, 0, 9).scale).toBe(1.6);
    rich = shrinkScale(rich, 0, 9);
    expect(rangeFormat(rich, 0, 9).scale).toBe(1.3);
    rich = shrinkScale(rich, 0, 9);
    expect(rangeFormat(rich, 0, 9).scale).toBe(1);
    expect(rich.spans).toEqual([]);
    // Shrinking already-plain text returns the value untouched.
    const plain = plainRichText(text);
    expect(shrinkScale(plain, 0, 9)).toBe(plain);
  });

  it('opens every line with a capital letter', () => {
    expect(uppercaseLineStarts('normal lv size\nmild regurgitation')).toBe(
      'Normal lv size\nMild regurgitation',
    );
    // The very first line counts too, and indentation is skipped.
    expect(uppercaseLineStarts('  severe stenosis')).toBe('  Severe stenosis');
    // Arabic has no case: text passes through untouched, offsets and all.
    expect(uppercaseLineStarts('حجم طبيعي\nوظيفة جيدة')).toBe('حجم طبيعي\nوظيفة جيدة');
    // Digits lead the line — nothing to capitalise.
    expect(uppercaseLineStarts('1995 - dilated')).toBe('1995 - dilated');
    // Length is preserved, so formatting spans stay valid.
    const rich = richTextOf('normal lv\nmild mr', [
      { start: 0, end: 6, format: { bold: true, underline: false, scale: 1 } },
    ]);
    const normalised = normaliseLineStarts(rich);
    expect(normalised.text).toBe('Normal lv\nMild mr');
    expect(normalised.spans).toEqual(rich.spans);
    // An already-correct text returns the very same value.
    const fine = richTextOf('Fine');
    expect(normaliseLineStarts(fine)).toBe(fine);
  });

  it('expands a collapsed caret to the word under it', () => {
    expect(wordRangeAround('Severe mitral regurgitation', 9, 9)).toEqual({ start: 7, end: 13 });
    // A caret in the middle of two spaces belongs to no word.
    expect(wordRangeAround('Severe  mitral', 7, 7)).toEqual({ start: 7, end: 7 });
    expect(wordRangeAround('Severe mitral', 2, 9)).toEqual({ start: 2, end: 9 });
  });

  it('applies toolbar actions through one entry point', () => {
    const text = 'Severe mitral regurgitation';
    const bolded = applyFormatAction(plainRichText(text), 7, 13, 'bold');
    expect(spans(bolded)).toEqual([[7, 13, 'b-@1']]);
    expect(applyFormatAction(bolded, 7, 13, 'clear').spans).toEqual([]);
    // Nothing selected in whitespace: the value is returned untouched.
    const spaced = plainRichText('a  b');
    expect(applyFormatAction(spaced, 2, 2, 'bold')).toBe(spaced);
  });

  it('keeps formatting attached to its characters across edits', () => {
    const rich = richTextOf('Normal study', [{ start: 0, end: 6, format: bold }]);

    // Appending after the styled word leaves it exactly where it was.
    expect(spans(reconcile(rich, 'Normal study today'))).toEqual([[0, 6, 'b-@1']]);

    // Inserting before it shifts the range.
    expect(spans(reconcile(rich, 'Today: Normal study'))).toEqual([[7, 13, 'b-@1']]);

    // Typing inside it inherits the style.
    expect(spans(reconcile(rich, 'Normality study'))).toEqual([[0, 9, 'b-@1']]);

    // Deleting the styled word drops the now empty span.
    expect(reconcile(rich, 'study').spans).toEqual([]);

    // Deleting text before it keeps the style on the survivors.
    expect(spans(reconcile(rich, 'mal study'))).toEqual([[0, 3, 'b-@1']]);
  });

  it('splits into runs and paragraphs for the writers', () => {
    const rich = richTextOf('Severe mitral\nregurgitation', [
      { start: 0, end: 6, format: bold },
      { start: 14, end: 27, format: underlined },
    ]);
    expect(richTextRuns(rich)).toEqual([
      { text: 'Severe', format: bold },
      { text: ' mitral\n', format: PLAIN_FORMAT },
      { text: 'regurgitation', format: underlined },
    ]);
    const paragraphs = richTextParagraphs(rich);
    expect(paragraphs).toHaveLength(2);
    expect(paragraphs[0]!.map((run) => run.text)).toEqual(['Severe', ' mitral']);
    expect(paragraphs[1]).toEqual([{ text: 'regurgitation', format: underlined }]);
  });
});

describe('rich text wrapping', () => {
  const text = 'Normal left ventricular size with preserved systolic function';

  it('wraps plain text the same way the plain layout did', () => {
    const plain = plainRichText(text);
    const wide = wrapRichText(plain, 400, 16);
    expect(wide).toHaveLength(1);
    expect(wide[0]!.size).toBe(16);

    const lines = wrapRichText(plain, 180, 16);
    expect(lines.length).toBeGreaterThan(1);
    expect(lines.every((line) => line.size === 16)).toBe(true);
    expect(lines.map((line) => line.runs.map((run) => run.text).join('')).join(' ')).toBe(text);
  });

  it('gives an emphasised line the height of its largest run', () => {
    const rich = richTextOf(text, [{ start: 0, end: 6, format: enlarged }]);
    const lines = wrapRichText(rich, 180, 16);
    expect(lines[0]!.size).toBeCloseTo(16 * 1.3);
    // The larger word consumes more width, so the text needs at least as many
    // lines as the plain version.
    expect(lines.length).toBeGreaterThanOrEqual(wrapRichText(plainRichText(text), 180, 16).length);
  });

  it('keeps explicit breaks and never starts a line with a space', () => {
    const rich = plainRichText('First line\n\nThird line');
    const lines = wrapRichText(rich, 500, 16);
    expect(lines.map((line) => line.runs.map((run) => run.text).join(''))).toEqual([
      'First line',
      '',
      'Third line',
    ]);
    for (const line of lines) {
      expect(line.runs[0]?.text.startsWith(' ') ?? false).toBe(false);
    }
  });

  it('detects the writing direction of every line', () => {
    const rich = plainRichText('تقرير طبيعي\nNormal');
    const lines = wrapRichText(rich, 500, 16);
    expect(lines[0]!.rtl).toBe(true);
    expect(lines[1]!.rtl).toBe(false);
  });

  it('breaks a word that is wider than the box', () => {
    const lines = wrapRichText(plainRichText('supercalifragilisticexpialidocious'), 60, 16);
    expect(lines.length).toBeGreaterThan(1);
    expect(lines.every((line) => line.runs.some((run) => run.text.length > 0))).toBe(true);
  });
});
