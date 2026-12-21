import { describe, expect, it } from 'vitest';
import {
  clampBoxHeight,
  hotspotValue,
  resizeBoxes,
  screenDeltaToAuthor,
  templateHotspots,
} from '@/core/template/hotspots';
import {
  FOOTER,
  NARRATIVE_BOXES,
  PARAMETER_TABLE,
  PATIENT_GRID,
  RESIZE,
  TEMPLATE_HEIGHT,
  TEMPLATE_WIDTH,
} from '@/core/template/geometry';

describe('templateHotspots — cells', () => {
  const { cells } = templateHotspots();

  it('exposes the four patient fields over their printed boxes', () => {
    const keys = cells.filter((cell) => cell.kind === 'patient').map((cell) => cell.key);
    expect(keys).toEqual(['patient.age', 'patient.studyDate', 'patient.name', 'patient.referredBy']);
  });

  it('places the age box in the upper-left value table', () => {
    const age = cells.find((cell) => cell.key === 'patient.age')!;
    expect(age.box.x + age.box.width).toBe(PATIENT_GRID.leftBox.x + PATIENT_GRID.leftBox.width);
    expect(age.box.y).toBe(PATIENT_GRID.top);
    expect(age.box.width).toBeLessThanOrEqual(PATIENT_GRID.leftBox.width);
    const dated = templateHotspots({ studyDate: '2026-03-14' }).cells;
    expect(dated[0]!.box.width).toBe(dated[1]!.box.width);
    expect(dated[0]!.box.width).toBeLessThan(age.box.width);
  });

  it('places the name box in the upper-right value table', () => {
    const name = cells.find((cell) => cell.key === 'patient.name')!;
    expect(name.box.x).toBe(PATIENT_GRID.rightBox.x);
    expect(name.box.y).toBe(PATIENT_GRID.top);
  });

  it('fills every cell from its right edge', () => {
    // The sheet is an Arabic document: entries start at the right, including
    // the numeric measurements and the day-first study date.
    for (const cell of cells) expect(cell.align).toBe('right');
  });

  it('exposes the eight printable parameters in reading order', () => {
    const parameters = cells
      .filter((cell) => cell.kind === 'parameter')
      .map((cell) => ({ key: cell.key, x: cell.box.x, y: cell.box.y }));
    // Reading order is down the left column, then down the right one — the same
    // path the doctor follows on the paper.
    const path = parameters
      .slice()
      .sort((left, right) => (left.x === right.x ? left.y - right.y : left.x - right.x))
      .map((cell) => cell.key);
    expect(path).toEqual([
      'field.lvef',
      'field.lvedd',
      'field.ivsd',
      'field.la-diameter',
      'field.pasp',
      'field.tapse',
      'field.aortic-annulus',
      'field.ascending-aorta',
    ]);
    // Four rows per column, and every cell sits inside its own row band.
    expect(new Set(parameters.map((cell) => cell.y)).size).toBe(4);
  });

  it('puts every parameter cell inside its table cell', () => {
    for (const cell of cells.filter((entry) => entry.kind === 'parameter')) {
      expect(cell.box.x).toBeGreaterThan(PARAMETER_TABLE.x);
      expect(cell.box.x + cell.box.width).toBeLessThanOrEqual(PARAMETER_TABLE.x + PARAMETER_TABLE.width);
      expect(cell.box.y).toBeGreaterThanOrEqual(PARAMETER_TABLE.rows[0]!);
      expect(cell.box.y + cell.box.height).toBeLessThanOrEqual(PARAMETER_TABLE.rows.at(-1)!);
    }
  });

  it('keeps cells from overlapping each other', () => {
    for (let i = 0; i < cells.length; i += 1) {
      for (let j = i + 1; j < cells.length; j += 1) {
        const a = cells[i]!.box;
        const b = cells[j]!.box;
        const overlaps =
          a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height;
        expect(overlaps).toBe(false);
      }
    }
  });
});

