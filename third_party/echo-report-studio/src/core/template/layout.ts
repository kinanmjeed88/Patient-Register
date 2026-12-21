import { DEFAULT_CLINIC_PROFILE, type ClinicLogo, type ClinicProfile } from '@/core/clinic';
import { narrativeRichText } from '@/core/narrative';
import { valueWithUnit } from '@/core/panel';
import type { EchoReport } from '@/core/report';
import { fieldById } from '@/data/fields';
import { printedParameterLabel } from '@/data/printed';
import { estimateTextWidth, lineHeightFor, startsArabic } from '@/core/render/textMetrics';
import {
  PLAIN_FORMAT,
  isPlainFormat,
  richTextOf,
  wrapRichText,
  type RichText,
  type RichTextRun,
} from '@/core/richText';
import type { TextSpec } from './geometry';
import {
  ARABIC_STACK,
  BOX_BORDER_WEIGHT,
  BOX_GAP,
  BOX_CAPACITY,
  RESIZE,
  FOOTER,
  HEADER,
  HEADER_LOGO,
  HEADER_RULE,
  INK,
  NARRATIVE_BOXES,
  PARAMETER_TABLE,
  ENTRY_SIZE_PT,
  PATIENT_GRID,
  RULE_THIN,
  SECTION_HEADINGS,
  SERIF_STACK,
  TEMPLATE_WIDTH,
  fitBoxesToPage,
  pageHeight,
  printPixels,
  signatureBaseline,
  SIGNATURE_LABEL,
} from './geometry';

/**
 * Resolution-independent description of the doctor's one-page report.
 *
 * Painters (canvas preview, PNG export) and the geometry tests consume these
 * blocks; nothing here touches a drawing API. All coordinates are in the
 * template's own pixel space (1387 × 1962 for A4), so the preview is a faithful
 * 1:1 preview of the printed page.
 */

/**
 * One styled piece of a mixed-format line. `size` is an absolute px size so the
 * painter never has to know how the narrative was formatted.
 */
export interface TextRun {
  readonly text: string;
  readonly size: number;
  readonly bold: boolean;
  readonly underline: boolean;
}

export interface TextBlock {
  readonly kind: 'text';
  /** Anchor x. With `align: 'center'` this is the centre, with 'right' the edge. */
  readonly x: number;
  readonly y: number;
  readonly text: string;
  readonly size: number;
  readonly font: string;
  readonly align: 'left' | 'center' | 'right';
  readonly weight?: 'normal' | 'bold';
  /** Mirror letter order: Arabic strings are stored logically and must be drawn RTL. */
  readonly rtl?: boolean;
  /** Horizontal limit only: never change the print point size. */
  readonly maxWidth?: number;
  /**
   * Styled runs of a formatted narrative line. Omitted for every uniform line
   * (the whole printed table, the header, the footer), so the painter keeps its
   * single fast path wherever no emphasis exists.
   */
  readonly runs?: readonly TextRun[];
}

export interface RectBlock {
  readonly kind: 'rect';
  readonly x: number;
  readonly y: number;
  readonly width: number;
  readonly height: number;
  readonly stroke?: string;
  readonly lineWidth?: number;
  readonly fill?: string;
}

export interface LineBlock {
  readonly kind: 'line';
  readonly x1: number;
  readonly y1: number;
  readonly x2: number;
  readonly y2: number;
  readonly color: string;
  readonly width: number;
}

/**
 * Raster image (the optional clinic logo). `block` is the box the image is
 * drawn into, already fitted to the image's aspect ratio, so painters only need
 * `drawImage(source, x, y, width, height)`.
 */
export interface ImageBlock {
  readonly kind: 'image';
  readonly x: number;
  readonly y: number;
  readonly width: number;
  readonly height: number;
  readonly source: ClinicLogo;
  /** Text alternative for accessibility tooling and screen readers. */
  readonly alt: string;
}

export type LayoutBlock = TextBlock | RectBlock | LineBlock | ImageBlock;

export interface TemplateLayout {
  readonly width: number;
  readonly height: number;
  readonly blocks: readonly LayoutBlock[];
  /** Bottom edge of the last painted element (used for hit testing). */
  readonly contentBottom: number;
  readonly narrativeOverflow: boolean;
  readonly boxes: { readonly report: RectBlock; readonly conclusion: RectBlock };
}

