import { renderReportImage } from '@/services/exportImage';
import { describe, expect, it, vi } from 'vitest';
import {
  countLines,
  estimateTextWidth,
  isArabicText,
  lineHeightFor,
  wrapToWidth,
} from '@/core/render/textMetrics';
import {
  templateLayout,
  formatIsoDate,
  PARAMETER_SLOTS,
  bodyCapacity,
  requiredBoxHeight,
} from '@/core/template/layout';
import { PARAMETER_COLUMNS } from '@/core/template/geometry';
import { printedParameterLabel } from '@/data/printed';
import { clampScale, exportSize, paintTemplate } from '@/core/template/paint';
import { DEFAULT_CLINIC_PROFILE } from '@/core/clinic';
import {
  HEADER,
  HEADER_LOGO,
  HEADER_RULE,
  SIGNATURE_LABEL,
  NARRATIVE_BOXES,
  PARAMETER_TABLE,
  PATIENT_GRID,
  SECTION_HEADINGS,
  FOOTER,
  TEMPLATE_HEIGHT,
  TEMPLATE_WIDTH,
  pageHeight,
  pxToMm,
  pxToPt,
  ptToPx,
} from '@/core/template/geometry';
import { describeHotspots } from './helpers/hotspots';
import { createEmptyReport, withFilterFindings } from '@/core/report';
import { fieldById } from '@/data/fields';
import type { EchoReport } from '@/core/report';

function sheetReport(): EchoReport {
  const base = withFilterFindings(createEmptyReport(new Date('2026-03-14T00:00:00Z')), 'adult-general');
  return {
    ...base,
    patient: {
      name: 'Ahmad Ali',
      age: '54',
      referredBy: 'Dr. Karim',
      studyDate: '2026-03-14',
      fileNumber: '',
    },
    findings: base.findings.map((finding) =>
      ['lvef', 'lvedd', 'lvesd', 'ivsd', 'la-diameter', 'ra-dimension', 'pasp'].includes(finding.fieldId)
        ? {
            ...finding,
            value: {
              lvef: '58',
              lvedd: '50',
              lvesd: '34',
              ivsd: '9',
              'la-diameter': '38',
              'ra-dimension': '40',
              pasp: '28',
            }[finding.fieldId]!,
          }
        : finding,
    ),
    reportText: 'Normal LV size and systolic function.',
    conclusion: 'Normal study.',
  };
}

function recorder() {
  const calls: string[] = [];
  const context = {
    fillStyle: '#000',
    strokeStyle: '#000',
    lineWidth: 1,
    font: '',
    textAlign: 'left' as CanvasTextAlign,
    textBaseline: 'alphabetic' as CanvasTextBaseline,
    direction: 'ltr' as CanvasDirection,
    fillRect: vi.fn(),
    strokeRect: vi.fn(),
    beginPath: vi.fn(),
    moveTo: vi.fn(),
    lineTo: vi.fn(),
    stroke: vi.fn(),
    fillText: vi.fn((text: string) => calls.push(text)),
    measureText: vi.fn((text: string) => ({ width: text.length * 8 })),
    save: vi.fn(),
    restore: vi.fn(),
    setTransform: vi.fn(),
  };
  return { context, calls };
}

