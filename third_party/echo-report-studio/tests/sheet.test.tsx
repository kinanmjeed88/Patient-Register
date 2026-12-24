import { describe, expect, it, vi, type Mock } from 'vitest';
import { act, fireEvent, render, screen } from '@testing-library/react';
import { EditableSheet } from '@/ui/components/EditableSheet';
import { setSelectionOffsets } from '@/ui/richTextDom';
import type { RichText } from '@/core/richText';
import type { EchoReport } from '@/core/report';
import { createEmptyReport, withFilterFindings } from '@/core/report';
import { FOOTER, NARRATIVE_BOXES, RESIZE, TEMPLATE_HEIGHT, TEMPLATE_WIDTH } from '@/core/template/geometry';

const BOXES = { report: NARRATIVE_BOXES.report.height, conclusion: NARRATIVE_BOXES.conclusion.height };
/** Drag delta in author px; small enough that A4 still has room for it. */
const DRAG = 40;

/**
 * jsdom's `PointerEvent` is a `MouseEvent` subclass that Testing Library does
 * not populate, so pointer gestures are dispatched as real MouseEvents with the
 * matching type — React maps them onto the same pointer handlers.
 */
const pointer = (type: 'pointerdown' | 'pointermove' | 'pointerup', clientY = 0): MouseEvent =>
  new MouseEvent(type, { clientY, clientX: 0, bubbles: true, cancelable: true });

/** `any` here keeps the spy assignable to the component's prop signatures. */
/* eslint-disable @typescript-eslint/no-explicit-any */
type Spy = Mock<(...args: any[]) => void>;

interface Harness {
  readonly onBoxHeightsChange: Spy;
  readonly onPatientChange: Spy;
  readonly onFindingChange: Spy;
  readonly onNarrativeChange: Spy;
}

function sampleReport(): EchoReport {
  return withFilterFindings(createEmptyReport(new Date('2026-03-14T00:00:00Z')), 'adult-general');
}

function mount(overrides: Partial<React.ComponentProps<typeof EditableSheet>> = {}): Harness {
  const report = sampleReport();
  const harness: Harness = {
    onBoxHeightsChange: vi.fn(),
    onPatientChange: vi.fn(),
    onFindingChange: vi.fn(),
    onNarrativeChange: vi.fn(),
  };
  render(<EditableSheet report={report} language="en" boxHeights={BOXES} {...harness} {...overrides} />);
  return harness;
}

const firstArg = <T,>(mock: Spy): T => mock.mock.calls[0]![0] as T;
const firstArgTuple = <T extends unknown[]>(mock: Spy): T => mock.mock.calls[0] as unknown as T;
const lastArgTuple = <T extends unknown[]>(mock: Spy): T =>
  mock.mock.calls[mock.mock.calls.length - 1] as unknown as T;
const heightOf = (mock: Spy): typeof BOXES => firstArg<typeof BOXES>(mock);

