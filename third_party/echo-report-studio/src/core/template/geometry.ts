/**
 * Geometry of the doctor's printed template.
 *
 * Every number was measured from the signed reference sheet
 * (`assets/reference/template.png`, 1387 × 1962 px = A4 at ≈167.6 dpi) by
 * scanning the PNG for ink runs. The renderers (canvas preview, PNG export,
 * Word) all work from this single source, so the produced page matches the
 * reference layout.
 *
 * Printed typography uses the template DPI. Reference ink widths are metadata,
 * not font sizes; the painter limits only runs that exceed their available space.
 */

import { DEFAULT_CLINIC_PROFILE } from '@/core/clinic';
import { estimateTextWidth } from '@/core/render/textMetrics';
import { printedParameterLabel, printedParameterLayout } from '@/data/printed';

export const ENTRY_SIZE_PT = 14;
export const HEADING_SIZE_PT = 16;
export const TITLE_SIZE_PT = 18;
/** Printed points on the A4 bitmap, distinct from the browser's CSS px. */
export function printPixels(points: number) {
  return (points * PX_PER_DPI) / 72;
}
export const TEMPLATE_WIDTH = 1387;
export const TEMPLATE_HEIGHT = 1962;
/** CSS px per millimetre at the template's native scale (A4 width 210 mm). */
export const PX_PER_MM = TEMPLATE_WIDTH / 210;
/** 1 pt = 1/72 in and 1 px = 1/96 in. */
export const PX_PER_PT = 96 / 72;
export const PX_PER_DPI = 167.6;

export const SERIF_STACK = '"Times New Roman", Times, "Liberation Serif", serif';
export const ARABIC_STACK = '"Times New Roman", "Traditional Arabic", "Noto Naskh Arabic", "Amiri", serif';

/** Rule weights measured from the reference. */
export const RULE_THIN = 2;
export const RULE_MEDIUM = 3;
export const RULE_THICK = 4;

export const INK = '#111111';

export interface Box {
  readonly x: number;
  readonly y: number;
  readonly width: number;
  readonly height: number;
}

export interface TextSpec {
  readonly text: string;
  readonly baseline: number;
  readonly baseSizePt: number;
  /** Ink width to reproduce, in template px. `0` = render at `baseSizePt`. */
  readonly targetWidth: number;
  readonly arabic: boolean;
}

/**
 * Centred header block. Ink bands measured on the reference sheet.
 *
 * The strings below are only the *defaults* of the identity block (the painter
 * and the Word writer read `ClinicProfile`, which the clinician edits in
 * Settings); the targets stay here because they describe the paper.
 */
export const HEADER = {
  doctorLabel: {
    text: DEFAULT_CLINIC_PROFILE.doctorTitle,
    baseline: 101,
    baseSizePt: ENTRY_SIZE_PT,
    targetWidth: 55,
    arabic: true,
  },
  doctorName: {
    text: DEFAULT_CLINIC_PROFILE.doctorName,
    baseline: 151,
    baseSizePt: TITLE_SIZE_PT,
    targetWidth: 214,
    arabic: true,
  },
  specialty: {
    text: DEFAULT_CLINIC_PROFILE.specialty,
    baseline: 202,
    baseSizePt: ENTRY_SIZE_PT,
    targetWidth: 415,
    arabic: true,
  },
  boardLine: {
    text: DEFAULT_CLINIC_PROFILE.boardLine,
    baseline: 249,
    baseSizePt: ENTRY_SIZE_PT,
    targetWidth: 411,
    arabic: false,
  },
  reportTitle: {
    text: DEFAULT_CLINIC_PROFILE.reportTitle,
    baseline: 298,
    baseSizePt: TITLE_SIZE_PT,
    targetWidth: 361,
    arabic: false,
  },
} as const satisfies Record<string, TextSpec>;

/**
 * Space reserved for an optional logo / icon in the header.
 *
 * The logo is centred on the header's axis and printed *above* the identity
 * lines, inside the blank band that runs from the top margin (`top`) to just
 * above the "الدكتور" line. The type sizes are unaffected — the picture occupies
 * the empty strip the sheet already has.
 *
 * The band currently has no spare height (the identity block starts at y = 66
 * on the measured reference), so `maxHeight` is the band's own height: a logo
 * is scaled down to fit instead of pushing the text down.
 */