describe('templateHotspots — resize handles', () => {
  it('offers a handle for each free-text box', () => {
    const { handles } = templateHotspots();
    expect(handles.map((handle) => handle.key)).toEqual(['report', 'conclusion']);
  });

  it('places each handle on the bottom border of its box', () => {
    const { handles, boxes } = templateHotspots();
    const reportHandle = handles.find((handle) => handle.key === 'report')!;
    expect(reportHandle.box.y + handleCenter(reportHandle)).toBeCloseTo(
      boxes.report.y + boxes.report.height,
      5,
    );
  });

  it('pushes the conclusion down while the page stays A4 when the report box grows', () => {
    const base = templateHotspots();
    const bigger = templateHotspots({ boxHeights: { report: NARRATIVE_BOXES.report.height + 100 } });
    expect(bigger.boxes.report.height).toBe(NARRATIVE_BOXES.report.height + 100);
    expect(bigger.boxes.conclusion.y).toBe(base.boxes.conclusion.y + 100);
    // The page is A4, always.
    expect(bigger.pageHeight).toBe(TEMPLATE_HEIGHT);
    expect(base.pageHeight).toBe(TEMPLATE_HEIGHT);
  });

  it('caps the report box at the paper left by the other box', () => {
    // Growing the report by 260 px would need 260 px of paper that A4 does not
    // have, so the request is fitted instead of spilling onto a second page.
    const huge = templateHotspots({ boxHeights: { report: NARRATIVE_BOXES.report.height + 260 } });
    expect(huge.boxes.report.height).toBeLessThan(NARRATIVE_BOXES.report.height + 260);
    expect(huge.boxes.report.height).toBe(RESIZE.maxHeight);
    expect(huge.pageHeight).toBe(TEMPLATE_HEIGHT);
  });

  it('shrinks the report to fit a grown conclusion instead of growing the page', () => {
    const taller = templateHotspots({
      boxHeights: { conclusion: NARRATIVE_BOXES.conclusion.height + 100 },
    });
    expect(taller.pageHeight).toBe(TEMPLATE_HEIGHT);
    expect(taller.boxes.report.y).toBe(NARRATIVE_BOXES.report.y);
    expect(taller.boxes.conclusion.height).toBe(NARRATIVE_BOXES.conclusion.height + 100);
    expect(taller.boxes.report.height).toBeLessThan(NARRATIVE_BOXES.report.height);
    expect(taller.boxes.report.height).toBeGreaterThanOrEqual(RESIZE.minHeight);
  });

  it('never shrinks below the template page', () => {
    const tiny = templateHotspots({ boxHeights: { report: RESIZE.minHeight, conclusion: RESIZE.minHeight } });
    expect(tiny.pageHeight).toBe(TEMPLATE_HEIGHT);
  });

  it('never lets a box reach the signature band', () => {
    const huge = templateHotspots({
      boxHeights: { report: RESIZE.maxHeight * 4, conclusion: RESIZE.maxHeight * 4 },
    });
    const bottom = huge.boxes.conclusion.y + huge.boxes.conclusion.height;
    expect(bottom).toBeLessThanOrEqual(FOOTER.top);
    expect(huge.pageHeight).toBe(TEMPLATE_HEIGHT);
  });

  it('publishes a per-box ceiling that keeps the page A4', () => {
    for (const handle of templateHotspots().handles) {
      expect(handle.maxHeight).toBeGreaterThanOrEqual(handle.minHeight);
      const stretched = templateHotspots({ boxHeights: { [handle.key]: handle.maxHeight } });
      const bottom = stretched.boxes.report.y + stretched.boxes.report.height;
      expect(stretched.boxes.conclusion.y).toBeGreaterThanOrEqual(bottom);
      expect(stretched.boxes.conclusion.y + stretched.boxes.conclusion.height).toBeLessThanOrEqual(
        FOOTER.top,
      );
    }
  });

  it('keeps the conclusion below the report box at every size', () => {
    for (const height of [80, 200, 552, 900, 1600]) {
      const { boxes } = templateHotspots({ boxHeights: { report: height } });
      expect(boxes.conclusion.y).toBeGreaterThanOrEqual(boxes.report.y + boxes.report.height);
    }
  });
});

describe('resizeBoxes', () => {
  it('keeps both boxes inside the A4 sheet', () => {
    const grown = resizeBoxes(
      { report: NARRATIVE_BOXES.report.height, conclusion: NARRATIVE_BOXES.conclusion.height },
      'report',
      RESIZE.maxHeight * 3,
    );
    expect(grown.report).toBeLessThanOrEqual(RESIZE.maxHeight);
    expect(grown.report + grown.conclusion).toBeLessThanOrEqual(FOOTER.top - NARRATIVE_BOXES.report.y);
  });

  it('yields space from the other box when the conclusion grows', () => {
    const next = resizeBoxes(
      { report: NARRATIVE_BOXES.report.height, conclusion: NARRATIVE_BOXES.conclusion.height },
      'conclusion',
      NARRATIVE_BOXES.conclusion.height + 200,
    );
    expect(next.conclusion).toBe(NARRATIVE_BOXES.conclusion.height + 200);
    expect(next.report).toBeLessThan(NARRATIVE_BOXES.report.height);
  });
});

describe('clampBoxHeight', () => {
  it('enforces the minimum and keeps pixel accuracy', () => {
    expect(clampBoxHeight(10)).toBe(RESIZE.minHeight);
    expect(clampBoxHeight(547.4)).toBe(547);
    expect(clampBoxHeight(552)).toBe(552);
  });

  it('enforces the maximum', () => {
    expect(clampBoxHeight(99999)).toBe(RESIZE.maxHeight);
  });

  it('rejects non-finite input', () => {
    expect(clampBoxHeight(Number.NaN)).toBe(RESIZE.minHeight);
    expect(clampBoxHeight(Number.POSITIVE_INFINITY)).toBe(RESIZE.maxHeight);
  });
});

describe('screenDeltaToAuthor', () => {
  it('converts a screen drag into author units', () => {
    // Dragging half the sheet width == half the author width.
    expect(screenDeltaToAuthor(250, 500)).toBeCloseTo(TEMPLATE_WIDTH / 2, 5);
  });

  it('is defensive against a zero-width container', () => {
    expect(screenDeltaToAuthor(12, 0)).toBe(12);
  });
});

describe('hotspotValue', () => {
  const patient = { name: 'Ahmad', age: '54', referredBy: 'Dr. K', studyDate: '2026-03-14' };
  const findings = new Map([['lvef', '58']]);

  it('reads patient fields and measurements', () => {
    expect(hotspotValue('patient.name', patient, findings)).toBe('Ahmad');
    expect(hotspotValue('patient.studyDate', patient, findings)).toBe('2026-03-14');
    expect(hotspotValue('field.lvef', patient, findings)).toBe('58');
  });

  it('returns an empty string for unmeasured fields', () => {
    expect(hotspotValue('field.pasp', patient, findings)).toBe('');
  });
});

function handleCenter(handle: { box: { y: number; height: number } }): number {
  return handle.box.height / 2;
}