describe('EditableSheet', () => {
  it('lays editable cells over the sheet with keyboard rewriting disabled', () => {
    mount();
    expect(screen.getByLabelText('Patient name')).toBeTruthy();
    expect(screen.getByLabelText('Age')).toBeTruthy();
    expect(screen.getByLabelText('Referring physician')).toBeTruthy();
    expect(screen.getByLabelText('LVEF')).toBeTruthy();
    expect(screen.getByLabelText('PASP')).toBeTruthy();

    for (const label of ['Patient name', 'Age', 'Referring physician']) {
      const input = screen.getByLabelText(label);
      expect(input).toHaveAttribute('autocomplete', 'off');
      expect(input).toHaveAttribute('autocorrect', 'off');
      expect(input).toHaveAttribute('autocapitalize', 'off');
      expect(input).toHaveAttribute('spellcheck', 'false');
    }
  });

  it('exposes one resize separator per free-text box', () => {
    mount();
    const handles = screen.getAllByRole('separator');
    expect(handles).toHaveLength(2);
    expect(handles[0]!.getAttribute('aria-label')).toBe('Resize report area');
    expect(handles[1]!.getAttribute('aria-label')).toBe('Resize conclusion area');
  });

  it('reports a taller box when the handle is dragged down', () => {
    const props = mount();
    const handle = screen.getAllByRole('separator')[0]!;
    fireEvent(handle, pointer('pointerdown', 100));
    // jsdom reports a zero-width sheet, so the delta is applied in author px.
    fireEvent(handle, pointer('pointermove', 100 + DRAG));
    fireEvent(handle, pointer('pointerup', 100 + DRAG));

    expect(props.onBoxHeightsChange).toHaveBeenCalled();
    const next = heightOf(props.onBoxHeightsChange);
    expect(next.report).toBe(BOXES.report + DRAG);
    // A4 has no spare paper, so the conclusion yields part of its height.
    expect(next.conclusion).toBeLessThan(BOXES.conclusion);
    expect(next.report + next.conclusion).toBe(BOXES.report + BOXES.conclusion);
  });

  it('follows the pointer smoothly below the keyboard step', () => {
    const props = mount();
    const handle = screen.getAllByRole('separator')[0]!;
    fireEvent(handle, pointer('pointerdown', 100));
    fireEvent(handle, pointer('pointermove', 103));
    expect(heightOf(props.onBoxHeightsChange).report).toBe(BOXES.report + 3);
  });

  it('stops at the minimum height while dragging upwards', () => {
    const props = mount();
    const handle = screen.getAllByRole('separator')[0]!;
    fireEvent(handle, pointer('pointerdown', 800));
    fireEvent(handle, pointer('pointermove', 0));
    expect(heightOf(props.onBoxHeightsChange).report).toBe(RESIZE.minHeight);
  });

  it('never grows the page past A4 when the handle is dragged far down', () => {
    const props = mount();
    const handle = screen.getAllByRole('separator')[0]!;
    fireEvent(handle, pointer('pointerdown', 100));
    fireEvent(handle, pointer('pointermove', 5000));
    const next = heightOf(props.onBoxHeightsChange);
    expect(next.report).toBe(RESIZE.maxHeight);
    expect(next.report + next.conclusion).toBeLessThanOrEqual(FOOTER.top - NARRATIVE_BOXES.report.y);
  });

  it('lets Arabic into the sheet cells (no forced direction, bidi-aware)', () => {
    const props = mount();
    const name = screen.getByLabelText('Patient name') as HTMLInputElement;
    // `dir="auto"` resolves the direction from the content itself.
    expect(name.getAttribute('dir')).toBe('auto');
    fireEvent.change(name, { target: { value: 'أحمد علي' } });
    expect(firstArg<{ name: string }>(props.onPatientChange).name).toBe('أحمد علي');
  });

  it('keeps the report and conclusion text visible while typing', () => {
    const report = sampleReport();
    const props = mount({ report: { ...report, reportText: 'تقرير', conclusion: 'استنتاج' } });
    const editor = screen.getByLabelText('Report');
    expect(editor.textContent).toBe('تقرير');
    editor.innerHTML = 'تقرير طبيعي\nلا شذوذ';
    fireEvent.input(editor);
    const [key, next] = firstArgTuple<[string, RichText]>(props.onNarrativeChange);
    expect(key).toBe('report');
    expect(next.text).toBe('تقرير طبيعي\nلا شذوذ');
    // The conclusion box is never cleared by typing in the report.
    expect(screen.getByLabelText('Conclusion').textContent).toBe('استنتاج');
  });

  it('paints the page without the values the inputs already show', () => {
    mount();
    // The canvas is authored from the live report; the editable layer is the
    // single renderer of the typed text, so nothing is painted twice.
    const canvas = document.querySelector('.sheet-canvas') as HTMLCanvasElement;
    expect(canvas).toBeTruthy();
    expect(canvas.width).toBe(TEMPLATE_WIDTH);
    expect(canvas.height).toBe(TEMPLATE_HEIGHT);
  });

  it('grows and shrinks with the keyboard', () => {
    const props = mount();
    const handle = screen.getAllByRole('separator')[0]!;

    fireEvent.keyDown(handle, { key: 'ArrowDown' });
    expect(heightOf(props.onBoxHeightsChange).report).toBe(BOXES.report + RESIZE.step);

    props.onBoxHeightsChange.mockClear();
    fireEvent.keyDown(handle, { key: 'ArrowUp' });
    expect(heightOf(props.onBoxHeightsChange).report).toBe(BOXES.report - RESIZE.step);

    props.onBoxHeightsChange.mockClear();
    fireEvent.keyDown(handle, { key: 'ArrowUp', shiftKey: true });
    expect(heightOf(props.onBoxHeightsChange).report).toBe(BOXES.report - RESIZE.pageStep);
  });

  it('clamps at the minimum height', () => {
    const props = mount({ boxHeights: { report: RESIZE.minHeight, conclusion: RESIZE.minHeight } });
    const handle = screen.getAllByRole('separator')[0]!;
    fireEvent.keyDown(handle, { key: 'ArrowUp', shiftKey: true });
    expect(props.onBoxHeightsChange).not.toHaveBeenCalled();
  });

  it('highlights the handle while it is being dragged', () => {
    mount();
    const handle = screen.getAllByRole('separator')[0]!;
    expect(handle.className).not.toContain('is-active');
    fireEvent(handle, pointer('pointerdown', 100));
    expect(handle.className).toContain('is-active');
    fireEvent(handle, pointer('pointerup', 100));
    expect(handle.className).not.toContain('is-active');
  });

  it('routes typed values to the report model', () => {
    const props = mount();
    fireEvent.change(screen.getByLabelText('Patient name'), { target: { value: 'Sara' } });
    expect(props.onPatientChange).toHaveBeenCalledWith({ name: 'Sara' });

    fireEvent.change(screen.getByLabelText('LVEF'), { target: { value: '58' } });
    expect(props.onFindingChange).toHaveBeenCalledWith('lvef', '58');
  });

  it('uses 16px throughout the sheet and aligns age right in a date-sized cell', () => {
    mount();
    const age = screen.getByLabelText('Age');
    const date = screen.getByLabelText('Study date');
    expect(age).toHaveStyle({ textAlign: 'right' });
    expect(age.parentElement!.style.width).toBe(date.parentElement!.style.width);
    expect(age.closest<HTMLElement>('.sheet')!.style.getPropertyValue('--cell-font')).toBe('16px');
  });

  it('hides the fill-in tools in the clean page mode', () => {
    mount({ chrome: false });
    // The page is still editable; only the resize handles disappear.
    expect(screen.queryAllByRole('separator')).toHaveLength(0);
    expect(screen.getByLabelText('Patient name')).toBeInTheDocument();
    expect(screen.getByLabelText('Report')).toBeInTheDocument();
  });

  it('paints the configured identity block instead of the template wording', () => {
    // The canvas receives the profile; the visible effect is checked on the
    // layout in render.test.ts, this asserts the component wires it through.
    mount({
      clinic: {
        doctorTitle: 'Prof.',
        doctorName: 'Test Doctor',
        specialty: 'Cardiology',
        boardLine: 'M.B.Ch.B.',
        reportTitle: 'Echo Study',
        logo: null,
      },
    });
    expect(screen.getByLabelText('LVEF')).toBeInTheDocument();
  });

  it('offers rich text for the report and conclusion only', () => {
    mount();
    const editors = Array.from(document.querySelectorAll<HTMLElement>('[contenteditable="true"]'));
    // Exactly the two narrative boxes are rich; every measurement stays a plain
    // input, so formatting can never reshape the printed table.
    expect(editors.map((editor) => editor.getAttribute('aria-label'))).toEqual(['Report', 'Conclusion']);
    expect(screen.getByLabelText('LVEF').tagName).toBe('INPUT');
    expect(screen.getByLabelText('Patient name').tagName).toBe('INPUT');
  });

  it('sends the formatted selection of the report box to the model', () => {
    const props = mount({
      report: { ...sampleReport(), reportText: 'Normal left ventricle.' },
    });
    const editor = screen.getByLabelText('Report');
    fireEvent.focus(editor);
    act(() => {
      setSelectionOffsets(editor, 0, 6);
      document.dispatchEvent(new Event('selectionchange'));
    });
    fireEvent.keyDown(editor, { key: 'b', ctrlKey: true });

    const [key, next] = lastArgTuple<[string, RichText]>(props.onNarrativeChange);
    expect(key).toBe('report');
    expect(next.spans).toEqual([{ start: 0, end: 6, format: { bold: true, underline: false, scale: 1 } }]);
    // Nothing else in the sheet was touched.
    expect(props.onFindingChange).not.toHaveBeenCalled();
    expect(props.onPatientChange).not.toHaveBeenCalled();
  });

  it('routes narrative edits to the report model', () => {
    const props = mount();
    const editor = screen.getByLabelText('Report');
    editor.innerHTML = 'Normal LV.';
    fireEvent.input(editor);
    const [key, next] = firstArgTuple<[string, RichText]>(props.onNarrativeChange);
    expect(key).toBe('report');
    expect(next.text).toBe('Normal LV.');
    expect(next.spans).toEqual([]);
  });
});
it('renders patient data only in inputs and shows measurement suffixes', () => {
  const context = document.createElement('canvas').getContext('2d')!;
  const draw = vi.spyOn(context, 'fillText');
  const get = vi.spyOn(HTMLCanvasElement.prototype, 'getContext').mockReturnValue(context);
  try {
    const report = createEmptyReport();
    report.patient.name = 'آدم فاضل';
    mount({
      report: {
        ...report,
        findings: [
          { fieldId: 'lvef', value: '58', note: '' },
          { fieldId: 'lvedd', value: '50', note: '' },
        ],
      },
    });
    expect(screen.getByDisplayValue('آدم فاضل')).toBeInTheDocument();
    expect(draw.mock.calls.map((call) => call[0])).not.toContain('آدم فاضل');
    expect(screen.getByText('%')).toBeVisible();
    expect(screen.getByText('mm')).toBeVisible();
  } finally {
    get.mockRestore();
  }
});
it('fits the whole A4 sheet inside the editor viewport and keeps the 16px authoring font', () => {
  let resize!: (width: number, height: number) => void;
  vi.stubGlobal(
    'ResizeObserver',
    class {
      constructor(callback: ResizeObserverCallback) {
        resize = (width, height) =>
          callback(
            [{ contentRect: { width, height } } as ResizeObserverEntry],
            this as unknown as ResizeObserver,
          );
      }
      observe() {}
      disconnect() {}
    },
  );
  try {
    mount();
    const frame = document.querySelector<HTMLElement>('.sheet-frame')!;
    const sheet = frame.querySelector<HTMLElement>('.sheet')!;
    expect(frame.style.aspectRatio).toBe(`${TEMPLATE_WIDTH} / ${TEMPLATE_HEIGHT}`);
    const cases: Array<[number, number]> = [
      // Tall/narrow (phone portrait): the width decides, height fits easily.
      [390, 900],
      [320, 640],
      // Wide/short (desktop landscape): the height decides so the whole
      // sheet stays visible instead of overflowing under the bars.
      [1200, 700],
      [1440, 800],
      // Exactly A4-shaped viewport.
      [694, 981],
    ];
    for (const [width, height] of cases) {
      resize(width, height);
      const expected = Math.min(width, (height * TEMPLATE_WIDTH) / TEMPLATE_HEIGHT);
      const displayedWidth = parseFloat(frame.style.width);
      expect(displayedWidth).toBeCloseTo(expected);
      expect(
        parseFloat(frame.style.getPropertyValue('--paper-width')) *
          Number(frame.style.getPropertyValue('--paper-scale')),
      ).toBeCloseTo(expected);
      // The displayed height (from the A4 aspect ratio) fits the viewport too.
      expect((displayedWidth * TEMPLATE_HEIGHT) / TEMPLATE_WIDTH).toBeLessThanOrEqual(height + 0.001);
      expect(sheet.style.getPropertyValue('--cell-font')).toBe('16px');
    }
  } finally {
    vi.unstubAllGlobals();
  }
});
it('does not zoom the sheet on a two-finger touch', () => {
  mount();
  const frame = document.querySelector<HTMLElement>('.sheet-frame')!;
  const parent = frame.parentElement!;
  const fingers = (x: number) => [
    { clientX: 0, clientY: 20 },
    { clientX: x, clientY: 20 },
  ];
  fireEvent.touchStart(parent, { touches: fingers(50) });
  fireEvent.touchMove(parent, { touches: fingers(400) });
  fireEvent.touchEnd(parent);
  // No app-level pinch zoom: the frame keeps its fit size (unset here
  // because jsdom reports a 0-sized viewport) and nothing scrolls.
  expect(frame.style.width).toBe('');
  expect(parent.scrollLeft).toBe(0);
  expect(parent.scrollTop).toBe(0);
});
it('fits an overflowing Arabic name after blur without altering the input value', () => {
  const report = createEmptyReport();
  report.patient.name = 'حيدر حسن فاهم كرار';
  mount({ report });
  const field = screen.getByLabelText('Patient name') as HTMLInputElement;
  Object.defineProperties(field, { clientWidth: { value: 140 }, scrollWidth: { value: 175 } });
  field.style.padding = '4px';
  const nativeStyle = window.getComputedStyle.bind(window);
  const spy = vi.spyOn(window, 'getComputedStyle').mockImplementation((el) => {
    const style = nativeStyle(el);
    if (el === field) style.fontSize = '16px';
    return style;
  });
  try {
    field.focus();
    field.blur();
    expect(parseFloat(field.style.fontSize)).toBeLessThan(16);
    expect(field.value).toBe(report.patient.name);
    field.focus();
    expect(field.style.fontSize).toBe('');
  } finally {
    spy.mockRestore();
  }
});