export const HEADER_LOGO = {
  centerX: TEMPLATE_WIDTH / 2,
  /** Top of the band a logo may occupy. */
  top: 10,
  /**
   * Bottom of the band. The "الدكتور" ascenders reach ≈ y82, so the band stops
   * below them: the picture can never touch the type, and the identity block
   * keeps the exact position measured on the reference sheet.
   */
  bottom: 60,
  maxWidth: 300,
  maxHeight: 50,
  /** Shortest edge a logo may be squeezed into (keeps a wide banner legible). */
  minHeight: 18,
} as const;

/**
 * Patient grid: two value tables with the labels between / right of them.
 * Left table: age (top) and date (bottom). Right table: name and referrer.
 */
export const PATIENT_GRID = {
  top: 327,
  rowDivider: 398,
  bottom: 470,
  // Outer extents, measured on the reference sheet (left 127–459, right 616–1093).
  leftBox: { x: 127, width: 333 } as const,
  rightBox: { x: 616, width: 478 } as const,
  ageLabel: { right: 563, baseline: 371, text: 'العمر:', targetWidth: 45 },
  dateLabel: { right: 563, baseline: 442, text: 'التاريخ:', targetWidth: 50 },
  nameLabel: { right: 1243, baseline: 372, text: 'اسم المريض:', targetWidth: 90 },
  referrerLabel: { right: 1243, baseline: 442, text: 'الطبيب المرسل:', targetWidth: 108 },
  labelSizePt: ENTRY_SIZE_PT,
  valueSizePt: ENTRY_SIZE_PT,
  valuePadding: 12,
} as const;

/**
 * Full-width rule under the header block.
 *
 * `y` is a centre line, not a top edge: the reference band is y517–519 and its
 * neighbours are blank. `layout.ts` converts it to whole-pixel edges.
 */
export const HEADER_RULE = { x: 83, width: 1218, y: 518, weight: RULE_MEDIUM } as const;

/**
 * Parameter table: 5 columns × 4 body rows, every cell ruled.
 *
 * The printed parameters are declared once in `data/printed.ts` (LVEF, LVEDD,
 * IVS, LA dimension, PASP, TAPSE, Aortic ring, Ascending aorta) and paired here
 * as `[left column, right column]` per row, which is exactly how the paper is
 * read. `rows` therefore always has `PRINTED_PARAMETER_ROWS + 1` edges.
 */
const TABLE_LABEL_PADDING = 14;
/** Space kept between a label and its rule so no glyph touches the line. */
const LABEL_COLUMN_SLACK = 12;
/** Times New Roman bold sets a little wider than the regular advances. */
const BOLD_ADVANCE_FACTOR = 1.06;
/** A value column narrower than this would condense "28 mmHg" noticeably. */
const MIN_VALUE_COLUMN = 180;
/** Column edges measured on the signed sheet, used only if the labels fit. */
const REFERENCE_COLUMNS = [190, 395, 692, 897, 1195] as const;
const TABLE_X = 190;
const TABLE_WIDTH = 1005;

/** Width one label column needs so its widest label prints uncut. */
function labelColumnWidth(labels: readonly string[], size: number): number {
  const widest = labels.reduce(
    (width, label) => Math.max(width, estimateTextWidth(label, size) * BOLD_ADVANCE_FACTOR),
    0,
  );
  return Math.ceil(widest) + 2 * TABLE_LABEL_PADDING + LABEL_COLUMN_SLACK;
}

/**
 * Edges of the four printed columns (label, value, label, value).
 *
 * The table keeps the extents measured on the signed sheet; only the internal
 * rules move, so the doctor's longer labels ("Ascending aorta") print at full
 * size instead of being condensed into a cell that was drawn for "IVS".
 */
function parameterTableColumns(): readonly [number, number, number, number, number] {
  const layout = printedParameterLayout();
  const size = printPixels(ENTRY_SIZE_PT);
  const left = labelColumnWidth(
    layout.map((row) => printedParameterLabel(row[0])),
    size,
  );
  const right = labelColumnWidth(
    layout.map((row) => printedParameterLabel(row[1])),
    size,
  );
  const room = TABLE_WIDTH - left - right;
  if (room < 2 * MIN_VALUE_COLUMN) return REFERENCE_COLUMNS;
  const valueWidth = Math.floor(room / 2);
  const second = TABLE_X + left;
  const third = second + valueWidth;
  const fourth = third + right;
  return [TABLE_X, second, third, fourth, TABLE_X + TABLE_WIDTH];
}