export interface TemplateLayoutOptions {
  /**
   * Heights (in template px) of the two free-text boxes. Omitted → the
   * template's own heights, which is the "as designed" page.
   */
  readonly boxHeights?: { readonly report?: number; readonly conclusion?: number };
  /**
   * Doctor / clinic identity block. Omitted → the signed template's wording,
   * which keeps every existing caller (and saved page) byte-identical.
   */
  readonly clinic?: ClinicProfile;
  readonly hidePatientValues?: boolean;
}

/** Value shown inside the parameter table for fields the filter does not cover. */
const BLANK = '';

export function templateLayout(report: EchoReport, options: TemplateLayoutOptions = {}): TemplateLayout {
  const blocks: LayoutBlock[] = [];
  const clinic = options.clinic ?? DEFAULT_CLINIC_PROFILE;

  blocks.push(...headerBlocks(clinic));
  blocks.push(...patientGridBlocks(report, options.hidePatientValues));

  // Full-width rule under the header.
  blocks.push({
    kind: 'line',
    // Centre line → top edge of the whole-pixel band.
    x1: HEADER_RULE.x,
    y1: HEADER_RULE.y - Math.floor(HEADER_RULE.weight / 2),
    x2: HEADER_RULE.x + HEADER_RULE.width,
    y2: HEADER_RULE.y - Math.floor(HEADER_RULE.weight / 2),
    color: INK,
    width: HEADER_RULE.weight,
  });

  blocks.push(headingBlock(SECTION_HEADINGS.parameters));
  blocks.push(...parameterTableBlocks(report));

  // ------------------------------------------------------------------ report
  // The sheet is one A4 page: the requested box heights are fitted inside it
  // (see `fitBoxesToPage`), so nothing can ever print onto a second page.
  const requested = {
    report: options.boxHeights?.report ?? NARRATIVE_BOXES.report.height,
    conclusion: options.boxHeights?.conclusion ?? NARRATIVE_BOXES.conclusion.height,
  };
  const fitted = fitNarratives(report, requested);
  const reportHeight = fitted.report;
  blocks.push(headingBlock(SECTION_HEADINGS.report));
  // Rect bounds are the *outer* edge of the border, so a 3 px rule covers the
  // reference sheet's 3 px band exactly (stroke is painted inside these bounds).
  const reportBox: RectBlock = {
    kind: 'rect',
    x: NARRATIVE_BOXES.report.x,
    y: NARRATIVE_BOXES.report.y,
    width: NARRATIVE_BOXES.report.width,
    height: reportHeight,
    stroke: INK,
    lineWidth: BOX_BORDER_WEIGHT,
  };
  blocks.push(reportBox);
  const body = bodyTextBlocks(narrativeRichText(report, 'report'), reportBox);
  blocks.push(...body.visible);

  // -------------------------------------------------------------- conclusion
  const reportBottom = reportBox.y + reportBox.height;
  const conclusionY = reportBottom + BOX_GAP;
  const conclusionHeight = fitted.conclusion;

  blocks.push({ ...headingBlock(SECTION_HEADINGS.conclusion), y: sectionBaseline(conclusionY) });
  const conclusionBox: RectBlock = {
    kind: 'rect',
    x: NARRATIVE_BOXES.conclusion.x,
    y: conclusionY,
    width: NARRATIVE_BOXES.conclusion.width,
    height: conclusionHeight,
    stroke: INK,
    lineWidth: BOX_BORDER_WEIGHT,
  };
  blocks.push(conclusionBox);
  const summary = bodyTextBlocks(narrativeRichText(report, 'conclusion'), conclusionBox);
  blocks.push(...summary.visible);

  const contentBottom = conclusionBox.y + conclusionBox.height;
  blocks.push(...footerBlocks());

  return {
    width: TEMPLATE_WIDTH,
    // A4, always. `pageHeight` documents the same guarantee for callers that
    // only know the box heights.
    height: pageHeight(fitted),
    blocks,
    contentBottom,
    narrativeOverflow: body.overflow || summary.overflow,
    boxes: { report: reportBox, conclusion: conclusionBox },
  };
}

