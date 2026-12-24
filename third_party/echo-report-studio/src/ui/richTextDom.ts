import {
  PLAIN_FORMAT,
  richTextOf,
  richTextRuns,
  snapScale,
  spansFromFormats,
  type RichText,
  type TextFormat,
} from '@/core/richText';

/**
 * DOM bridge for the on-page rich text editor.
 *
 * The editor is a `contentEditable` element because only a real text layout can
 * show mixed type sizes while the clinician types (a `textarea` has a single
 * font size, so emphasised text would drift away from the caret). This module
 * owns the two directions of that bridge:
 *
 *  - model → DOM: `richTextToHtml` writes spans that the browser renders;
 *  - DOM → model: `readRichText` reads the text and its inline styles back.
 *
 * Everything else in the app keeps working on strings and spans; the DOM never
 * leaks out of the editor.
 */

const ESCAPES: Record<string, string> = { '&': '&amp;', '<': '&lt;', '>': '&gt;' };

export function escapeHtml(value: string): string {
  return value.replace(/[&<>]/g, (char) => ESCAPES[char] ?? char);
}

/** Serialises a rich value to the editor's minimal, style-only markup. */
export function richTextToHtml(rich: RichText): string {
  return richTextRuns(rich)
    .map((run) => {
      const styles: string[] = [];
      if (run.format.bold) styles.push('font-weight:700');
      if (run.format.underline) styles.push('text-decoration:underline');
      if (run.format.scale !== 1) styles.push(`font-size:${Math.round(run.format.scale * 100)}%`);
      // Line breaks are <br> elements, never newline characters: a text node
      // that ends in "\n" renders its break but leaves the caret visually
      // stuck on the previous line — one Enter would do nothing.
      const text = escapeHtml(run.text).replace(/\n/g, '<br>');
      return styles.length === 0 ? text : `<span style="${styles.join(';')}">${text}</span>`;
    })
    .join('');
}

/** Reads the inline style of one element into a `TextFormat` change. */
function formatOfElement(element: HTMLElement, inherited: TextFormat): TextFormat {
  let bold = inherited.bold;
  let underline = inherited.underline;
  let scale = inherited.scale;

  if (element.tagName === 'B' || element.tagName === 'STRONG') bold = true;
  if (element.tagName === 'U') underline = true;

  const style = element.style;
  if (style.fontWeight === '700' || style.fontWeight === 'bold') bold = true;
  if (style.fontWeight === '400' || style.fontWeight === 'normal') bold = false;
  const decoration = `${style.textDecoration ?? ''} ${style.textDecorationLine ?? ''}`;
  if (decoration.includes('underline')) underline = true;
  if (style.fontSize) scale = snapScale(parseScale(style.fontSize) ?? scale);

  return { bold, underline, scale };
}

/** Reads `130%`, `1.3em` or a px value relative to `basePx` into a scale. */
function parseScale(value: string, basePx = 16): number | null {
  const trimmed = value.trim();
  if (trimmed.endsWith('%')) {
    const percent = Number.parseFloat(trimmed);
    return Number.isFinite(percent) ? percent / 100 : null;
  }
  if (trimmed.endsWith('em')) {
    const em = Number.parseFloat(trimmed);
    return Number.isFinite(em) ? em : null;
  }
  if (trimmed.endsWith('px')) {
    const px = Number.parseFloat(trimmed);
    return Number.isFinite(px) && px > 0 ? px / basePx : null;
  }
  return null;
}

/**
 * Reads the editor's DOM back into the model.
 *
 * Line breaks live in the DOM as `<br>` elements and come back as `\n`; a
 * literal newline inside a text node (some IMEs produce one) reads the same.
 */
export function readRichText(root: HTMLElement, inherited: TextFormat = PLAIN_FORMAT): RichText {
  let text = '';
  const formats: TextFormat[] = [];

  const append = (value: string, format: TextFormat): void => {
    text += value;
    for (let index = 0; index < value.length; index += 1) formats.push(format);
  };

  const visit = (node: Node, format: TextFormat): void => {
    // The browser's own Enter / paste / deletion can leave each line in its
    // own block element. Such a block starts on a new line — except the
    // first line, and except the blank line Chrome keeps after a final <br>.
    let lineOpen = true;
    let trailingBr = false;
    for (const child of Array.from(node.childNodes)) {
      if (child.nodeType === Node.TEXT_NODE) {
        const data = (child as Text).data;
        if (data !== '') {
          append(data, format);
          lineOpen = true;
          trailingBr = false;
        }
        continue;
      }
      if (child.nodeType !== Node.ELEMENT_NODE) continue;
      const element = child as HTMLElement;
      if (element.tagName === 'BR') {
        append('\n', PLAIN_FORMAT);
        lineOpen = false;
        trailingBr = true;
        continue;
      }
      if (BLOCK_TAGS.has(element.tagName)) {
        if (lineOpen && !(trailingBr && element.innerHTML === '')) append('\n', PLAIN_FORMAT);
        visit(element, formatOfElement(element, format));
        lineOpen = true;
        trailingBr = false;
        continue;
      }
      visit(element, formatOfElement(element, format));
      lineOpen = true;
      trailingBr = false;
    }
  };

  visit(root, inherited);
  return richTextOf(text, spansFromFormats(formats));
}