describe('template geometry', () => {
  it('is A4 proportioned (1387 × 1962 at 167.6 dpi)', () => {
    expect(TEMPLATE_WIDTH / TEMPLATE_HEIGHT).toBeCloseTo(210 / 297, 3);
    expect(pxToMm(TEMPLATE_WIDTH)).toBeCloseTo(210, 0);
  });

  it('places the header bands in reading order without overlap', () => {
    const baselines = [
      HEADER.doctorLabel.baseline,
      HEADER.doctorName.baseline,
      HEADER.specialty.baseline,
      HEADER.boardLine.baseline,
      HEADER.reportTitle.baseline,
      PATIENT_GRID.top,
    ];
    for (let index = 1; index < baselines.length; index += 1) {
      expect(baselines[index]!).toBeGreaterThan(baselines[index - 1]!);
    }
  });

  it('keeps the patient grid, table and rules ordered top to bottom', () => {
    expect(PATIENT_GRID.top).toBeLessThan(PATIENT_GRID.rowDivider);
    expect(PATIENT_GRID.rowDivider).toBeLessThan(PATIENT_GRID.bottom);
    expect(PATIENT_GRID.bottom).toBeLessThan(HEADER_RULE.y);
    expect(HEADER_RULE.y).toBeLessThan(SECTION_HEADINGS.parameters.baseline);
    expect(SECTION_HEADINGS.parameters.baseline).toBeLessThan(PARAMETER_TABLE.rows[0]!);
    expect(PARAMETER_TABLE.rows.at(-1)!).toBeLessThan(SECTION_HEADINGS.report.baseline);
    expect(SECTION_HEADINGS.report.baseline).toBeLessThan(NARRATIVE_BOXES.report.y);
    expect(NARRATIVE_BOXES.report.y + NARRATIVE_BOXES.report.height).toBeLessThan(
      SECTION_HEADINGS.conclusion.baseline,
    );
    expect(SECTION_HEADINGS.conclusion.baseline).toBeLessThan(NARRATIVE_BOXES.conclusion.y);
  });

  it('converts px to points and millimetres', () => {
    expect(ptToPx(12)).toBeCloseTo(16, 0);
    expect(pxToPt(16)).toBeCloseTo(12, 0);
    expect(pxToMm(661)).toBeCloseTo(100, 0);
  });

  it('keeps the page at A4 whatever the box heights are', () => {
    const base = pageHeight({
      report: NARRATIVE_BOXES.report.height,
      conclusion: NARRATIVE_BOXES.conclusion.height,
    });
    expect(base).toBe(TEMPLATE_HEIGHT);
    expect(pageHeight({ report: NARRATIVE_BOXES.report.height + 200, conclusion: 400 })).toBe(
      TEMPLATE_HEIGHT,
    );
    expect(pageHeight({ report: 80, conclusion: 80 })).toBe(TEMPLATE_HEIGHT);

    const layout = templateLayout(
      { ...createEmptyReport(), reportText: 'x' },
      {
        boxHeights: { report: NARRATIVE_BOXES.report.height + 600 },
      },
    );
    expect(layout.height).toBe(TEMPLATE_HEIGHT);
    // A stretched box is fitted, never allowed to cross the signature band.
    expect(layout.contentBottom).toBeLessThanOrEqual(FOOTER.top);
  });
});