// ------------------------------------------------------------------ footer
/**
 * Signature band at the foot of the page.
 *
 * The word `signature` alone, right-aligned on the closing row of the sheet: no
 * rule beneath it (by request), no printed doctor name and no stamp frame. It is
 * lifted clear of the print-safe margin so nothing is clipped by A4 printing.
 */
function footerBlocks(): LayoutBlock[] {
  const { labelSizePt } = FOOTER;
  const width = NARRATIVE_BOXES.report.width;

  return [
    {
      kind: 'text',
      x: NARRATIVE_BOXES.report.x + width,
      y: signatureBaseline(),
      text: SIGNATURE_LABEL,
      size: printPixels(labelSizePt),
      font: SERIF_STACK,
      align: 'right',
      maxWidth: width,
    },
  ];
}

/**
 * Which box a pair of requested heights is stretched.
 *
 * Enlarging one box means shrinking the other (the page is A4), so the largest
 * deviation from the design wins: that is the box the clinician just dragged.
 */
export function fitPriority(requested: { report: number; conclusion: number }): 'report' | 'conclusion' {
  const reportDelta = Math.abs(requested.report - NARRATIVE_BOXES.report.height);
  const conclusionDelta = Math.abs(requested.conclusion - NARRATIVE_BOXES.conclusion.height);
  return reportDelta >= conclusionDelta ? 'report' : 'conclusion';
}

/** Baseline of the "Report"/"Conclusion" heading that sits above a box at `boxY`. */
function sectionBaseline(boxY: number): number {
  const gap = NARRATIVE_BOXES.report.y - SECTION_HEADINGS.report.baseline;
  return boxY - gap;
}

// ------------------------------------------------------------------ header
/**
 * The identity block plus the optional logo.
 *
 * The logo is fitted inside `HEADER_LOGO` (aspect ratio preserved, never
 * upscaled beyond its intrinsic size) and sits above the first text line, so it
 * can be added without moving any of the measured baselines.
 */
function headerBlocks(clinic: ClinicProfile): LayoutBlock[] {
  const centre = TEMPLATE_WIDTH / 2;
  const entries = [
    { line: HEADER.doctorLabel, text: clinic.doctorTitle },
    { line: HEADER.doctorName, text: clinic.doctorName },
    { line: HEADER.specialty, text: clinic.specialty },
    { line: HEADER.boardLine, text: clinic.boardLine },
    { line: HEADER.reportTitle, text: clinic.reportTitle },
  ] as const satisfies readonly { line: TextSpec; text: string }[];

  const blocks: LayoutBlock[] = entries.map(({ line, text }) => ({
    kind: 'text' as const,
    x: centre,
    y: line.baseline,
    text,
    size: printPixels(line.baseSizePt),
    font: line.arabic ? ARABIC_STACK : SERIF_STACK,
    align: 'center' as const,
    weight: 'bold' as const,
    rtl: line.arabic,
    maxWidth: HEADER_RULE.width,
  }));

  const logo = clinic.logo;
  if (logo) {
    const box = fitLogo(logo);
    blocks.unshift({
      kind: 'image',
      ...box,
      source: logo,
      alt: clinic.doctorName,
    });
  }

  return blocks;
}

/** Aspect-preserving fit of a logo inside the reserved header band. */
function fitLogo(logo: ClinicLogo): { x: number; y: number; width: number; height: number } {
  const { centerX, top, bottom, maxWidth, maxHeight, minHeight } = HEADER_LOGO;
  // Never upscale: a 48 px icon stays a 48 px icon instead of turning blurry.
  const ratio = Math.min(1, maxWidth / logo.width, maxHeight / logo.height);
  const width = Math.max(1, Math.round(logo.width * ratio));
  // An extremely wide banner is allowed to grow taller than its ratio would
  // dictate so it stays legible, but never past the band.
  const height = Math.min(maxHeight, Math.max(minHeight, Math.round(logo.height * ratio)));
  // Bottom-anchored, so the picture never collides with the text block below.
  return {
    x: Math.round(centerX - width / 2),
    y: Math.max(top, bottom - height),
    width,
    height,
  };
}