/** Character offsets of the current selection, when it lives inside `root`. */
export function selectionOffsets(root: HTMLElement): { start: number; end: number } | null {
  const selection = typeof window === 'undefined' ? null : window.getSelection();
  if (!selection || selection.rangeCount === 0) return null;
  const range = selection.getRangeAt(0);
  if (!root.contains(range.startContainer) || !root.contains(range.endContainer)) return null;
  return {
    start: offsetOfPoint(root, range.startContainer, range.startOffset),
    end: offsetOfPoint(root, range.endContainer, range.endOffset),
  };
}

/** Length of the text between the start of `root` and one boundary point. */
function offsetOfPoint(root: HTMLElement, container: Node, containerOffset: number): number {
  let count = 0;
  let stopped = false;

  const measure = (node: Node): void => {
    if (stopped) return;
    if (node === container) {
      if (node.nodeType === Node.TEXT_NODE) {
        count += containerOffset;
      } else {
        for (let index = 0; index < containerOffset && index < node.childNodes.length; index += 1) {
          measure(node.childNodes[index]!);
        }
      }
      stopped = true;
      return;
    }
    if (node.nodeType === Node.TEXT_NODE) {
      count += (node as Text).data.length;
      return;
    }
    if (node.nodeType === Node.ELEMENT_NODE && (node as HTMLElement).tagName === 'BR') {
      count += 1;
      return;
    }
    for (const child of Array.from(node.childNodes)) {
      if (stopped) return;
      measure(child);
    }
  };

  measure(root);
  return count;
}

/** Places the caret (or a selection) at character offsets inside `root`. */
export function setSelectionOffsets(root: HTMLElement, start: number, end: number): void {
  const from = pointAtOffset(root, start);
  const to = pointAtOffset(root, end);
  if (!from || !to) return;
  const range = document.createRange();
  range.setStart(from.node, from.offset);
  range.setEnd(to.node, to.offset);
  const selection = window.getSelection();
  if (!selection) return;
  selection.removeAllRanges();
  selection.addRange(range);
}

function pointAtOffset(root: HTMLElement, offset: number): { node: Node; offset: number } | null {
  let remaining = Math.max(0, offset);
  let last: { node: Node; offset: number } | null = null;
  // Every text boundary of the box (start, end and the offset after each
  // `<br>`): used when the offset is past the very last character, so the
  // caret can still sit at the end of the text instead of the start.
  const edges: { at: number; node: Node; offset: number }[] = [{ at: 0, node: root, offset: 0 }];
  let consumed = 0;

  const walk = (node: Node): { node: Node; offset: number } | null => {
    if (node.nodeType === Node.TEXT_NODE) {
      const text = node as Text;
      const before = consumed;
      consumed += text.data.length;
      if (remaining <= text.data.length) return { node: text, offset: remaining };
      edges.push({ at: consumed, node: text, offset: text.data.length });
      void before;
      remaining -= text.data.length;
      last = { node: text, offset: text.data.length };
      return null;
    }
    if (node.nodeType === Node.ELEMENT_NODE && (node as HTMLElement).tagName === 'BR') {
      const parent = node.parentNode;
      if (!parent) return null;
      const index = Array.prototype.indexOf.call(parent.childNodes, node);
      if (remaining === 0) return { node: parent, offset: index };
      if (remaining === 1) return { node: parent, offset: index + 1 };
      remaining -= 1;
      consumed += 1;
      edges.push({ at: consumed, node: parent, offset: index + 1 });
      last = { node: parent, offset: index + 1 };
      return null;
    }
    for (const child of Array.from(node.childNodes)) {
      const hit = walk(child);
      if (hit) return hit;
    }
    return null;
  };

  const hit = walk(root);
  if (hit) return hit;
  if (offset >= consumed) return { node: root, offset: root.childNodes.length };
  let best = edges[0]!;
  for (const edge of edges) if (edge.at <= offset) best = edge;
  return best ?? last;
}