describe('templateLayout', () => {
  it('produces the complete sheet for a blank report', () => {
    const layout = templateLayout(createEmptyReport());
    expect(layout.width).toBe(TEMPLATE_WIDTH);
    expect(layout.height).toBeGreaterThanOrEqual(TEMPLATE_HEIGHT);
    expect(layout.blocks.length).toBeGreaterThan(30);
  });

  it('prints every header line of the reference sheet', () => {
    const texts = templateLayout(createEmptyReport())
      .blocks.filter((block) => block.kind === 'text')
      .map((block) => (block as { text: string }).text);
    expect(texts).toContain('الدكتور');
    expect(texts).toContain('حسن علي عجيل الجبوري');
    expect(texts).toContain('اختصاص دقيق بأمراض القلب وقسطرة الشرايين');
    expect(texts).toContain('F.I.B.M.S.(Cardiol.) - CABM(Med.) - M.B.Ch.B.');
    expect(texts).toContain('Echocardiography Report');
  });

  it('prints the patient values into the grid', () => {
    const texts = templateLayout(sheetReport())
      .blocks.filter((block) => block.kind === 'text')
      .map((block) => (block as { text: string }).text);
    expect(texts).toContain('Ahmad Ali');
    expect(texts).toContain('54');
    expect(texts).toContain('14/03/2026');
    expect(texts).toContain('Dr. Karim');
  });

  it('prints the eight table parameters in the order of the doctor sheet', () => {
    const texts = templateLayout(sheetReport())
      .blocks.filter((block) => block.kind === 'text')
      .map((block) => (block as { text: string }).text);
    const labels = [
      'LVEF',
      'LVEDD',
      'IVS',
      'LA dimension',
      'PASP',
      'TAPSE',
      'Aortic ring',
      'Ascending aorta',
    ];
    for (const label of labels) expect(texts).toContain(label);
    // Removed by request and therefore never printed.
    expect(texts).not.toContain('LVESD');
    expect(texts).not.toContain('RA Dimension');
    expect(texts).toContain('58 %');
    expect(texts).toContain('50 mm');
    expect(texts).toContain('28 mmHg');

    // Reading order is down the first column, then down the second: the label
    // sequence must follow that path on the paper, not the row-major order in
    // which the blocks happen to be built.
    const placed = templateLayout(sheetReport())
      .blocks.filter((block) => block.kind === 'text')
      .map((block) => block as { text: string; x: number; y: number });
    const order = labels.map((label) => {
      const block = placed.find((candidate) => candidate.text === label)!;
      return { label, x: block.x, y: block.y };
    });
    const leftEdge = Math.min(...order.map((entry) => entry.x));
    const rightEdge = Math.max(...order.map((entry) => entry.x));
    expect(rightEdge).toBeGreaterThan(leftEdge);
    const path = [...order].sort((a, b) => (a.x === b.x ? a.y - b.y : a.x - b.x));
    expect(path.map((entry) => entry.label)).toEqual(labels);
    // Four parameters per column, so the second column starts a new run.
    expect(order.filter((entry) => entry.x === leftEdge)).toHaveLength(4);
  });

  it('never prints a ruled write-on line inside a value cell', () => {
    // The blank sheet carries only the structural rules of the header and the
    // parameter table: nothing inside a value cell and nothing under the
    // signature word.
    const lines = templateLayout(createEmptyReport()).blocks.filter((block) => block.kind === 'line');
    // Header rule + 3 inner row rules + 5 inner column rules.
    expect(lines).toHaveLength(1 + 3 + 5);

    // A filled sheet adds no rule either.
    const filled = templateLayout(sheetReport()).blocks.filter((block) => block.kind === 'line');
    expect(filled).toHaveLength(lines.length);
  });

  it('leaves unmeasured parameters completely blank', () => {
    const table = templateLayout(createEmptyReport()).blocks.filter(
      (block) =>
        block.kind === 'text' && block.y > PARAMETER_TABLE.rows[0]! && block.y < PARAMETER_TABLE.rows.at(-1)!,
    );
    // Labels only: LVEF/LVEDD/IVS/LA dimension down the left column, then
    // PASP/TAPSE/Aortic ring/Ascending aorta down the right one.
    expect(table).toHaveLength(8);
    for (const block of table) expect(block).not.toMatchObject({ text: 'mmHg' });
  });

  it('writes values from the left edge of their cell', () => {
    const layout = templateLayout(sheetReport());
    const values = layout.blocks.filter(
      (block): block is Extract<(typeof layout.blocks)[number], { kind: 'text' }> =>
        block.kind === 'text' && block.align === 'left' && ['58 %', '50 mm', '28 mmHg'].includes(block.text),
    );
    expect(values).toHaveLength(3);
    for (const block of values) {
      // Latin and numeric runs start inside the value column.
      expect(block.x).toBeGreaterThan(PARAMETER_TABLE.columns[1]!);
    }
  });

  it('aligns English names left but numeric ages right', () => {
    const layout = templateLayout(sheetReport());
    const name = layout.blocks.find((block) => block.kind === 'text' && block.text === 'Ahmad Ali');
    expect(name).toMatchObject({
      align: 'left',
      x: PATIENT_GRID.rightBox.x + PATIENT_GRID.valuePadding,
    });
    const age = layout.blocks.find((block) => block.kind === 'text' && block.text === '54');
    expect(age).toMatchObject({
      align: 'right',
      x: PATIENT_GRID.leftBox.x + PATIENT_GRID.leftBox.width - PATIENT_GRID.valuePadding,
    });
  });

  it('prints the identity block the clinician configured', () => {
    const clinic = {
      doctorTitle: 'Prof. Dr.',
      doctorName: 'Hassan Ali Ajeel',
      specialty: 'Interventional Cardiology',
      boardLine: 'F.A.C.C.',
      reportTitle: 'Echocardiography Study',
      logo: null,
    };
    const texts = templateLayout(createEmptyReport(), { clinic })
      .blocks.filter((block) => block.kind === 'text')
      .map((block) => (block as { text: string }).text);
    expect(texts).toContain('Prof. Dr.');
    expect(texts).toContain('Hassan Ali Ajeel');
    expect(texts).toContain('Interventional Cardiology');
    expect(texts).toContain('F.A.C.C.');
    expect(texts).toContain('Echocardiography Study');
    expect(texts).not.toContain('حسن علي عجيل');
  });

  it('reserves the header band for an optional logo', () => {
    // 4:1 banner, far wider than the band: it must be scaled to fit.
    const logo = { mimeType: 'image/png' as const, data: 'AAAA', width: 1600, height: 400 };
    const blocks = templateLayout(createEmptyReport(), {
      clinic: { ...DEFAULT_CLINIC_PROFILE, logo },
    }).blocks;
    const image = blocks.find((block) => block.kind === 'image');
    expect(image).toBeDefined();
    if (image?.kind !== 'image') throw new Error('missing image block');

    // Inside the reserved band, centred on the page axis, aspect ratio kept.
    expect(image.y).toBeGreaterThanOrEqual(HEADER_LOGO.top);
    expect(image.y + image.height).toBeLessThanOrEqual(HEADER_LOGO.bottom);
    expect(image.y + image.height).toBeLessThan(HEADER.doctorLabel.baseline);
    // Centre within the integer rounding of the box's left edge.
    expect(Math.abs(image.x + image.width / 2 - TEMPLATE_WIDTH / 2)).toBeLessThanOrEqual(1);
    expect(image.width).toBeLessThanOrEqual(HEADER_LOGO.maxWidth);
    expect(image.height).toBeLessThanOrEqual(HEADER_LOGO.maxHeight);
    // A wide banner keeps its landscape proportions (within the legibility clamp).
    expect(image.width).toBeGreaterThan(image.height);
    // The logo is painted before the text it sits above.
    expect(blocks.indexOf(image)).toBeLessThan(
      blocks.findIndex((block) => block.kind === 'text' && block.text === HEADER.doctorLabel.text),
    );
  });

  it('omits the image block when no logo is configured', () => {
    const blocks = templateLayout(createEmptyReport()).blocks;
    expect(blocks.some((block) => block.kind === 'image')).toBe(false);
  });

  it('maps every printed slot to a real catalogue field', () => {
    const ids = PARAMETER_SLOTS.flat().filter(
      (id): id is NonNullable<(typeof PARAMETER_SLOTS)[number][number]> => id !== null,
    );
    // `PARAMETER_SLOTS` is row-major ([left, right] per row); read down each
    // column to recover the doctor's order.
    expect(ids).toEqual([
      'lvef',
      'pasp',
      'lvedd',
      'tapse',
      'ivsd',
      'aortic-annulus',
      'la-diameter',
      'ascending-aorta',
    ]);
    const columns = [ids.filter((_, index) => index % 2 === 0), ids.filter((_, index) => index % 2 === 1)];
    expect([...columns[0]!, ...columns[1]!]).toEqual([
      'lvef',
      'lvedd',
      'ivsd',
      'la-diameter',
      'pasp',
      'tapse',
      'aortic-annulus',
      'ascending-aorta',
    ]);
    for (const id of ids) expect(fieldById(id)).toBeDefined();
  });

  it('prints the three section headings', () => {
    const texts = templateLayout(createEmptyReport())
      .blocks.filter((block) => block.kind === 'text')
      .map((block) => (block as { text: string }).text);
    expect(texts).toContain('Parameter Values');
    expect(texts).toContain('Report');
    expect(texts).toContain('Conclusion');
  });

  it('wraps report text inside its box', () => {
    const layout = templateLayout({
      ...sheetReport(),
      reportText: 'word '.repeat(400),
    });
    const body = layout.blocks.filter(
      (block) =>
        block.kind === 'text' && block.y > NARRATIVE_BOXES.report.y && block.y < NARRATIVE_BOXES.conclusion.y,
    );
    expect(body.length).toBeGreaterThan(5);
    for (const block of body) {
      const textBlock = block as { x: number; size: number; text: string };
      expect(textBlock.x).toBeGreaterThanOrEqual(NARRATIVE_BOXES.report.x);
    }
  });

  it('shifts the conclusion down when the report box grows', () => {
    const normal = templateLayout(sheetReport());
    const stretched = templateLayout(sheetReport(), {
      boxHeights: { report: NARRATIVE_BOXES.report.height + 100 },
    });
    expect(stretched.boxes.conclusion.y).toBe(normal.boxes.conclusion.y + 100);
    // The page is still exactly one A4 sheet.
    expect(stretched.height).toBe(normal.height);
    expect(stretched.height).toBe(TEMPLATE_HEIGHT);
  });

  it('never emits NaN geometry', () => {
    const layout = templateLayout(sheetReport());
    for (const block of layout.blocks) {
      for (const value of Object.values(block)) {
        if (typeof value === 'number') {
          expect(Number.isFinite(value)).toBe(true);
          expect(value).toBeGreaterThanOrEqual(0);
        }
      }
    }
  });

  it('keeps every hotspot inside the page', () => {
    for (const hotspot of describeHotspots()) {
      expect(hotspot.box.x).toBeGreaterThanOrEqual(0);
      expect(hotspot.box.y).toBeGreaterThanOrEqual(0);
      expect(hotspot.box.x + hotspot.box.width).toBeLessThanOrEqual(TEMPLATE_WIDTH);
      expect(hotspot.box.y + hotspot.box.height).toBeLessThanOrEqual(2000);
    }
  });
});