// ------------------------------------------------------------ patient grid
// Reserve the date picker affordance and both cell insets. Anchor both rows
// at the original right edge so the adjacent Arabic labels never move.
export function ageDateBox(studyDate: string) {
  const bounds = PATIENT_GRID.leftBox;
  const size = printPixels(ENTRY_SIZE_PT);
  const date = formatIsoDate(studyDate) || 'DD/MM/YYYY';
  const width = Math.min(
    bounds.width,
    Math.ceil(estimateTextWidth(date, size) + 2 * PATIENT_GRID.valuePadding + size * 2),
  );
  return { width, x: bounds.x + bounds.width - width };
}
function patientGridBlocks(report: EchoReport, hideValues = false): LayoutBlock[] {
  const blocks: LayoutBlock[] = [];
  const { top, rowDivider, bottom, rightBox } = PATIENT_GRID;
  const leftBox = ageDateBox(report.patient.studyDate);

  for (const box of [leftBox, rightBox]) {
    blocks.push({
      kind: 'rect',
      // Grid border bands are 2 px wide and sit inside the measured extents.
      x: box.x,
      y: top,
      width: box.width,
      height: bottom - top + 1,
      stroke: INK,
      lineWidth: RULE_THIN,
    });
    blocks.push({
      kind: 'line',
      x1: box.x,
      y1: rowDivider,
      x2: box.x + box.width,
      y2: rowDivider,
      color: INK,
      width: RULE_THIN,
    });
  }

  const labelSize = printPixels(PATIENT_GRID.labelSizePt);
  const valueSize = printPixels(PATIENT_GRID.valueSizePt);

  blocks.push(
    label(PATIENT_GRID.ageLabel, labelSize),
    label(PATIENT_GRID.dateLabel, labelSize),
    label(PATIENT_GRID.nameLabel, labelSize),
    label(PATIENT_GRID.referrerLabel, labelSize),
  );

  if (hideValues) return blocks;
  // Age + date sit inside the narrow left table, name + referrer in the wide one.
  blocks.push(
    valueBlock(report.patient.age, leftBox, baselineFor(top, rowDivider), valueSize, true),
    valueBlock(formatIsoDate(report.patient.studyDate), leftBox, baselineFor(rowDivider, bottom), valueSize),
    valueBlock(report.patient.name, rightBox, baselineFor(top, rowDivider), valueSize),
    valueBlock(report.patient.referredBy, rightBox, baselineFor(rowDivider, bottom), valueSize),
  );

  return blocks;
}

function baselineFor(rowTop: number, rowBottom: number): number {
  // Optical centre: cap height sits slightly above the geometric middle.
  return Math.round((rowTop + rowBottom) / 2 + 7);
}

function label(
  spec: {
    readonly text: string;
    readonly right: number;
    readonly baseline: number;
    readonly targetWidth: number;
  },
  size: number,
): TextBlock {
  return {
    kind: 'text',
    x: spec.right,
    y: spec.baseline,
    text: spec.text,
    size,
    font: ARABIC_STACK,
    align: 'right',
    rtl: true,
    maxWidth:
      spec.right -
      (spec.right > PATIENT_GRID.rightBox.x
        ? PATIENT_GRID.rightBox.x + PATIENT_GRID.rightBox.width
        : PATIENT_GRID.leftBox.x + PATIENT_GRID.leftBox.width) -
      6,
  };
}

/** Cell value, anchored to the cell's right edge (right-to-left entry). */
function valueBlock(
  text: string,
  box: { x: number; width: number },
  baseline: number,
  size: number,
  forceRight = false,
): TextBlock {
  const rtl = startsArabic(text);
  const right = forceRight || rtl;
  const pad = PATIENT_GRID.valuePadding;
  return {
    kind: 'text',
    x: right ? box.x + box.width - pad : box.x + pad,
    y: baseline,
    text,
    size,
    font: SERIF_STACK,
    maxWidth: box.width - 2 * pad,
    align: right ? 'right' : 'left',
    rtl,
  };
}

/** `2026-03-14` → `14/03/2026`; the template uses day-first dates. */
export function formatIsoDate(isoDate: string): string {
  const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(isoDate);
  if (!match) return isoDate;
  return `${match[3]}/${match[2]}/${match[1]}`;
}

// -------------------------------------------------------------- headings
function headingBlock(heading: {
  readonly text: string;
  readonly baseline: number;
  readonly x: number;
  readonly baseSizePt: number;
  readonly targetWidth: number;
}): TextBlock {
  return {
    kind: 'text',
    x: heading.x,
    y: heading.baseline,
    text: heading.text,
    size: printPixels(heading.baseSizePt),
    font: SERIF_STACK,
    align: 'left',
    weight: 'bold',
  };
}

