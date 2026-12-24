import { describe, expect, it, vi } from 'vitest';
import { act, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { FormatToolbar, RichTextEditor } from '@/ui/components/RichTextEditor';
import {
  escapeHtml,
  readRichText,
  richTextToHtml,
  selectionOffsets,
  setSelectionOffsets,
} from '@/ui/richTextDom';
import { PLAIN_FORMAT, richTextOf, type RichText } from '@/core/richText';

/**
 * Gives the box the keyboard focus the way the browser does.
 *
 * `fireEvent.focus` only fires the event; it does not move `document.activeElement`,
 * and the editor deliberately listens to `selectionchange` only while it really
 * holds the focus — so the tests that type use the real thing.
 */
function focusBox(editor: HTMLElement): void {
  act(() => {
    editor.focus();
  });
}

/** Selects `[start, end)` of the editor's text, the way a mouse drag would. */
function select(root: HTMLElement, start: number, end: number): void {
  act(() => {
    setSelectionOffsets(root, start, end);
    document.dispatchEvent(new Event('selectionchange'));
  });
}

function renderEditor(value: RichText) {
  const onChange = vi.fn();
  const view = render(
    <RichTextEditor
      value={value}
      language="en"
      placeholder="Report findings"
      ariaLabel="Report"
      onChange={onChange}
    />,
  );
  const editor = screen.getByLabelText('Report');
  return { ...view, editor, onChange };
}

function lastRich(onChange: ReturnType<typeof vi.fn>): RichText {
  const calls = onChange.mock.calls;
  return calls[calls.length - 1]![0] as RichText;
}

describe('rich text editor', () => {
  it('renders the model as styled text and reads it back unchanged', () => {
    const value = richTextOf('Severe mitral regurgitation', [
      { start: 0, end: 6, format: { bold: true, underline: true, scale: 1.3 } },
    ]);
    const { editor } = renderEditor(value);
    expect(editor.textContent).toBe('Severe mitral regurgitation');
    expect(editor.querySelector('span')?.style.fontWeight).toBe('700');

    expect(readRichText(editor)).toEqual(value);
  });

  it('formats only the selected characters when a toolbar button is pressed', () => {
    const { editor, onChange } = renderEditor(richTextOf('Severe mitral regurgitation'));
    fireEvent.focus(editor);
    select(editor, 7, 13);

    fireEvent.click(screen.getByRole('button', { name: 'Bold (Ctrl+B)' }));

    const next = lastRich(onChange);
    expect(next.text).toBe('Severe mitral regurgitation');
    expect(next.spans).toEqual([{ start: 7, end: 13, format: { bold: true, underline: false, scale: 1 } }]);
    // The box itself shows the emphasis, and nothing before the selection does.
    expect(editor.querySelectorAll('span')).toHaveLength(1);
    expect(editor.querySelector('span')?.textContent).toBe('mitral');
  });

  it('enlarges and underlines the same selection independently', () => {
    const { editor, onChange } = renderEditor(richTextOf('Severe mitral regurgitation'));
    fireEvent.focus(editor);
    select(editor, 7, 13);

    fireEvent.click(screen.getByRole('button', { name: 'Enlarge selected text' }));
    expect(lastRich(onChange).spans[0]!.format.scale).toBe(1.3);

    fireEvent.click(screen.getByRole('button', { name: 'Underline (Ctrl+U)' }));
    const spans = lastRich(onChange).spans;
    expect(spans).toHaveLength(1);
    expect(spans[0]!.format).toEqual({ bold: false, underline: true, scale: 1.3 });
  });

  it('unformats the selection again with the clear button', () => {
    const value = richTextOf('Severe mitral regurgitation', [
      { start: 0, end: 6, format: { bold: true, underline: true, scale: 1.6 } },
    ]);
    const { editor, onChange } = renderEditor(value);
    fireEvent.focus(editor);
    select(editor, 0, 6);

    fireEvent.click(screen.getByRole('button', { name: 'Clear formatting' }));
    expect(lastRich(onChange).spans).toEqual([]);
  });

  it('supports the usual keyboard shortcuts', () => {
    const { editor, onChange } = renderEditor(richTextOf('Severe mitral regurgitation'));
    fireEvent.focus(editor);
    select(editor, 0, 6);

    fireEvent.keyDown(editor, { key: 'b', ctrlKey: true });
    expect(lastRich(onChange).spans[0]!.format.bold).toBe(true);

    fireEvent.keyDown(editor, { key: 'u', ctrlKey: true });
    expect(lastRich(onChange).spans[0]!.format.underline).toBe(true);
  });

  it('formats the word under the caret when nothing is selected', () => {
    const { editor, onChange } = renderEditor(richTextOf('Severe mitral regurgitation'));
    fireEvent.focus(editor);
    select(editor, 9, 9);

    fireEvent.keyDown(editor, { key: 'b', metaKey: true });
    expect(lastRich(onChange).spans).toEqual([
      { start: 7, end: 13, format: { bold: true, underline: false, scale: 1 } },
    ]);
  });

  it('reads typed text back without losing the emphasis already in the box', () => {
    const value = richTextOf('Severe', [
      { start: 0, end: 6, format: { bold: true, underline: false, scale: 1 } },
    ]);
    const { editor, onChange } = renderEditor(value);

    // Simulates the browser appending characters at the caret: the styled span
    // stays, the new text is plain.
    editor.append(document.createTextNode(' mitral'));
    fireEvent.input(editor);
    const next = lastRich(onChange);
    expect(next.text).toBe('Severe mitral');
    expect(next.spans).toEqual([{ start: 0, end: 6, format: { bold: true, underline: false, scale: 1 } }]);
  });

  it('accepts external updates without losing them on re-render', () => {
    const { editor, rerender } = renderEditor(richTextOf('First report'));
    const restored = richTextOf('Restored report', [
      { start: 0, end: 8, format: { bold: true, underline: false, scale: 1 } },
    ]);
    rerender(
      <RichTextEditor
        value={restored}
        language="en"
        placeholder="Report findings"
        ariaLabel="Report"
        onChange={vi.fn()}
      />,
    );
    expect(editor.textContent).toBe('Restored report');
    expect(readRichText(editor)).toEqual(restored);
  });

  it('pastes plain text only, never foreign markup', () => {
    const { editor, onChange } = renderEditor(richTextOf('Report'));
    select(editor, 6, 6);
    const clipboardData = {
      getData: vi.fn(() => '<b style="color:red">bold</b>'),
    };
    fireEvent.paste(editor, { clipboardData });
    expect(clipboardData.getData).toHaveBeenCalledWith('text/plain');
    expect(lastRich(onChange).text).toBe('Report<b style="color:red">bold</b>');
    expect(editor.querySelector('b')).toBeNull();
  });

  it('falls back to the paste box when the clipboard cannot be read', async () => {
    const { editor, onChange } = renderEditor(richTextOf('Normal lv size'));
    fireEvent.focus(editor);
    select(editor, 14, 14);

    fireEvent.click(screen.getByRole('button', { name: 'Paste (Ctrl+V)' }));

    // The paste box takes over: the browser's own paste event still works.
    const box = await screen.findByRole('dialog', { name: 'Paste (Ctrl+V)' });
    const area = within(box).getByRole('textbox');
    fireEvent.paste(area, { clipboardData: { getData: () => ' mild mr' } });

    // The text lands at the remembered caret, not wherever focus wandered.
    expect(lastRich(onChange).text).toBe('Normal lv size mild mr');
  });

  it('opens every new line with a capital letter while typing', () => {
    const { editor, onChange } = renderEditor(richTextOf(''));
    fireEvent.focus(editor);
    editor.append(document.createTextNode('normal lv size'));
    fireEvent.input(editor);
    expect(lastRich(onChange).text).toBe('Normal lv size');

    editor.append(document.createTextNode('\nand mild mr'));
    fireEvent.input(editor);
    expect(lastRich(onChange).text).toBe('Normal lv size\nAnd mild mr');
    // Line breaks render as <br>, which round-trip back to '\n'.
    expect(editor.querySelectorAll('br')).toHaveLength(1);
    expect(readRichText(editor).text).toBe('Normal lv size\nAnd mild mr');
  });

  it('moves to a new line with a single Enter', () => {
    const { editor, onChange } = renderEditor(richTextOf('Normal lv size'));
    fireEvent.focus(editor);
    select(editor, 14, 14);

    fireEvent.keyDown(editor, { key: 'Enter' });
    // One press, one line: the break is a real line the caret can sit on.
    expect(lastRich(onChange).text).toBe('Normal lv size\n');
    expect(editor.querySelectorAll('br')).toHaveLength(1);
    expect(readRichText(editor).text).toBe('Normal lv size\n');

    fireEvent.keyDown(editor, { key: 'Enter' });
    expect(lastRich(onChange).text).toBe('Normal lv size\n\n');
    expect(readRichText(editor).text).toBe('Normal lv size\n\n');
  });

  it('offers learned words while a fragment is typed and inserts the chosen one', () => {
    const suggest = vi.fn((prefix: string) =>
      prefix === 'regu'
        ? [
            { word: 'regurgitation', count: 4 },
            { word: 'regurgitant', count: 2 },
          ]
        : [],
    );
    const record = vi.fn();
    const view = render(
      <RichTextEditor
        value={richTextOf('')}
        language="en"
        placeholder="Report findings"
        ariaLabel="Report"
        wordAssist={{ suggest, record }}
        onChange={vi.fn()}
      />,
    );
    const editor = screen.getByLabelText('Report');
    focusBox(editor);
    editor.append(document.createTextNode('mild regu'));
    fireEvent.input(editor);
    select(editor, 9, 9);

    // The bar sits under the editing bar as a list of tappable words.
    const bar = screen.getByRole('listbox', { name: 'Word suggestions' });
    const words = within(bar).getAllByRole('option');
    expect(words.map((option) => option.textContent)).toEqual(['regurgitation', 'regurgitant']);

    fireEvent.click(words[0]!);
    // The suggestion replaces the fragment under the caret and leaves the one
    // space the next word is typed after; the line-start capitalisation has
    // already opened the sentence.
    expect(editor.textContent).toBe('Mild regurgitation ');
    // Learning sees the completed words once — never the half-typed fragment.
    expect(record).toHaveBeenCalledTimes(1);
    expect(record).toHaveBeenCalledWith(['mild', 'regurgitation']);
    view.unmount();
  });

  it('keeps cut, copy, paste and both size steps in the editing bar', () => {
    const { editor } = renderEditor(richTextOf('Severe mitral regurgitation'));
    fireEvent.focus(editor);
    expect(screen.getByRole('button', { name: 'Cut (Ctrl+X)' })).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Copy (Ctrl+C)' })).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Paste (Ctrl+V)' })).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Shrink selected text' })).toBeInTheDocument();
    expect(screen.getByRole('button', { name: 'Enlarge selected text' })).toBeInTheDocument();
    // The dismiss ✕ always keeps its own slot at the end of the bar.
    expect(screen.getByRole('button', { name: 'Hide the editing bar' })).toBeInTheDocument();
  });

  it('shows the formatting toolbar while the box is focused and closes it once the focus has really left', async () => {
    const { editor } = renderEditor(richTextOf('Severe'));
    expect(screen.queryByRole('toolbar')).toBeNull();
    focusBox(editor);
    expect(screen.getByRole('toolbar')).toBeInTheDocument();
    // «The window still has the focus, the clinician clicked somewhere else on
    // the page» — in a real browser `document.hasFocus()` stays true there.
    // (jsdom reports the opposite the moment nothing is focused, so the test
    // says it explicitly instead of pretending the window was left.)
    const hasFocus = vi.spyOn(document, 'hasFocus').mockReturnValue(true);
    try {
      // The box waits a moment before it believes that the focus is gone: a
      // press on one of the bar's own buttons blurs the box for an instant, and
      // deciding at once is what used to make the bar disappear between
      // presses. So the focus is taken away the way the browser does it.
      act(() => {
        editor.blur();
      });
      await waitFor(() => expect(screen.queryByRole('toolbar')).toBeNull());
    } finally {
      hasFocus.mockRestore();
    }
  });

  it('marks the buttons that match the current selection', () => {
    const value = richTextOf('Severe', [
      { start: 0, end: 6, format: { bold: true, underline: false, scale: 1.6 } },
    ]);
    const onAction = vi.fn();
    render(
      <FormatToolbar
        anchor={document.createElement('div')}
        format={value.spans[0]!.format}
        language="en"
        onAction={onAction}
      />,
    );
    expect(screen.getByRole('button', { name: 'Bold (Ctrl+B)' })).toHaveAttribute('aria-pressed', 'true');
    expect(screen.getByRole('button', { name: 'Enlarge selected text' })).toHaveAttribute(
      'aria-pressed',
      'true',
    );
    expect(screen.getByRole('button', { name: 'Underline (Ctrl+U)' })).toHaveAttribute(
      'aria-pressed',
      'false',
    );
  });
});

