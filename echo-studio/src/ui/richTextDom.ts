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
    for (const child of Array.from(node.childNodes)) {
      if (child.nodeType === Node.TEXT_NODE) {
        append((child as Text).data, format);
        continue;
      }
      if (child.nodeType !== Node.ELEMENT_NODE) continue;
      const element = child as HTMLElement;
      if (element.tagName === 'BR') {
        append('\n', PLAIN_FORMAT);
        continue;
      }
      visit(element, formatOfElement(element, format));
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

  const walk = (node: Node): { node: Node; offset: number } | null => {
    if (node.nodeType === Node.TEXT_NODE) {
      const text = node as Text;
      if (remaining <= text.data.length) return { node: text, offset: remaining };
      remaining -= text.data.length;
      last = { node: text, offset: text.data.length };
      return null;
    }
    if (node.nodeType === Node.ELEMENT_NODE && (node as HTMLElement).tagName === 'BR') {
      const parent = node.parentNode;
      if (!parent) return null;
      const index = Array.prototype.indexOf.call(parent.childNodes, node);
      if (remaining === 0) return { node: parent, offset: index };
      remaining -= 1;
      last = { node: parent, offset: index + 1 };
      return null;
    }
    for (const child of Array.from(node.childNodes)) {
      const hit = walk(child);
      if (hit) return hit;
    }
    return null;
  };

  return walk(root) ?? last;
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