// --------------------------------------------------------- parameter table
/** Field bound to each printed table cell (single source: `geometry.ts`). */
export const PARAMETER_SLOTS = PARAMETER_TABLE.layout;

function parameterTableBlocks(report: EchoReport): LayoutBlock[] {
  const blocks: LayoutBlock[] = [];
  const { x, width, columns, rows } = PARAMETER_TABLE;
  const values = new Map(report.findings.map((finding) => [finding.fieldId, finding.value]));
  const top = rows[0]!;
  const bottom = rows[rows.length - 1]!;

  // Outer frame (outer extents; rules land on the measured bands).
  blocks.push({
    kind: 'rect',
    x,
    y: top,
    width,
    height: bottom - top + 1,
    stroke: INK,
    lineWidth: PARAMETER_TABLE.borderWeight,
  });
  // Horizontal rules: the frame already draws the outer two.
  for (const y of rows.slice(1, -1)) {
    blocks.push({
      kind: 'line',
      x1: x,
      y1: y,
      x2: x + width,
      y2: y,
      color: INK,
      width: PARAMETER_TABLE.borderWeight,
    });
  }
  // Vertical rules (skip the outer frame, already drawn).
  for (const cx of columns.slice(1, -1)) {
    blocks.push({
      kind: 'line',
      x1: cx,
      y1: top,
      x2: cx,
      y2: bottom,
      color: INK,
      width: PARAMETER_TABLE.borderWeight,
    });
  }

  const labelSize = printPixels(PARAMETER_TABLE.labelSizePt);
  const valueSize = printPixels(PARAMETER_TABLE.valueSizePt);
  const pad = PARAMETER_TABLE.labelPadding;

  PARAMETER_SLOTS.forEach((slots, rowIndex) => {
    const rowTop = rows[rowIndex]!;
    const rowBottom = rows[rowIndex + 1]!;
    const baseline = baselineFor(rowTop, rowBottom);

    slots.forEach((fieldId, columnIndex) => {
      if (fieldId === null) return;
      const field = fieldById(fieldId);
      if (!field) return;

      const cellIndex = columnIndex * 2; // columns: label, value, label, value
      const labelX = columns[cellIndex]! + pad;
      const valueRight = columns[cellIndex + 2]! - pad;
      const valueLeft = columns[cellIndex + 1]! + pad;

      blocks.push({
        kind: 'text',
        x: labelX,
        y: baseline,
        text: printedParameterLabel(field.id),
        size: labelSize,
        maxWidth: valueLeft - labelX - 2 * pad,
        font: SERIF_STACK,
        align: 'left',
        weight: 'bold',
      });

      const raw = values.get(fieldId) ?? BLANK;
      // An unmeasured parameter stays blank: no ruled "write-on" line and no
      // placeholder. The empty cell is what the clinician writes into by hand.
      if (raw.trim() === '') return;

      const printed = valueWithUnit(field, raw);
      const room = valueRight - valueLeft;

      const rtl = startsArabic(raw);
      blocks.push({
        kind: 'text',
        x: rtl ? valueRight : valueLeft,
        y: baseline,
        text: printed,
        size: valueSize,
        maxWidth: room,
        font: SERIF_STACK,
        align: rtl ? 'right' : 'left',
        rtl,
      });
    });
  });

  return blocks;
}

// ----------------------------------------------------------- free-text box
const BODY_SIZE_PT = ENTRY_SIZE_PT;
const BODY_INSET_X = 18;
const BODY_INSET_Y = Math.ceil(printPixels(BODY_SIZE_PT)) + 4;
/**
 * Borrow only unused space from the adjacent section before refusing overflow.
 *
 * `narrativeFormat` is optional so callers that only know the two strings (some
 * tests, and older integrations) keep working; a report always carries the real
 * value, and formatting only ever *adds* height.
 */
