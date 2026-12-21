import { fieldById } from '@/data/fields';
import {
  BOX_CAPACITY,
  BOX_GAP,
  fitBoxesToPage,
  NARRATIVE_BOXES,
  PARAMETER_TABLE,
  PATIENT_GRID,
  pageHeight,
  ptToPx,
  RESIZE,
} from './geometry';
import { ageDateBox, fitPriority, PARAMETER_SLOTS } from './layout';
import type { Box } from './geometry';

/**
 * Clickable regions of the printed sheet.
 *
 * These drive the "write directly on the page" mode: the preview paints the
 * template bitmap and lays transparent inputs exactly over the cells, so the
 * clinician fills the sheet itself instead of a form beside it.
 */

export type HotspotKey =
  'patient.name' | 'patient.age' | 'patient.referredBy' | 'patient.studyDate' | `field.${string}`;

export interface CellHotspot {
  readonly key: HotspotKey;
  readonly kind: 'patient' | 'parameter';
  /** Region in template author space. */
  readonly box: Box;
  /**
   * Edge the entry starts from. Every cell of the sheet is filled from the
   * right (the document is Arabic), including numeric measurements.
   */
  readonly align: 'left' | 'right';
  readonly fontSizePx: number;
  readonly label: string;
  /** Units printed inside the cell (parameters only). */
  readonly unit?: string;
}

export type ResizableBoxKey = 'report' | 'conclusion';

export interface ResizeHandle {
  readonly key: ResizableBoxKey;
  /** Grab strip centred on the box's bottom border. */
  readonly box: Box;
  readonly minHeight: number;
  /** Largest height the box may take while the page stays A4. */
  readonly maxHeight: number;
  /** Height currently chosen for the box. */
  readonly height: number;
}

export interface TemplateHotspots {
  readonly cells: readonly CellHotspot[];
  readonly handles: readonly ResizeHandle[];
  /** Always the A4 sheet height: the page never grows. */
  readonly pageHeight: number;
  readonly boxes: {
    readonly report: Box;
    readonly conclusion: Box;
  };
}

export interface HotspotOptions {
  readonly studyDate?: string;
  readonly boxHeights?: { readonly report?: number; readonly conclusion?: number };
}

/**
 * Horizontal inset of a value cell's text box.
 *
 * The painter right-aligns a value `labelPadding` (14 px) from the cell's far
 * edge; the overlay uses the same inset so the typed glyphs land exactly where
 * the printed ones would, and the caret sits on the printed baseline.
 */
export const CELL_PADDING = PARAMETER_TABLE.labelPadding;

export function templateHotspots(options: HotspotOptions = {}): TemplateHotspots {
  const { top, rowDivider, bottom, rightBox } = PATIENT_GRID;
  const leftBox = ageDateBox(options.studyDate ?? '');
  const halfHeight = rowDivider - top;

  const cells: CellHotspot[] = [
    {
      key: 'patient.age',
      kind: 'patient',
      box: { x: leftBox.x, y: top, width: leftBox.width, height: halfHeight },
      align: 'right',
      fontSizePx: ptToPx(PATIENT_GRID.valueSizePt),
      label: 'Age',
    },
    {
      key: 'patient.studyDate',
      kind: 'patient',
      box: { x: leftBox.x, y: rowDivider, width: leftBox.width, height: bottom - rowDivider },
      align: 'right',
      fontSizePx: ptToPx(PATIENT_GRID.valueSizePt),
      label: 'Study date',
    },
    {
      key: 'patient.name',
      kind: 'patient',
      box: { x: rightBox.x, y: top, width: rightBox.width, height: halfHeight },
      align: 'right',
      fontSizePx: ptToPx(PATIENT_GRID.valueSizePt),
      label: 'Patient name',
    },
    {
      key: 'patient.referredBy',
      kind: 'patient',
      box: { x: rightBox.x, y: rowDivider, width: rightBox.width, height: bottom - rowDivider },
      align: 'right',
      fontSizePx: ptToPx(PATIENT_GRID.valueSizePt),
      label: 'Referring physician',
    },
  ];

  const columns = PARAMETER_TABLE.columns;
  const rows = PARAMETER_TABLE.rows;

  PARAMETER_SLOTS.forEach((slots, rowIndex) => {
    const rowTop = rows[rowIndex]!;
    const rowBottom = rows[rowIndex + 1]!;
    slots.forEach((fieldId, columnIndex) => {
      if (!fieldId) return;
      const field = fieldById(fieldId);
      if (!field) return;
      const cellIndex = columnIndex * 2 + 1;
      const start = columns[cellIndex]! + CELL_PADDING;
      const end = columns[cellIndex + 1]! - CELL_PADDING;
      cells.push({
        key: `field.${fieldId}`,
        kind: 'parameter',
        box: { x: start, y: rowTop + 2, width: end - start, height: rowBottom - rowTop - 4 },
        align: 'right',
        fontSizePx: ptToPx(PARAMETER_TABLE.valueSizePt),
        // Screen-reader name; the printed label is already on the sheet.
        label: printedLabel(fieldId),
        unit: field.unit,
      });
    });
  });

  // Same fitting rule as the painter and the Word writer: both boxes share the
  // fixed A4 body, so the overlay can never drift away from the printed page.
  // The box the clinician stretched keeps its height; the other one yields.
  const requested = {
    report: options.boxHeights?.report ?? NARRATIVE_BOXES.report.height,
    conclusion: options.boxHeights?.conclusion ?? NARRATIVE_BOXES.conclusion.height,
  };
  const fitted = fitBoxesToPage(requested, fitPriority(requested));
  const reportHeight = fitted.report;
  const conclusionHeight = fitted.conclusion;

  const reportBox: Box = { ...NARRATIVE_BOXES.report, height: reportHeight };
  // The conclusion keeps its 64 px gap below the report box, as on the sheet.
  const conclusionY = reportBox.y + reportHeight + BOX_GAP;
  const conclusionBox: Box = { ...NARRATIVE_BOXES.conclusion, y: conclusionY, height: conclusionHeight };

  const handledStrip = (box: Box, key: ResizableBoxKey, height: number, maxHeight: number): ResizeHandle => ({
    key,
    box: {
      x: box.x,
      y: box.y + box.height - RESIZE.handleHeight / 2,
      width: box.width,
      height: RESIZE.handleHeight,
    },
    minHeight: RESIZE.minHeight,
    maxHeight,
    height,
  });

  // What each box may grow to without pushing the other one past the sheet's
  // signature band: both share the page's fixed narrative capacity.
  const reportCeiling = Math.max(RESIZE.minHeight, BOX_CAPACITY - RESIZE.minHeight);
  const conclusionCeiling = Math.max(RESIZE.minHeight, BOX_CAPACITY - RESIZE.minHeight);

  return {
    cells,
    handles: [
      handledStrip(reportBox, 'report', reportHeight, reportCeiling),
      handledStrip(conclusionBox, 'conclusion', conclusionHeight, conclusionCeiling),
    ],
    pageHeight: pageHeight(fitted),
    boxes: { report: reportBox, conclusion: conclusionBox },
  };
}