describe('rich text dom bridge', () => {
  it('escapes markup so a clinical note can never inject html', () => {
    expect(escapeHtml('<script>&"')).toBe('&lt;script&gt;&amp;"');
    const html = richTextToHtml(richTextOf('<b>stenosis</b> & regurgitation'));
    expect(html).toBe('&lt;b&gt;stenosis&lt;/b&gt; &amp; regurgitation');
  });

  it('round-trips every supported style through the editor markup', () => {
    const value = richTextOf('A large underlined word\nand a second line', [
      { start: 2, end: 7, format: { bold: true, underline: false, scale: 1.3 } },
      { start: 8, end: 18, format: { bold: false, underline: true, scale: 1.6 } },
    ]);
    const root = document.createElement('div');
    root.innerHTML = richTextToHtml(value);
    const read = readRichText(root);
    expect(read.text).toBe(value.text);
    expect(read.spans).toEqual(value.spans);
  });

  it('reports no selection for a caret outside the editor', () => {
    const root = document.createElement('div');
    root.innerHTML = 'Report';
    const outside = document.createElement('p');
    outside.textContent = 'elsewhere';
    document.body.append(root, outside);
    const range = document.createRange();
    range.setStart(outside.firstChild!, 2);
    range.collapse(true);
    const selection = window.getSelection()!;
    selection.removeAllRanges();
    selection.addRange(range);
    expect(selectionOffsets(root)).toBeNull();
    root.remove();
    outside.remove();
  });

  it('maps offsets onto the flattened text of nested spans', () => {
    const root = document.createElement('div');
    root.innerHTML = 'Severe <span style="font-weight:700">mitral</span> regurgitation';
    document.body.append(root);
    setSelectionOffsets(root, 7, 13);
    expect(selectionOffsets(root)).toEqual({ start: 7, end: 13 });
    expect(readRichText(root).spans).toEqual([
      { start: 7, end: 13, format: { bold: true, underline: false, scale: 1 } },
    ]);
    root.remove();
  });

  it('treats an empty editor as plain text', () => {
    const root = document.createElement('div');
    expect(readRichText(root)).toEqual(richTextOf(''));
    expect(readRichText(root).spans).toEqual([]);
    expect(PLAIN_FORMAT).toEqual({ bold: false, underline: false, scale: 1 });
  });
});