/**
 * The `innerHTML` of a box, protected from React.
 *
 * React itself implements `innerHTML = …` (the «innerHTML setter»); assigning
 * directly calls THAT setter, and the React tree of the page is deleted along
 * with the content of the box. The native property of the element prototype
 * changes the DOM only. Assigning `innerHTML` directly therefore crashed the
 * whole sheet on the first formatting press — the app vanished and came back
 * blank, which is exactly the bar «disappearing between two presses».
 */
const nativeInnerHTML = (() => {
  const descriptor = Object.getOwnPropertyDescriptor(Element.prototype, 'innerHTML');
  return descriptor && typeof descriptor.set === 'function' ? descriptor.set : null;
})();

export function setEditorHtml(root: HTMLElement, html: string): void {
  if (nativeInnerHTML) {
    nativeInnerHTML.call(root, html);
    return;
  }
  const range = document.createRange();
  range.selectNodeContents(root);
  range.deleteContents();
  const fragment = range.createContextualFragment(html);
  root.appendChild(fragment);
}

/**
 * Text the browser puts into a `contentEditable` box on its own — Enter,
 * pasting, deleting across lines — arrives as `<div>` and `<p>` elements,
 * never as `<br>`. Each of those blocks IS a line of its own.
 */
const BLOCK_TAGS = new Set(['DIV', 'P', 'LI', 'H1', 'H2', 'H3', 'H4', 'H5', 'H6', 'BLOCKQUOTE', 'PRE']);

/** The rich value with `\n` for every line break (blocks and `<br>` alike). */
function withVisibleLineBreaks(rich: RichText): RichText {
  if (!rich.text.includes('\n')) return rich;
  // A line break cannot carry a style: formatting stops before it and
  // resumes on the next line.
  const lines = rich.text.split('\n');
  const lineStarts: number[] = [];
  let offset = 0;
  lines.forEach((line, index) => {
    lineStarts.push(offset);
    offset += line.length;
    if (index < lines.length - 1) offset += 1;
  });
  const spans = rich.spans.flatMap((span) => {
    const pieces: { start: number; end: number; format: (typeof span)['format'] }[] = [];
    lineStarts.forEach((lineStart, index) => {
      const lineEnd = lineStart + lines[index]!.length;
      const start = Math.max(span.start, lineStart);
      const end = Math.min(span.end, lineEnd);
      if (end > start) pieces.push({ start, end, format: span.format });
    });
    return pieces;
  });
  return { text: lines.join('\n'), spans };
}

/**
 * True when the box's DOM already shows exactly `rich`.
 *
 * Used to decide whether the box has to be rewritten at all. Rewriting throws
 * the caret away in some engines, so a formatting press that already left the
 * right DOM behind (the browser's own bold, underline or size) must not be
 * followed by one.
 */
export function domShowsRichText(root: HTMLElement, rich: RichText): boolean {
  const lineAware = withVisibleLineBreaks(readRichText(root));
  if (lineAware.text !== rich.text) return false;
  const wanted = new Map<number, TextFormat>();
  for (const span of rich.spans) {
    for (let index = span.start; index < span.end; index += 1) wanted.set(index, span.format);
  }
  const shown = new Map<number, TextFormat>();
  for (const span of lineAware.spans) {
    for (let index = span.start; index < span.end; index += 1) shown.set(index, span.format);
  }
  for (let index = 0; index < rich.text.length; index += 1) {
    const a = wanted.get(index) ?? PLAIN_FORMAT;
    const b = shown.get(index) ?? PLAIN_FORMAT;
    if (a.bold !== b.bold || a.underline !== b.underline || a.scale !== b.scale) return false;
  }
  return true;
}

/**
 * Inserts plain text at the caret, replacing any selection.
 *
 * Line breaks become `<br>` elements (the only kind of break the caret can
 * follow into a new line), and the inserted run always ends with an empty text
 * node — the anchor the caret rests on after a trailing break.
 */
export function insertPlainText(value: string): void {
  const selection = window.getSelection();
  if (!selection || selection.rangeCount === 0) return;
  const range = selection.getRangeAt(0);
  range.deleteContents();
  const fragment = document.createDocumentFragment();
  const parts = value.split('\n');
  parts.forEach((part, index) => {
    if (index > 0) fragment.appendChild(document.createElement('br'));
    if (part !== '') fragment.appendChild(document.createTextNode(part));
  });
  const anchor = document.createTextNode('');
  fragment.appendChild(anchor);
  range.insertNode(fragment);
  range.setStart(anchor, 0);
  range.collapse(true);
  selection.removeAllRanges();
  selection.addRange(range);
}