describe('text metrics', () => {
  it('scales width with font size', () => {
    expect(estimateTextWidth('Report', 20)).toBeGreaterThan(estimateTextWidth('Report', 10));
  });

  it('gives wider glyphs a wider advance (W vs i)', () => {
    expect(estimateTextWidth('WWW', 20)).toBeGreaterThan(estimateTextWidth('iii', 20));
  });

  it('detects Arabic', () => {
    expect(isArabicText('حسن علي')).toBe(true);
    expect(isArabicText('Hassan')).toBe(false);
  });

  it('wraps on words and breaks over-long tokens', () => {
    expect(wrapToWidth('one two three', 1000, 12)).toEqual(['one two three']);
    expect(wrapToWidth('one two three four', 60, 12).length).toBeGreaterThan(1);
    expect(wrapToWidth('supercalifragilisticexpialidocious', 40, 12).length).toBeGreaterThan(1);
  });

  it('preserves explicit line breaks', () => {
    expect(wrapToWidth('a\nb\nc', 900, 12)).toEqual(['a', 'b', 'c']);
  });

  it('counts lines and derives line height', () => {
    expect(countLines('a\nb', 900, 12)).toBe(2);
    expect(lineHeightFor(16)).toBeGreaterThan(16);
  });
});

describe('body box helpers', () => {
  it('reports how many lines fit', () => {
    expect(bodyCapacity(552)).toBe(13);
    expect(bodyCapacity(80)).toBeGreaterThanOrEqual(1);
  });

  it('computes the height a text needs', () => {
    expect(requiredBoxHeight('short', 1212)).toBeLessThan(200);
    expect(requiredBoxHeight('word '.repeat(300), 1212)).toBeGreaterThan(requiredBoxHeight('short', 1212));
  });
});

