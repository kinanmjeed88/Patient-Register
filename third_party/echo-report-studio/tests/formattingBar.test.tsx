import { describe, expect, it, vi } from 'vitest';
import { act, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { useState } from 'react';
import { EditableSheet } from '@/ui/components/EditableSheet';
import { setSelectionOffsets } from '@/ui/richTextDom';
import { createEmptyReport, withFilterFindings, type EchoReport } from '@/core/report';
import { narrativeRichText, setNarrativeRichText, type NarrativeKey } from '@/core/narrative';
import { NARRATIVE_BOXES } from '@/core/template/geometry';
import type { RichText } from '@/core/richText';

/**
 * Regression guards for the editing bar of the report and the conclusion.
 *
 * The bar used to vanish between two presses: it was rendered by the box it
 * belonged to and taken down again by every focus flicker — a press on one of
 * its own buttons was enough. The clinician selected a word, pressed «bold»,
 * and the bar was gone, so the next press (enlarge, shrink) hit nothing.
 *
 * The bar now belongs to the sheet: ONE bar for both boxes, opened by the box
 * being edited and closed only by ✕ or by really leaving both boxes. These
 * tests hold that promise down, press by press.
 */

const BOXES = { report: NARRATIVE_BOXES.report.height, conclusion: NARRATIVE_BOXES.conclusion.height };

/** A sheet whose two narrative boxes really edit the report, as in the app. */
function Harness({ initial }: { readonly initial: EchoReport }): JSX.Element {
  const [report, setReport] = useState(initial);
  const onNarrativeChange = (key: NarrativeKey, next: RichText): void => {
    setReport((current) => setNarrativeRichText(current, key, next));
  };
  return (
    <EditableSheet
      report={report}
      language="en"
      boxHeights={BOXES}
      onBoxHeightsChange={vi.fn()}
      onPatientChange={vi.fn()}
      onFindingChange={vi.fn()}
      onNarrativeChange={onNarrativeChange}
    />
  );
}

function mount(reportText = 'Severe mitral regurgitation', conclusion = 'Normal lv size') {
  const report = {
    ...withFilterFindings(createEmptyReport(new Date('2026-03-14T00:00:00Z')), 'adult-general'),
    reportText,
    conclusion,
  };
  render(<Harness initial={report} />);
  return {
    reportBox: screen.getByLabelText('Report') as HTMLElement,
    conclusionBox: screen.getByLabelText('Conclusion') as HTMLElement,
  };
}

/** Gives a box the keyboard focus the way the browser does. */
function focusBox(editor: HTMLElement): void {
  act(() => {
    editor.focus();
  });
}

/**
 * Takes the keyboard focus away the way a click elsewhere on the page does.
 *
 * Returns the spy that makes the browser report «this window still has the
 * focus», which is the case a click inside the same window really is (jsdom
 * reports the opposite the moment nothing is focused).
 */
function blurBox(editor: HTMLElement): ReturnType<typeof vi.spyOn> {
  const hasFocus = vi.spyOn(document, 'hasFocus').mockReturnValue(true);
  act(() => {
    editor.blur();
  });
  return hasFocus;
}

/** Selects `[start, end)` of the box, the way a mouse drag would. */
function select(box: HTMLElement, start: number, end: number): void {
  act(() => {
    setSelectionOffsets(box, start, end);
    document.dispatchEvent(new Event('selectionchange'));
  });
}

const toolbars = (): HTMLElement[] => screen.queryAllByRole('toolbar');
const button = (name: string): HTMLElement => screen.getByRole('button', { name });

/** The live report text and its formatting, straight out of the rendered DOM. */
function textOf(box: HTMLElement): string {
  return box.textContent ?? '';
}

function boldText(box: HTMLElement): string {
  return [...box.querySelectorAll('span')]
    .filter((span) => span.style.fontWeight === '700')
    .map((span) => span.textContent)
    .join('');
}

describe('the editing bar of the report and the conclusion', () => {
  it('opens one single bar when the report is being edited', () => {
    const { reportBox } = mount();
    expect(toolbars()).toHaveLength(0);

    focusBox(reportBox);
    expect(toolbars()).toHaveLength(1);
  });

  it('keeps the same bar on screen through bold, enlarge and shrink in a row', () => {
    const { reportBox } = mount();
    focusBox(reportBox);
    select(reportBox, 0, 6);
    const bar = toolbars()[0]!;

    // Press after press on the bar itself — the exact gesture that used to make
    // the bar disappear between every press.
    fireEvent.mouseDown(button('Bold (Ctrl+B)'));
    fireEvent.click(button('Bold (Ctrl+B)'));
    expect(toolbars()).toHaveLength(1);
    expect(toolbars()[0]).toBe(bar);

    fireEvent.mouseDown(button('Enlarge selected text'));
    fireEvent.click(button('Enlarge selected text'));
    expect(toolbars()).toHaveLength(1);
    expect(toolbars()[0]).toBe(bar);

    fireEvent.mouseDown(button('Shrink selected text'));
    fireEvent.click(button('Shrink selected text'));
    expect(toolbars()).toHaveLength(1);
    expect(toolbars()[0]).toBe(bar);

    // …and every press really acted on the selected words only.
    expect(boldText(reportBox)).toBe('Severe');
    expect(textOf(reportBox)).toBe('Severe mitral regurgitation');
  });

  it('formats the selected words and leaves the rest of the sentence alone', () => {
    const { reportBox } = mount();
    focusBox(reportBox);
    select(reportBox, 7, 13);

    fireEvent.click(button('Bold (Ctrl+B)'));

    expect(boldText(reportBox)).toBe('mitral');
    expect(textOf(reportBox)).toBe('Severe mitral regurgitation');
  });

  it('does the same for the conclusion box', () => {
    const { conclusionBox } = mount();
    focusBox(conclusionBox);
    select(conclusionBox, 0, 6);
    const bar = toolbars()[0]!;

    fireEvent.click(button('Bold (Ctrl+B)'));
    fireEvent.click(button('Enlarge selected text'));
    fireEvent.click(button('Shrink selected text'));

    expect(toolbars()).toHaveLength(1);
    expect(toolbars()[0]).toBe(bar);
    expect(boldText(conclusionBox)).toBe('Normal');
    expect(textOf(conclusionBox)).toBe('Normal lv size');
  });

  it('moves the one bar from the report to the conclusion without a second bar', () => {
    const { reportBox, conclusionBox } = mount();
    focusBox(reportBox);
    expect(toolbars()).toHaveLength(1);

    // The clinician clicks into the other box: still exactly one bar.
    focusBox(conclusionBox);
    expect(toolbars()).toHaveLength(1);

    // …and it now formats the conclusion, not the report.
    select(conclusionBox, 0, 6);
    fireEvent.click(button('Bold (Ctrl+B)'));
    expect(boldText(conclusionBox)).toBe('Normal');
    expect(boldText(reportBox)).toBe('');
  });

  it('closes when the clinician presses the ✕ of the bar', () => {
    const { reportBox } = mount();
    focusBox(reportBox);
    expect(toolbars()).toHaveLength(1);

    fireEvent.click(button('Hide the editing bar'));

    expect(toolbars()).toHaveLength(0);
  });

  it('closes when the keyboard focus really leaves both boxes', async () => {
    const { reportBox, conclusionBox } = mount();
    focusBox(reportBox);
    focusBox(conclusionBox);
    expect(toolbars()).toHaveLength(1);

    const hasFocus = blurBox(conclusionBox);
    try {
      await waitFor(() => expect(toolbars()).toHaveLength(0));
    } finally {
      hasFocus.mockRestore();
    }
  });

  it('reopens the bar for the box that is focused again', () => {
    const { reportBox } = mount();
    focusBox(reportBox);
    fireEvent.click(button('Hide the editing bar'));
    expect(toolbars()).toHaveLength(0);

    focusBox(reportBox);

    expect(toolbars()).toHaveLength(1);
  });

  it('survives a press that blurs the box for an instant', async () => {
    const { reportBox } = mount();
    focusBox(reportBox);
    select(reportBox, 0, 6);
    const bar = toolbars()[0]!;

    // Some engines blur the box while they run an editing command and give it
    // back within the same instant. The bar must not be rebuilt because of it.
    const hasFocus = vi.spyOn(document, 'hasFocus').mockReturnValue(true);
    try {
      act(() => {
        reportBox.blur();
      });
      act(() => {
        reportBox.focus();
      });
      await act(async () => {
        await new Promise((resolve) => setTimeout(resolve, 200));
      });

      expect(toolbars()).toHaveLength(1);
      expect(toolbars()[0]).toBe(bar);
    } finally {
      hasFocus.mockRestore();
    }
  });

  it('never renders a second bar inside the box being edited', () => {
    const { reportBox, conclusionBox } = mount();
    focusBox(reportBox);
    focusBox(conclusionBox);

    expect(reportBox.querySelectorAll('.format-toolbar')).toHaveLength(0);
    expect(conclusionBox.querySelectorAll('.format-toolbar')).toHaveLength(0);
    expect(document.querySelectorAll('.format-toolbar')).toHaveLength(1);
  });
});

describe('the narrative model behind the bar', () => {
  it('keeps the formatting of one box out of the other', () => {
    let report = withFilterFindings(createEmptyReport(new Date('2026-03-14T00:00:00Z')), 'adult-general');
    report = { ...report, reportText: 'Severe mitral regurgitation', conclusion: 'Normal lv size' };
    const bolded = setNarrativeRichText(report, 'report', {
      text: 'Severe mitral regurgitation',
      spans: [{ start: 0, end: 6, format: { bold: true, underline: false, scale: 1 } }],
    });

    expect(narrativeRichText(bolded, 'report').spans).toHaveLength(1);
    expect(narrativeRichText(bolded, 'conclusion').spans).toHaveLength(0);
  });
});
