import type { EchoReport } from './report';
import {
  applyFormatAction,
  rangeFormat,
  reconcile,
  richTextOf,
  type FormatAction,
  type NarrativeFormatting,
  type RichText,
  type TextFormat,
} from './richText';

/**
 * The two narrative boxes the clinician can format.
 *
 * Formatting is deliberately scoped to these two boxes: the rest of the sheet is
 * a measured, printed table that must never change shape. Every function here is
 * pure, so the editor, the canvas and the Word writer cannot disagree.
 */
export type NarrativeKey = 'report' | 'conclusion';

export const NARRATIVE_KEYS: readonly NarrativeKey[] = ['report', 'conclusion'];

export type { FormatAction } from './richText';

/** The formatting of a report, always present (empty spans when untouched). */
export function narrativeFormatting(report: EchoReport): NarrativeFormatting {
  return report.narrativeFormat ?? { report: [], conclusion: [] };
}

/** Text of one narrative box, as a rich value. */
export function narrativeRichText(report: EchoReport, key: NarrativeKey): RichText {
  const text = key === 'report' ? report.reportText : report.conclusion;
  return richTextOf(text, narrativeFormatting(report)[key]);
}

/** Plain text of one narrative box. */
export function narrativeText(report: EchoReport, key: NarrativeKey): string {
  return key === 'report' ? report.reportText : report.conclusion;
}

/** Re-keys the formatting after a text edit, keeping styles on their characters. */
export function setNarrativeText(report: EchoReport, key: NarrativeKey, text: string): EchoReport {
  const formatting = narrativeFormatting(report);
  const next = reconcile(narrativeRichText(report, key), text);
  if (key === 'report')
    return { ...report, reportText: next.text, narrativeFormat: withKey(formatting, 'report', next.spans) };
  return { ...report, conclusion: next.text, narrativeFormat: withKey(formatting, 'conclusion', next.spans) };
}

/** Replaces the formatting of one box (used by the formatting toolbar). */
export function setNarrativeRichText(report: EchoReport, key: NarrativeKey, rich: RichText): EchoReport {
  const formatting = narrativeFormatting(report);
  const trimmed = richTextOf(rich.text, rich.spans);
  if (key === 'report')
    return {
      ...report,
      reportText: trimmed.text,
      narrativeFormat: withKey(formatting, 'report', trimmed.spans),
    };
  return {
    ...report,
    conclusion: trimmed.text,
    narrativeFormat: withKey(formatting, 'conclusion', trimmed.spans),
  };
}

/**
 * Applies a toolbar action to a character range.
 *
 * A collapsed selection formats the word under the caret, so "select a word then
 * make it bold" also works when the clinician simply clicks inside the word.
 */
export function applyNarrativeAction(
  report: EchoReport,
  key: NarrativeKey,
  selection: { start: number; end: number },
  action: FormatAction,
): EchoReport {
  const rich = narrativeRichText(report, key);
  const next = applyFormatAction(rich, selection.start, selection.end, action);
  return next === rich ? report : setNarrativeRichText(report, key, next);
}

/** Style the toolbar reports as active for a selection. */
export function narrativeRangeFormat(
  report: EchoReport,
  key: NarrativeKey,
  start: number,
  end: number,
): TextFormat {
  return rangeFormat(narrativeRichText(report, key), start, end);
}

function withKey(
  formatting: NarrativeFormatting,
  key: NarrativeKey,
  spans: NarrativeFormatting['report'],
): NarrativeFormatting | null {
  const next: NarrativeFormatting =
    key === 'report'
      ? { report: spans, conclusion: formatting.conclusion }
      : { report: formatting.report, conclusion: spans };
  if (next.report.length === 0 && next.conclusion.length === 0) return null;
  return next;
}