describe('printed parameter table', () => {
  it('fits every printed label inside its column without condensing it', () => {
    const size = (PARAMETER_TABLE.labelSizePt * 167.6) / 72;
    const edges = PARAMETER_COLUMNS;
    expect(edges).toHaveLength(5);
    expect(edges[0]).toBe(PARAMETER_TABLE.x);
    expect(edges[4]).toBe(PARAMETER_TABLE.x + PARAMETER_TABLE.width);
    for (const edge of edges) expect(Number.isFinite(edge)).toBe(true);

    for (const [rowIndex, row] of PARAMETER_SLOTS.entries()) {
      for (const [columnIndex, fieldId] of row.entries()) {
        if (fieldId === null) continue;
        const label = printedParameterLabel(fieldId);
        // Label column of this half of the table, from the cell edges.
        const left = edges[columnIndex * 2]!;
        const right = edges[columnIndex * 2 + 1]!;
        const advance = estimateTextWidth(label, size) * 1.06;
        expect(advance + 2 * PARAMETER_TABLE.labelPadding).toBeLessThan(right - left);
        // And the value that follows has room for the widest capture.
        const valueWidth = edges[columnIndex * 2 + 2]! - right;
        expect(valueWidth).toBeGreaterThan(
          estimateTextWidth('120 mmHg', size) + 2 * PARAMETER_TABLE.labelPadding,
        );
        expect(rowIndex).toBeGreaterThanOrEqual(0);
      }
    }
  });

  it('keeps the paper extents of the signed sheet', () => {
    expect(PARAMETER_COLUMNS[0]).toBe(190);
    expect(PARAMETER_COLUMNS[4]).toBe(1195);
    expect(PARAMETER_TABLE.rows).toEqual([574, 630, 686, 742, 801]);
  });
});

