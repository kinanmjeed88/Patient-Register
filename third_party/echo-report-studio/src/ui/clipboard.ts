/**
 * Clipboard operations for the narrative editors.
 *
 * The toolbar exposes cut/copy/paste as buttons next to the formatting tools.
 * Every shell gets a working path: the editing-context commands where they are
 * honoured, the main-process clipboard on Windows, the async Clipboard API
 * where the page has the permission, and — when a sandboxed frame refuses all
 * of them — the paste event itself through the editor's paste box.
 */

import { getBridge } from '@/platform/electronAdapter';

/** `true` when the current selection could be copied. */
export async function copySelection(): Promise<boolean> {
  const text = window.getSelection()?.toString() ?? '';
  if (text === '') return false;
  try {
    // Inside `contentEditable` this writes the selection to the system
    // clipboard synchronously, in every shell the app ships on.
    if (document.execCommand?.('copy')) return true;
  } catch {
    // Falls through to the async Clipboard API.
  }
  try {
    await navigator.clipboard.writeText(text);
    return true;
  } catch {
    return false;
  }
}

/**
 * Cuts the selection. `removeSelection` is the editor's own deletion, used when
 * the legacy command is unavailable and only the clipboard half succeeded.
 */
export async function cutSelection(removeSelection: () => void): Promise<boolean> {
  try {
    if (document.execCommand?.('cut')) return true;
  } catch {
    // Falls through to copy + delete.
  }
  const copied = await copySelection();
  if (!copied) return false;
  removeSelection();
  return true;
}

/**
 * Reads plain text from the clipboard.
 *
 * Returns `null` when every read path is refused (permission denied, or a
 * sandboxed frame whose permissions policy excludes `clipboard-read`): the
 * caller then opens the paste box, where the browser's own paste event still
 * delivers the clipboard content.
 */
export async function readClipboardText(): Promise<string | null> {
  // The Windows shell reads through its main process — no prompts, no policy.
  try {
    const bridge = getBridge();
    if (bridge?.readClipboardText) {
      const text = await bridge.readClipboardText();
      return text.replace(/\r\n?/g, '\n');
    }
  } catch {
    // Falls through to the browser API.
  }
  try {
    const text = await navigator.clipboard.readText();
    return text.replace(/\r\n?/g, '\n');
  } catch {
    return null;
  }
}
