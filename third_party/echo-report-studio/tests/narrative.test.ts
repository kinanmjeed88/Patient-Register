import { describe, expect, it } from 'vitest';
import {
  applyNarrativeAction,
  narrativeFormatting,
  narrativeRangeFormat,
  narrativeRichText,
  narrativeText,
  setNarrativeRichText,
  setNarrativeText,
} from '@/core/narrative';
import { createEmptyReport, parseReport, SCHEMA_VERSION, withFilterFindings } from '@/core/report';
import { PLAIN_FORMAT, richTextOf } from '@/core/richText';

const narrative = 'Normal left ventricle. Mild mitral regurgitation.';
const conclusion = 'Preserved systolic function.';

function report() {
  const base = createEmptyReport();
  return {
    ...withFilterFindings(base, 'adult-general'),
    reportText: narrative,
    conclusion,
  };
}

describe('narrative formatting', () => {
  it('never touches the measured findings', () => {
    const source = report();
    const formatted = applyNarrativeAction(source, 'report', { start: 0, end: 6 }, 'bold');
    expect(formatted.findings).toEqual(source.findings);
    expect(formatted.filterId).toBe(source.filterId);
    // Only the report box carries styles; the conclusion stays plain.
    expect(narrativeFormatting(formatted).conclusion).toEqual([]);
  });

  it('formats one selection without changing the text', () => {
    const source = report();
    const bolded = applyNarrativeAction(source, 'report', { start: 27, end: 32 }, 'bold');
    expect(narrativeText(bolded, 'report')).toBe(narrative);
    expect(narrativeRichText(bolded, 'report').spans).toEqual([
      { start: 27, end: 32, format: { bold: true, underline: false, scale: 1 } },
    ]);
    // The characters outside the selection stay exactly as they were.
    expect(narrativeRangeFormat(bolded, 'report', 0, 5)).toEqual(PLAIN_FORMAT);
    expect(narrativeRichText(bolded, 'conclusion').spans).toEqual([]);
  });

  it('formats the conclusion independently of the report', () => {
    const source = report();
    const next = applyNarrativeAction(source, 'conclusion', { start: 0, end: 9 }, 'grow');
    expect(narrativeRangeFormat(next, 'conclusion', 0, 9).scale).toBe(1.3);
    expect(narrativeFormatting(next).report).toEqual([]);
    expect(narrativeRichText(next, 'report').spans).toEqual([]);
  });

  it('drops the stored formatting once everything is cleared', () => {
    const source = report();
    const bolded = applyNarrativeAction(source, 'report', { start: 0, end: 6 }, 'bold');
    expect(bolded.narrativeFormat).not.toBeNull();
    const cleared = applyNarrativeAction(bolded, 'report', { start: 0, end: 6 }, 'clear');
    expect(cleared.narrativeFormat).toBeNull();
    expect(cleared.reportText).toBe(narrative);
  });

  it('ignores a click in whitespace instead of styling the sentence', () => {
    const source = { ...report(), reportText: 'a  b' };
    const same = applyNarrativeAction(source, 'report', { start: 2, end: 2 }, 'bold');
    expect(same).toBe(source);
  });

  it('keeps styles on their characters while typing', () => {
    const source = report();
    const bolded = applyNarrativeAction(source, 'report', { start: 0, end: 6 }, 'bold');
    const typed = setNarrativeText(bolded, 'report', `Severe${narrative.slice(5)}`);
    expect(typed.reportText.startsWith('Severe')).toBe(true);
    expect(narrativeRangeFormat(typed, 'report', 0, 6).bold).toBe(true);
    // The rest of the sentence was not dragged into the bold run.
    expect(narrativeRangeFormat(typed, 'report', 8, 20)).toEqual(PLAIN_FORMAT);
  });

  it('accepts a whole rich value for the editor bridge', () => {
    const source = report();
    const rich = richTextOf(source.reportText, [
      { start: 0, end: 6, format: { bold: true, underline: true, scale: 1.6 } },
    ]);
    const next = setNarrativeRichText(source, 'report', rich);
    expect(narrativeRangeFormat(next, 'report', 0, 6)).toEqual({
      bold: true,
      underline: true,
      scale: 1.6,
    });
    expect(narrativeText(next, 'report')).toBe(narrative);
  });
});

describe('narrative persistence', () => {
  it('round-trips formatting through the stored schema', () => {
    const source = applyNarrativeAction(
      applyNarrativeAction(report(), 'report', { start: 0, end: 6 }, 'bold'),
      'conclusion',
      { start: 0, end: 9 },
      'grow',
    );
    const stored = JSON.parse(JSON.stringify(source));
    const loaded = parseReport(stored);
    expect(loaded).not.toBeNull();
    expect(loaded!.schemaVersion).toBe(SCHEMA_VERSION);
    expect(narrativeRichText(loaded!, 'report').spans).toEqual(narrativeRichText(source, 'report').spans);
    expect(narrativeRichText(loaded!, 'conclusion').spans).toEqual(
      narrativeRichText(source, 'conclusion').spans,
    );
  });

  it('opens legacy reports without formatting', () => {
    const legacy = { ...report(), schemaVersion: 1 } as Record<string, unknown>;
    delete legacy['narrativeFormat'];
    const loaded = parseReport(legacy);
    expect(loaded).not.toBeNull();
    expect(loaded!.narrativeFormat).toBeNull();
    expect(loaded!.reportText).toBe(narrative);
    expect(narrativeRichText(loaded!, 'report').spans).toEqual([]);
  });

  it('clips stale ranges instead of losing the narrative', () => {
    const loaded = parseReport({
      ...report(),
      reportText: 'Short.',
      narrativeFormat: {
        report: [{ start: 0, end: 400, format: { bold: true } }],
        conclusion: 'nonsense',
      },
    });
    expect(loaded).not.toBeNull();
    expect(loaded!.reportText).toBe('Short.');
    expect(loaded!.narrativeFormat).toEqual({
      report: [{ start: 0, end: 6, format: { bold: true, underline: false, scale: 1 } }],
      conclusion: [],
    });
  });

  it('stores no formatting key when nothing is formatted', () => {
    expect(report().narrativeFormat).toBeNull();
  });
});