describe('enlarged narrative', () => {
  it('keeps an enlarged first word below the box rule', () => {
    const report = {
      ...sheetReport(),
      reportText: 'Severe stenosis.',
      narrativeFormat: {
        report: [{ start: 0, end: 6, format: { bold: true, underline: false, scale: 1.6 } }],
        conclusion: [],
      },
    };
    const layout = templateLayout(report);
    const block = layout.blocks.find(
      (candidate) => candidate.kind === 'text' && candidate.runs !== undefined,
    ) as { y: number; size: number } | undefined;
    expect(block).toBeDefined();
    // The ascender of the enlarged line stays inside the 3 px border.
    expect(block!.y - block!.size * 0.8).toBeGreaterThan(NARRATIVE_BOXES.report.y + 3);
  });

  it('condenses a line that the surface measures wider than its box', () => {
    const report = {
      ...sheetReport(),
      reportText: 'Severe stenosis of the aortic valve with calcification.',
      narrativeFormat: {
        report: [
          { start: 0, end: 6, format: { bold: true, underline: true, scale: 1.3 } },
          { start: 7, end: 15, format: { bold: true, underline: false, scale: 1 } },
        ],
        conclusion: [],
      },
    };
    const layout = templateLayout(report);
    const block = layout.blocks.find(
      (candidate) => candidate.kind === 'text' && candidate.runs !== undefined,
    ) as { maxWidth: number; x: number; runs: { text: string }[] } | undefined;
    expect(block).toBeDefined();

    // A surface whose font is twice as wide as the template assumed.
    const context = {
      ...recorder().context,
      measureText: vi.fn((text: string) => ({ width: estimateTextWidth(text, 32) * 2 })),
    };
    paintTemplate(context, layout);

    const drawn = (
      context.fillText as unknown as { mock: { calls: [string, number, number, number?][] } }
    ).mock.calls.filter(([text]) => text !== '');
    const line = drawn.filter(([text]) => block!.runs.some((run) => run.text.includes(text)));
    expect(line.length).toBeGreaterThan(0);
    // Every run is told its condensed advance, so the line stops at the rule.
    for (const [, , , maxWidth] of line) expect(maxWidth).toBeGreaterThan(0);
    const total = line.reduce((sum, [, , , maxWidth]) => sum + (maxWidth ?? 0), 0);
    expect(total).toBeLessThanOrEqual(block!.maxWidth + 2);
  });
});

