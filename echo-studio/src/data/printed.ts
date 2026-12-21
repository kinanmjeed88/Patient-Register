/**
 * Parameters printed in the `Parameter Values` box of the report.
 *
 * This is the single source of truth for the printed worksheet: the template
 * geometry derives its 2 × 4 grid from this list, and the measurement panel
 * always offers these fields whichever filter is active — a parameter that is
 * printed on the page must always be fillable from the form.
 *
 * Reading order is down the first column, then down the second, exactly as the
 * doctor reads the sheet: LVEF · LVEDD · IVS · LA dimension, then PASP · TAPSE ·
 * Aortic ring · Ascending aorta.
 */
export const PRINTED_PARAMETER_FIELD_IDS = [
  'lvef',
  'lvedd',
  'ivsd',
  'la-diameter',
  'pasp',
  'tapse',
  'aortic-annulus',
  'ascending-aorta',
] as const;

export type PrintedParameterFieldId = (typeof PRINTED_PARAMETER_FIELD_IDS)[number];

/**
 * Label printed next to every parameter, spelled exactly as on the doctor's
 * sheet (the catalogue names are longer: "IVSd (septal thickness)").
 */
const PRINTED_LABELS: Record<PrintedParameterFieldId, string> = {
  lvef: 'LVEF',
  lvedd: 'LVEDD',
  ivsd: 'IVS',
  'la-diameter': 'LA dimension',
  pasp: 'PASP',
  tapse: 'TAPSE',
  'aortic-annulus': 'Aortic ring',
  'ascending-aorta': 'Ascending aorta',
};

/** Printed label of a parameter; empty for an unknown or absent field. */
export function printedParameterLabel(fieldId: string | null): string {
  if (fieldId === null) return '';
  return PRINTED_LABELS[fieldId as PrintedParameterFieldId] ?? '';
}

/** Number of parameter rows of the printed table (two parameters per row). */
export const PRINTED_PARAMETER_ROWS = PRINTED_PARAMETER_FIELD_IDS.length / 2;

/**
 * The printed grid: pairs of field IDs, one pair per table row.
 *
 * The sheet is filled *down* each column, not across: the first half of the list
 * runs down the left column and the second half down the right one, so the
 * doctor reads LVEF → LVEDD → IVS → LA dimension and then PASP → TAPSE → Aortic
 * ring → Ascending aorta. A `null` slot means the cell exists on the paper but
 * carries no parameter (an odd-length list leaves the last right cell empty).
 */
export function printedParameterLayout(): readonly (readonly [string | null, string | null])[] {
  const ids = PRINTED_PARAMETER_FIELD_IDS;
  const rows = Math.ceil(ids.length / 2);
  const layout: (readonly [string | null, string | null])[] = [];
  for (let row = 0; row < rows; row += 1) {
    layout.push([ids[row] ?? null, ids[row + rows] ?? null] as const);
  }
  return layout;
}