/** Column edges of the printed parameter table. */
export const PARAMETER_COLUMNS = parameterTableColumns();

export const PARAMETER_TABLE = {
  x: TABLE_X,
  // Inclusive extents x190–1194 (1005 px) and y574–801; rules are hairline
  // (1 px at this resolution), as on the signed sheet.
  width: TABLE_WIDTH,
  columns: PARAMETER_COLUMNS,
  /** Horizontal rules: four measured body rows between 574 and 801. */
  rows: [574, 630, 686, 742, 801] as const,
  borderWeight: 1,
  labelSizePt: ENTRY_SIZE_PT,
  /** Type size of a captured value; the cell shrinks it if it would overflow. */
  valueSizePt: ENTRY_SIZE_PT,
  labelPadding: TABLE_LABEL_PADDING,
  /** Print order of the sheet: [left column, right column] per row. */
  layout: printedParameterLayout(),
} as const;

/** Section headings. Widths measured so the type matches the reference. */
export const SECTION_HEADINGS = {
  parameters: {
    text: 'Parameter Values',
    baseline: 558,
    x: 90,
    baseSizePt: HEADING_SIZE_PT,
    targetWidth: 162,
  },
  report: { text: 'Report', baseline: 844, x: 90, baseSizePt: HEADING_SIZE_PT, targetWidth: 63 },
  conclusion: { text: 'Conclusion', baseline: 1460, x: 90, baseSizePt: HEADING_SIZE_PT, targetWidth: 99 },
} as const;

/** Boxed free-text areas. Both are resizable by the clinician. */
/**
 * Extents of the two free-text boxes on the reference sheet, measured to the
 * outer edge of their 3 px border. `height` therefore includes both rules, which
 * is what the resize handle moves and what the Word export reproduces.
 */
export const NARRATIVE_BOXES = {
  // Measured inclusive extents: x87–1298 (1212 px), report y865–1417 (553 px),
  // conclusion y1481–1686 (206 px).
  report: { x: 87, y: 865, width: 1212, height: 553 },
  conclusion: { x: 87, y: 1481, width: 1212, height: 206 },
} as const;

/** Vertical gap between a heading baseline and its box top. */
export const HEADING_TO_BOX_GAP = {
  report: NARRATIVE_BOXES.report.y - SECTION_HEADINGS.report.baseline,
  conclusion: NARRATIVE_BOXES.conclusion.y - SECTION_HEADINGS.conclusion.baseline,
} as const;

/**
 * Border weight of the two free-text boxes: a 3 px band on the reference sheet.
 * (The header rule is 3 px too; the grid and table rules are 2 px.)
 */
export const BOX_BORDER_WEIGHT = 3;

/** Shortest box the drag handle (or a clamp) may produce. */
const RESIZE_MIN = 80;

/**
 * Bottom signature band.
 *
 * The band lives inside the A4 page (the sheet is *always* one A4 sheet), in the
 * blank strip that the reference sheet keeps under the conclusion box. It holds
 * the single word `signature`, right-aligned: by request there is no rule under
 * it, and no printed doctor name or stamp frame either.
 */
export const FOOTER = {
  /** Top of the band: below the template's own conclusion box, in the tail. */
  top: NARRATIVE_BOXES.conclusion.y + NARRATIVE_BOXES.conclusion.height,
  /** Bottom of the band: the page's bottom margin. */
  bottom: TEMPLATE_HEIGHT,
  /** Type size of the printed `signature` label. */
  labelSizePt: ENTRY_SIZE_PT,
  /**
   * Inner margin above the band and below it.
   *
   * It is also the print-safe margin: A4 printing clips a few millimetres on
   * every border, so nothing here is allowed closer to the paper's edge.
   */
  padding: 28,
  /**
   * Extra lift of the word above that print-safe margin: with no rule to sit
   * on, the label rises a little so it does not hang off the paper's edge.
   */
  labelLift: 24,
} as const;

/**
 * Baseline of the printed `signature` label.
 *
 * Measured up from the print-safe margin (descent + padding) and lifted once
 * more by `FOOTER.labelLift`, so the word sits clear of the paper edge with no
 * rule beneath it.
 */
export function signatureBaseline(): number {
  const descent = Math.round(ptToPx(FOOTER.labelSizePt) * 0.95);
  return FOOTER.bottom - FOOTER.padding - descent - FOOTER.labelLift;
}

/** The only text printed in the signature band. */
export const SIGNATURE_LABEL = 'signature';