/** Short label printed on the sheet for a parameter (matches the canvas). */
export function printedLabel(fieldId: string): string {
  switch (fieldId) {
    case 'ivsd':
      return 'IVS';
    case 'la-diameter':
      return 'LA dimension';
    case 'aortic-annulus':
      return 'Aortic ring';
    case 'ascending-aorta':
      return 'Ascending aorta';
    case 'pasp':
      return 'PASP';
    case 'lvef':
      return 'LVEF';
    case 'lvedd':
      return 'LVEDD';
    case 'tapse':
      return 'TAPSE';
    default: {
      const field = fieldById(fieldId);
      return field ? field.labelEn.replace(/\s*\(.*\)$/, '') : fieldId;
    }
  }
}

/** Value currently stored for a hotspot key. */
export function hotspotValue(
  key: HotspotKey,
  patient: { name: string; age: string; referredBy: string; studyDate: string },
  findings: ReadonlyMap<string, string>,
): string {
  if (key === 'patient.name') return patient.name;
  if (key === 'patient.age') return patient.age;
  if (key === 'patient.referredBy') return patient.referredBy;
  if (key === 'patient.studyDate') return patient.studyDate;
  return findings.get(key.slice('field.'.length)) ?? '';
}

/**
 * Converts a pointer delta in screen px into author px for the current
 * preview scale. `displayWidth` is the rendered width of the sheet.
 */
export function screenDeltaToAuthor(deltaPx: number, displayWidth: number): number {
  if (!Number.isFinite(displayWidth) || displayWidth <= 0) return deltaPx;
  return (deltaPx / displayWidth) * 1387;
}

/**
 * Clamps a resize result to the allowed range.
 *
 * Dragging stays pixel-accurate on purpose: snapping to a grid would make the
 * box jump away from the pointer. The keyboard path adds `RESIZE.step` itself.
 */
export function clampBoxHeight(
  height: number,
  min: number = RESIZE.minHeight,
  max: number = RESIZE.maxHeight,
): number {
  if (Number.isNaN(height)) return min;
  if (!Number.isFinite(height)) return height > 0 ? max : min;
  return Math.min(max, Math.max(min, Math.round(height)));
}

/**
 * Applies a requested height to one box and re-fits the pair inside the A4
 * sheet. The edited box keeps the requested (clamped) height; the other one
 * yields the space, so the page never grows and no box leaves the sheet.
 */
export function resizeBoxes(
  boxes: { report: number; conclusion: number },
  key: ResizableBoxKey,
  height: number,
): { report: number; conclusion: number } {
  const next = { ...boxes, [key]: clampBoxHeight(height, RESIZE.minHeight, RESIZE.maxHeight) };
  return fitBoxesToPage(next, key);
}