export function fitNarratives(
  report: Pick<EchoReport, 'reportText' | 'conclusion'> & {
    readonly narrativeFormat?: EchoReport['narrativeFormat'];
  },
  requested: { report: number; conclusion: number },
) {
  const fitted = fitBoxesToPage(requested, fitPriority(requested));
  const formatting = report.narrativeFormat ?? null;
  const needed = (key: 'report' | 'conclusion') =>
    Math.max(
      RESIZE.minHeight,
      requiredBoxHeight(
        richTextOf(key === 'report' ? report.reportText : report.conclusion, formatting?.[key]),
        NARRATIVE_BOXES.report.width,
      ),
    );
  const body = needed('report');
  const summary = needed('conclusion');
  if (body + summary > BOX_CAPACITY) return fitted;
  const height = Math.min(BOX_CAPACITY - summary, Math.max(fitted.report, body));
  return {
    report: height,
    conclusion: Math.min(BOX_CAPACITY - height, Math.max(fitted.conclusion, summary)),
  };
}

/**
 * Lays a narrative box out line by line.
 *
 * A box holds whole lines only: the loop stops as soon as the next line would
 * cross the printed border and reports the overflow instead of printing text
 * over the rule or onto a second page.
 */
function bodyTextBlocks(text: RichText, box: RectBlock) {
  const baseSize = printPixels(BODY_SIZE_PT);
  const maxWidth = box.width - BODY_INSET_X * 2;
  const lines = text.text.trim() === '' ? [] : wrapRichText(text, maxWidth, baseSize);
  const bottom = box.y + box.height;
  const visible: TextBlock[] = [];
  // An enlarged first word is taller than the base line, so its baseline moves
  // down until the ascender clears the top rule instead of printing over it.
  const ascentOf = (size: number): number => Math.ceil(size * 0.8);
  const firstAscent = lines.length > 0 ? ascentOf(lines[0]!.size) : 0;
  let cursor = box.y + BODY_INSET_Y + Math.max(0, firstAscent - ascentOf(baseSize));
  let overflow = false;

  for (const line of lines) {
    // Descenders plus the box's bottom rule must stay inside the paper.
    const descent = Math.ceil(line.size * 0.35) + 8;
    if (cursor + descent > bottom) {
      overflow = true;
      break;
    }
    const runs = line.runs.map((run) => textRun(run, baseSize));
    const formatted = line.runs.some((run) => !isPlainFormat(run.format));
    const plainLine = line.runs.map((run) => run.text).join('');
    visible.push({
      kind: 'text',
      x: line.rtl ? box.x + box.width - BODY_INSET_X : box.x + BODY_INSET_X,
      y: cursor,
      text: plainLine,
      size: line.size,
      maxWidth,
      font: line.rtl ? ARABIC_STACK : SERIF_STACK,
      align: line.rtl ? 'right' : 'left',
      rtl: line.rtl,
      runs: formatted ? runs : undefined,
    });
    cursor += lineHeightFor(line.size);
  }

  return { visible, overflow };
}

/** Absolute px size + decorations of one rich run at the layout's base size. */
function textRun(run: RichTextRun, baseSize: number): TextRun {
  const format = run.format ?? PLAIN_FORMAT;
  return {
    text: run.text,
    size: baseSize * format.scale,
    bold: format.bold,
    underline: format.underline,
  };
}

// Include the descent and bottom border below the last baseline.
const firstLineHeight = BODY_INSET_Y + Math.ceil(printPixels(BODY_SIZE_PT) * 0.35) + 8;

/** Whole base-size lines that fit inside a box (used by the tests and hints). */
export function bodyCapacity(boxHeight: number): number {
  return Math.max(
    0,
    1 + Math.floor((boxHeight - firstLineHeight) / lineHeightFor(printPixels(BODY_SIZE_PT))),
  );
}

/**
 * Height a narrative needs inside `boxWidth`, in template px.
 *
 * Each line is as tall as its largest run, so emphasised text can never collide
 * with the line below it.
 */
export function requiredBoxHeight(text: RichText | string, boxWidth: number): number {
  const baseSize = printPixels(BODY_SIZE_PT);
  const rich = typeof text === 'string' ? richTextOf(text) : text;
  const lines = wrapRichText(rich, boxWidth - 2 * BODY_INSET_X, baseSize);
  let height = BODY_INSET_Y;
  for (let index = 0; index < lines.length - 1; index += 1) {
    height += lineHeightFor(lines[index]!.size);
  }
  const last = lines[lines.length - 1]!;
  return height + Math.ceil(last.size * 0.35) + 8;
}

export { BODY_INSET_X, BODY_INSET_Y, BODY_SIZE_PT };