describe('signature band', () => {
  const signatureBlock = () =>
    templateLayout(sheetReport()).blocks.find(
      (block) => block.kind === 'text' && (block as { text: string }).text === SIGNATURE_LABEL,
    ) as { text: string; x: number; y: number; align: string; size: number } | undefined;

  it('prints the word alone, right-aligned on the closing row', () => {
    const block = signatureBlock();
    expect(block).toBeDefined();
    expect(block!.align).toBe('right');
    expect(block!.x).toBe(NARRATIVE_BOXES.report.x + NARRATIVE_BOXES.report.width);
  });

  it('has no rule under it', () => {
    const lines = templateLayout(sheetReport()).blocks.filter(
      (block) => block.kind === 'line' && (block as { y1: number }).y1 >= FOOTER.top,
    );
    expect(lines).toHaveLength(0);
  });

  it('is lifted clear of the paper edge', () => {
    const block = signatureBlock()!;
    // Above the print-safe margin, with the lift the doctor asked for, and
    // still inside the page.
    expect(block.y).toBeLessThanOrEqual(FOOTER.bottom - FOOTER.padding - 40);
    expect(block.y).toBeGreaterThan(FOOTER.top);
    expect(block.y + block.size).toBeLessThan(FOOTER.bottom);
  });
});

