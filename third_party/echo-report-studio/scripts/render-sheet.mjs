#!/usr/bin/env node
/**
 * Renders the report sheet to PNG without a browser, for design review.
 *
 * The app paints the same layout through `paintTemplate`, so this script is the
 * fastest way to diff a change against `assets/reference/template.png`.
 *
 * Usage: npm run sheet:render [-- --out=/tmp/verify] [-- --scale=2]
 */
import { mkdir, writeFile } from 'node:fs/promises';
import { createCanvas } from '@napi-rs/canvas';
import { templateLayout } from '@/core/template/layout';
import { paintTemplate } from '@/core/template/paint';
import { createEmptyReport, withFilterFindings } from '@/core/report';

const args = new Map(
  process.argv
    .slice(2)
    .filter((arg) => arg.startsWith('--'))
    .map((arg) => {
      const [key, value = ''] = arg.replace(/^--/, '').split('=');
      return [key, value];
    }),
);

const outDir = args.get('out') || '/tmp/sheet';
const scale = Number(args.get('scale') || 1);

const blank = withFilterFindings(createEmptyReport(new Date('2026-03-14T00:00:00Z')), 'adult-general');

// One plausible capture per printed parameter, keyed by the same list the
// template uses so the review PNG can never drift away from the sheet.
const sampleValues = {
  lvef: '58',
  lvedd: '50',
  ivsd: '9',
  'la-diameter': '38',
  pasp: '28',
  tapse: '20',
  'aortic-annulus': '22',
  'ascending-aorta': '32',
};

const filled = {
  ...blank,
  patient: {
    name: 'Ahmed Ali Hussein',
    age: '54',
    referredBy: 'Dr. M. Kareem',
    studyDate: '2026-03-14',
    fileNumber: '',
  },
  findings: blank.findings.map((finding) => ({
    ...finding,
    value: sampleValues[finding.fieldId] ?? '',
  })),
  reportText:
    'Left ventricle is normal in size with preserved systolic function (LVEF 58%).\n' +
    'No regional wall motion abnormality is detected.\n' +
    'Valves are structurally normal with trivial mitral regurgitation.',
  conclusion: 'Normal resting transthoracic echocardiogram.',
  // Shows the formatting toolbar's output in the review PNG: the measure is
  // emphasised, the closing note is enlarged.
  narrativeFormat: {
    report: [
      { start: 44, end: 52, format: { bold: true, underline: true, scale: 1 } },
      { start: 0, end: 13, format: { bold: true, underline: false, scale: 1.3 } },
    ],
    conclusion: [{ start: 0, end: 6, format: { bold: false, underline: false, scale: 1.6 } }],
  },
};

const SHEETS = [
  ['blank', blank, {}],
  ['filled', filled, {}],
  ['stretched', filled, { boxHeights: { report: 900, conclusion: 300 } }],
];

await mkdir(outDir, { recursive: true });

for (const [name, report, options] of SHEETS) {
  const layout = templateLayout(report, options);
  const canvas = createCanvas(Math.round(layout.width * scale), Math.round(layout.height * scale));
  paintTemplate(canvas.getContext('2d'), layout, { scale });
  const file = `${outDir}/${name}.png`;
  await writeFile(file, canvas.toBuffer('image/png'));
  console.log(`${file}  ${canvas.width}×${canvas.height}`);
}