/**
 * Vertical distance between the report box bottom and the conclusion box top.
 * Fixed: the sheet never changes size, only the split between the boxes does.
 */
export const BOX_GAP =
  NARRATIVE_BOXES.conclusion.y - (NARRATIVE_BOXES.report.y + NARRATIVE_BOXES.report.height);

/** Blank paper kept below the conclusion box (bottom margin of the sheet). */
export const PAGE_TAIL = TEMPLATE_HEIGHT - (NARRATIVE_BOXES.conclusion.y + NARRATIVE_BOXES.conclusion.height);

/**
 * Lowest y the conclusion box may reach: the top of the signature band.
 *
 * The page is A4 and nothing may print below this line, so the two boxes always
 * share this fixed amount of paper.
 */
export const CONTENT_BOTTOM = FOOTER.top;

/**
 * Total height the two narrative boxes may occupy together.
 *
 * The default split (553 + 206) already fills it to the pixel, so enlarging one
 * box always shrinks the other — the page never grows.
 */
export const BOX_CAPACITY = CONTENT_BOTTOM - BOX_GAP - NARRATIVE_BOXES.report.y;

/** Tallest the report box can get when the conclusion is at its minimum. */
export const MAX_REPORT_HEIGHT = Math.max(RESIZE_MIN, BOX_CAPACITY - RESIZE_MIN);

/**
 * Height available to the report box when the conclusion keeps its design
 * height — the ceiling for the drag handle and the keyboard nudge.
 */
/** Interaction constants for the drag-to-resize handles. */
export const RESIZE = {
  minHeight: RESIZE_MIN,
  maxHeight: MAX_REPORT_HEIGHT,
  /** Pointer travel (px, author space) before a drag starts. */
  activationDistance: 2,
  /** Height of the grab area rendered over each box's bottom edge. */
  handleHeight: 24,
  /** Keyboard nudge step. */
  step: 10,
  /** Bigger nudge with Shift. */
  pageStep: 60,
} as const;

/**
 * Clamps a pair of box heights so both boxes always fit inside the A4 sheet.
 *
 * The report box absorbs the difference: growing the conclusion shrinks the
 * report and vice-versa, so the page is A4 no matter what the clinician drags —
 * and the printed page can never spill onto a second sheet.
 */
export function fitBoxesToPage(
  boxes: { report: number; conclusion: number },
  /** The box the clinician is editing: it keeps its height, the other yields. */
  priority: 'report' | 'conclusion' = 'report',
): { report: number; conclusion: number } {
  const primaryKey = priority === 'conclusion' ? 'conclusion' : 'report';
  const secondaryKey = primaryKey === 'report' ? 'conclusion' : 'report';

  const primary = clampBoxHeight(
    boxes[primaryKey],
    RESIZE_MIN,
    Math.max(RESIZE_MIN, BOX_CAPACITY - RESIZE_MIN),
  );
  const secondary = clampBoxHeight(
    boxes[secondaryKey],
    RESIZE_MIN,
    Math.max(RESIZE_MIN, BOX_CAPACITY - primary),
  );

  return primaryKey === 'report'
    ? { report: primary, conclusion: secondary }
    : { report: secondary, conclusion: primary };
}

/** Rounds and bounds a single box height; shared by both boxes. */
export function clampBoxHeight(
  height: number,
  min: number = RESIZE_MIN,
  max: number = MAX_REPORT_HEIGHT,
): number {
  if (Number.isNaN(height)) return min;
  if (!Number.isFinite(height)) return height > 0 ? max : min;
  return Math.min(max, Math.max(min, Math.round(height)));
}

/** The page is A4 — always, whatever the box heights are. */
export function pageHeight(_boxes?: { report: number; conclusion: number }): number {
  return TEMPLATE_HEIGHT;
}

export function pxToMm(px: number): number {
  return Math.round((px / PX_PER_MM) * 100) / 100;
}

export function pxToPt(px: number): number {
  return Math.round((px / PX_PER_PT) * 10) / 10;
}

export function ptToPx(pt: number): number {
  return pt * PX_PER_PT;
}

/** Inches at the sheet's native scale (Word uses this for page size). */
export const PAGE_SIZE_INCHES = {
  width: Math.round((TEMPLATE_WIDTH / PX_PER_DPI) * 100) / 100,
  height: Math.round((TEMPLATE_HEIGHT / PX_PER_DPI) * 100) / 100,
} as const;