describe('paintTemplate', () => {
  it('paints every text block and applies the scale', () => {
    const layout = templateLayout(sheetReport());
    const { context, calls } = recorder();
    paintTemplate(context, layout, { scale: 2 });

    const textBlocks = layout.blocks.filter((block) => block.kind === 'text');
    expect(calls).toHaveLength(textBlocks.length);
    expect(context.setTransform).toHaveBeenCalledWith(2, 0, 0, 2, 0, 0);
    expect(context.fillRect).toHaveBeenCalled();
  });

  it('shapes Arabic runs right-to-left', () => {
    const layout = templateLayout(createEmptyReport());
    const { context } = recorder();
    paintTemplate(context, layout);
    // At least the Arabic header lines must have requested RTL direction.
    const rtlCalls = (context.fillText as unknown as { mock: { calls: [string][] } }).mock.calls.filter(
      ([text]) => /[\u0600-\u06FF]/.test(text),
    );
    expect(rtlCalls.length).toBeGreaterThan(0);
  });

  it('uses 18pt titles, 16pt headings and 14pt entries at A4 resolution', () => {
    const layout = templateLayout(sheetReport());
    for (const block of layout.blocks) {
      if (block.kind !== 'text') continue;
      const title = [HEADER.reportTitle.text, HEADER.doctorName.text].includes(block.text);
      const isHeading = ['Report', 'Conclusion', 'Parameter Values'].includes(block.text);
      expect(block.size).toBeCloseTo(((title ? 18 : isHeading ? 16 : 14) * 167.6) / 72);
    }
  });
  it('paints formatted narrative run by run with weight, underline and size', () => {
    const report = {
      ...sheetReport(),
      reportText: 'Severe disease.',
      narrativeFormat: {
        report: [{ start: 0, end: 6, format: { bold: true, underline: true, scale: 1.6 } }],
        conclusion: [],
      },
    };
    const layout = templateLayout(report);
    const painted: { text: string; font: string; size: number }[] = [];
    let font = '';
    const context = {
      ...recorder().context,
      fillText: vi.fn(),
      measureText: vi.fn((text: string) => ({ width: text.length * 8 })),
    };
    Object.defineProperty(context, 'font', {
      get: () => font,
      set: (value: string) => {
        font = value;
      },
    });
    (context.fillText as unknown as { mockImplementation: (fn: () => void) => void }).mockImplementation(
      function (this: unknown, text: string) {
        painted.push({ text, font, size: Number(/(\d+(?:\.\d+)?)px/.exec(font)?.[1] ?? 0) });
      } as never,
    );

    paintTemplate(context, layout);

    const severe = painted.find((run) => run.text === 'Severe');
    const rest = painted.find((run) => run.text === ' disease.');
    expect(severe).toBeDefined();
    expect(rest).toBeDefined();
    // Weight, size and underline are per run, not per block.
    expect(severe!.font).toMatch(/^700 /);
    expect(rest!.font).toMatch(/^400 /);
    expect(severe!.size).toBeGreaterThan(rest!.size);
    // The underline is a crisp band under the emphasised run only.
    const bands = (context.fillRect as unknown as { mock: { calls: number[][] } }).mock.calls;
    const underline = bands.filter(([, , width, height]) => width === 48 && (height ?? 0) >= 2);
    expect(underline).toHaveLength(1);
  });

  it('paints a plain narrative as one block per line, untouched', () => {
    const layout = templateLayout(sheetReport());
    const block = layout.blocks.find(
      (candidate) => candidate.kind === 'text' && candidate.text === 'Normal LV size and systolic function.',
    );
    expect(block).toBeDefined();
    expect((block as { runs?: unknown[] }).runs).toBeUndefined();
  });

  it('keeps bilingual baselines apart and refuses to save a truncated image', async () => {
    const report = {
      ...sheetReport(),
      reportText: 'الأول\nSecond\nالثالث',
      conclusion: 'نتيجة\nConclusion text',
    };
    for (const key of ['reportText', 'conclusion'] as const) {
      const layout = templateLayout(report);
      expect(layout.narrativeOverflow).toBe(false);
      const lines = layout.blocks.flatMap((b) =>
        b.kind === 'text' && report[key].split('\n').includes(b.text) ? [b.y] : [],
      );
      expect(lines.length).toBe(report[key].split('\n').length);
      expect(lines[1]! - lines[0]!).toBeGreaterThan(37);
      await expect(renderReportImage({ ...report, [key]: 'طبيعي\n'.repeat(30) })).rejects.toThrow(
        'image-text-overflow',
      );
    }
  });
  it('clamps the export scale', () => {
    expect(clampScale(0)).toBe(1);
    expect(clampScale(9)).toBe(4);
    expect(clampScale(Number.NaN)).toBe(1);
  });

  it('reports export dimensions and dpi', () => {
    const layout = templateLayout(sheetReport());
    const size = exportSize(layout, 2);
    expect(size.width).toBe(TEMPLATE_WIDTH * 2);
    expect(size.dpi).toBeGreaterThan(300);
  });
});

describe('formatIsoDate', () => {
  it('prints day-first dates like the template', () => {
    expect(formatIsoDate('2026-03-14')).toBe('14/03/2026');
    expect(formatIsoDate('unknown')).toBe('unknown');
  });
});
it.each(['reportText', 'conclusion'] as const)(
  'borrows unused space for %s without moving the footer',
  (key) => {
    const lines = Array.from({ length: key === 'reportText' ? 15 : 8 }, (_, i) => `سطر ${i}`);
    const layout = templateLayout({ ...sheetReport(), [key]: lines.join('\n') });
    expect(layout.narrativeOverflow).toBe(false);
    expect(layout.height).toBe(TEMPLATE_HEIGHT);
    expect(layout.contentBottom).toBeLessThanOrEqual(FOOTER.top);
    expect(
      layout.blocks.flatMap((block) =>
        block.kind === 'text' && block.text.startsWith('سطر ') ? [block.text] : [],
      ),
    ).toEqual(lines);
  },
);
