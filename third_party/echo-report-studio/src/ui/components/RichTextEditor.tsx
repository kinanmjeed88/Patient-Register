import { useCallback, useEffect, useLayoutEffect, useRef, useState } from 'react';
import { createPortal } from 'react-dom';
import {
  PLAIN_FORMAT,
  applyFormatAction,
  normaliseLineStarts,
  formatAt,
  rangeWithoutLineBreaks,
  rangeFormat,
  wordRangeAround,
  type FormatAction,
  type RichText,
  type TextFormat,
} from '@/core/richText';
import { SUGGESTION_MIN_PREFIX, committedWords, type WordSuggestion } from '@/core/lexicon';
import {
  domShowsRichText,
  insertPlainText,
  readRichText,
  richTextToHtml,
  selectionOffsets,
  setEditorHtml,
  setSelectionOffsets,
} from '@/ui/richTextDom';
import { copySelection, cutSelection, readClipboardText } from '@/ui/clipboard';
import type { WordAssist } from '@/ui/hooks/useLexicon';
import { t, type Language } from '@/ui/i18n';

export interface RichTextEditorProps {
  readonly value: RichText;
  readonly language: 'en' | 'ar';
  readonly placeholder: string;
  readonly ariaLabel: string;
  readonly className?: string;
  /** Inline style of the editable element (the sheet positions its boxes with it). */
  readonly style?: React.CSSProperties;
  /** Optional learned-word assistance while typing. */
  readonly wordAssist?: WordAssist;
  readonly onChange: (next: RichText) => void;
  /**
   * The editing session this box belongs to.
   *
   * The sheet shares ONE editing bar between its Report and its Conclusion
   * box. With a session the box owns no bar of its own: it only tells the
   * session that it is being edited, and the owner of the session renders the
   * single bar (`NarrativeFormattingBar`).
   */
  readonly session?: NarrativeEditorSession;
}

/**
 * The editing session shared by the narrative boxes of one sheet.
 *
 * The session — and never the box — owns the editing bar. A box announces that
 * it is being edited (`begin`) and the owner of the session renders ONE bar
 * for the box named by `active`. The bar therefore has one single lifetime: it
 * opens when a box is focused and closes when the clinician closes it (✕) or
 * when the editing really leaves both boxes. Nothing that happens WHILE it is
 * open — typing, selecting, pressing one of its buttons, the window losing the
 * focus for an instant — can close it, because none of those changes `active`.
 */
export interface NarrativeEditorSession {
  /** The box being edited; `null` while no box has the editing bar. */
  readonly active: RichTextEditorHandle | null;
  /** `true` while the paste box of the active box is showing. */
  readonly pasteBoxOpen: boolean;
  /** `true` when `handle` is one of the boxes of this session. */
  owns(handle: RichTextEditorHandle | null): boolean;
  /** A box took the keyboard focus: from now on it is the box being edited. */
  begin(handle: RichTextEditorHandle): void;
  /** A box is taken off the page: the session forgets it. */
  end(handle: RichTextEditorHandle): void;
  /** The keyboard focus left `handle` for something else on the page. */
  leave(handle: RichTextEditorHandle): void;
  /** The clinician closed the bar (✕). */
  dismiss(): void;
  setPasteBoxOpen(open: boolean): void;
}

/**
 * The editing bar shared by the Report and the Conclusion box.
 *
 * The owner of the session renders this element; it renders nothing while no
 * box is being edited. Because the session — and not the box — decides whether
 * it exists, the bar is one and the same element before and after every press
 * on bold, underline, enlarge or shrink.
 */
export function NarrativeFormattingBar({
  session,
  language,
}: {
  readonly session: NarrativeEditorSession;
  readonly language: Language;
}): JSX.Element | null {
  const active = session.active;
  if (!active) return null;
  return (
    <div className="narrative-formatting-bar">
      {/* The handle is refreshed on every render of the box, so each call goes
          through it instead of capturing the function of an older render. */}
      <FormatToolbar
        anchor={active.element}
        format={active.format}
        language={language}
        suggestions={active.suggestions}
        onAction={(action) => active.formatAction(action)}
        onEditAction={(action) => active.editAction(action)}
        onSuggestion={(word) => active.acceptSuggestion(word)}
        onDismiss={() => active.dismiss()}
      />
      {session.pasteBoxOpen ? (
        <PasteBox
          language={language}
          onPasteText={(text) => {
            session.setPasteBoxOpen(false);
            active.restoreSelection();
            insertPlainText(text);
            active.refocus();
          }}
          onClose={() => {
            session.setPasteBoxOpen(false);
            active.refocus();
          }}
        />
      ) : null}
    </div>
  );
}

/**
 * A narrative box, as the shared editing bar sees it.
 *
 * `active()` is true while the box holds the keyboard focus OR the editing bar
 * / the paste box of this very box is in use — a press on the bar is part of
 * the same editing and must never count as «the box was left».
 */
export interface RichTextEditorHandle {
  /** The editable element itself (also the anchor the bar is placed against). */
  element: HTMLElement | null;
  /** The formatting of the current selection, so the bar can mark its buttons. */
  format: TextFormat;
  /** Learned words offered for the fragment being typed. */
  suggestions: readonly WordSuggestion[];
  /** `true` while this box is being edited (focused, or its bar is in use). */
  active(): boolean;
  formatAction(action: FormatAction): void;
  editAction(action: EditAction): void;
  acceptSuggestion(word: string): void;
  /** Closes the editing bar of this box (✕). */
  dismiss(): void;
  /** Gives the box the keyboard focus back, caret included. */
  refocus(): void;
  /** Puts the remembered selection back into the box if the browser lost it. */
  restoreSelection(): void;
  /** Opens the paste box of this box (used when the clipboard cannot be read). */
  openPasteBox(): void;
}

export function RichTextEditor(props: RichTextEditorProps): JSX.Element {
  const { value, language, placeholder, ariaLabel, className, style, wordAssist, onChange, session } = props;
  const editorRef = useRef<HTMLDivElement | null>(null);
  const [format, setFormat] = useState<TextFormat>(PLAIN_FORMAT);
  const [suggestions, setSuggestions] = useState<readonly WordSuggestion[]>([]);
  // A box used by itself, outside the sheet, has no session and therefore owns
  // its own bar. These three flags are that bar's entire state.
  const [ownFocused, setOwnFocused] = useState(false);
  const [ownDismissed, setOwnDismissed] = useState(false);
  const [ownPasteBox, setOwnPasteBox] = useState(false);
  /** The editable element and everything the editing bar may ask of this box. */
  const handle = useRef<RichTextEditorHandle | null>(null);
  /** `true` while the editing bar of THIS box is on screen (kept current below). */
  const barVisibleRef = useRef(false);
  /** `true` while the paste box of THIS box is showing (kept current below). */
  const pasteBoxOpenRef = useRef(false);
  /** Runs a clipboard action (the handle calls the latest implementation). */
  const editActionRef = useRef<(action: EditAction) => void>(() => undefined);
  /** Latest props, for the stable handle the editing bar talks to. */
  const latest = useRef({ value, language, placeholder, ariaLabel, onChange, wordAssist, session });
  latest.current = { value, language, placeholder, ariaLabel, onChange, wordAssist, session };
  /** The current selection as character offsets — kept even when the browser drops it. */
  const selectionRef = useRef({ start: 0, end: 0 });
  /** `true` once a selection or a caret of the clinician's own was noted here. */
  const selectionKnown = useRef(false);
  /** Caret to put back once the browser has rendered a change. */
  const restoreCaret = useRef<{ start: number; end: number } | null>(null);
  /** Selection to paste over once the clipboard has answered. */
  const pasteSelection = useRef<{ start: number; end: number } | null>(null);
  /** `true` while a composition (IME) is running: the DOM is left alone then. */
  const composing = useRef(false);
  /** `true` once the caret was placed in this box on first focus. */
  const placedCaret = useRef(false);
  /** `true` while a mouse/finger press in the box is making a selection. */
  const pressing = useRef(false);

  const valueText = value.text;
  const valueSpans = value.spans;

  /** `true` when the browser's caret is inside this box right now. */
  const editorContainsCaret = (): boolean => {
    const editor = editorRef.current;
    const selection = window.getSelection();
    if (!editor || !selection || selection.rangeCount === 0) return false;
    const range = selection.getRangeAt(0);
    return editor.contains(range.startContainer) && editor.contains(range.endContainer);
  };

  /**
   * `true` while this box is really being edited.
   *
   * The box has the keyboard focus — or the bar of THIS box is in use, because
   * a press on a button of the bar, on a suggested word or in the paste box is
   * part of the same editing. The bar of the other box of the same sheet never
   * counts here: both boxes live in one document, so «some bar was pressed»
   * would otherwise keep a box being edited that was left long ago.
   */
  const beingEdited = useCallback((): boolean => {
    const editor = editorRef.current;
    if (!editor) return false;
    if (document.activeElement === editor) return true;
    return barVisibleRef.current && isEditingChrome(document.activeElement);
  }, []);

  /**
   * Takes note of a selection the clinician made.
   *
   * With `trust` — a caret placed by the person (the browser's
   * `selectionchange`) — the selection is taken exactly as the browser reports
   * it, wherever it is in the box, so a selection from the very first character
   * is never mistaken for «no selection». Without it, a caret at the very start
   * that the engine put there by itself (first focus, a press on a button of the
   * bar) never replaces the caret the box remembers.
   */
  const noteSelection = (trust: boolean): { start: number; end: number } => {
    const editor = editorRef.current;
    const remembered = selectionRef.current;
    if (!editor) return remembered;
    const live = selectionOffsets(editor);
    if (!live) return remembered;
    const length = editor.textContent?.length ?? 0;
    if (
      !trust &&
      !selectionKnown.current &&
      live.start === 0 &&
      live.end === 0 &&
      length > 0 &&
      !pasteBoxOpenRef.current
    ) {
      return remembered;
    }
    const next = { start: Math.min(live.start, length), end: Math.min(live.end, length) };
    selectionRef.current = next;
    if (trust) selectionKnown.current = true;
    return next;
  };
  const noteSelectionRef = useRef(noteSelection);
  noteSelectionRef.current = noteSelection;
  /** Stable form of `noteSelection`, for the callbacks below. */
  const noteSelectionStable = useCallback((trust: boolean) => noteSelectionRef.current(trust), []);

  /**
   * The selection a command (bold, Enter, cut…) acts on: one the clinician has
   * just made is believed exactly as it is, otherwise the remembered caret
   * outranks the reset to the start some engines make by themselves.
   */
  const selectionForCommand = useCallback(
    (trust: boolean): { start: number; end: number } => noteSelectionStable(trust),
    [noteSelectionStable],
  );

  /** The selection right now — the browser's only while the box is being edited. */
  const selectionNow = useCallback(
    (): { start: number; end: number } => noteSelectionStable(beingEdited()),
    [beingEdited, noteSelectionStable],
  );

  /** Replaces the content of the box with the model, caret included. */
  const writeDom = useCallback((rich: RichText, caret?: { start: number; end: number }) => {
    const editor = editorRef.current;
    if (!editor) return;
    // The box's content is written with the NATIVE `innerHTML` (see
    // `setEditorHtml`): React's own `innerHTML` setter would delete the React
    // tree of the page. The write is synchronous, so the caret is back before
    // the next press.
    setEditorHtml(editor, richTextToHtml(rich));
    if (caret) {
      const start = Math.min(caret.start, rich.text.length);
      const end = Math.min(caret.end, rich.text.length);
      setSelectionOffsets(editor, start, end);
      selectionRef.current = { start, end };
    }
  }, []);

  /**
   * Writes the model into the box WITHOUT disturbing the caret unless it has
   * to. Rewriting the DOM on every change made some engines drop the selection,
   * so the press after «bold» found nothing selected and the caret jumped to
   * the start of the box.
   */
  const renderDom = useCallback(
    (rich: RichText, caret: { start: number; end: number }) => {
      const editor = editorRef.current;
      if (!editor) return;
      const fixed = {
        start: Math.min(caret.start, rich.text.length),
        end: Math.min(caret.end, rich.text.length),
      };
      if (!domShowsRichText(editor, rich)) {
        writeDom(rich, fixed);
        return;
      }
      selectionRef.current = fixed;
      if (document.activeElement === editor && !editorContainsCaret())
        setSelectionOffsets(editor, fixed.start, fixed.end);
      // The line the caret is on is kept in view (Enter near the bottom of a
      // scrolled box must not leave the caret below its visible edge).
      if (document.activeElement === editor) revealCaret(editor);
    },
    [writeDom],
  );

  /** Recomputes the word suggestions for the fragment under the caret. */
  const refreshSuggestions = useCallback(() => {
    const assist = latest.current.wordAssist;
    const editor = editorRef.current;
    if (!assist || !editor) {
      setSuggestions((current) => (current.length === 0 ? current : []));
      return;
    }
    const caret = selectionNow();
    const text = editor.textContent ?? '';
    const offset = Math.min(caret.end, text.length);
    const fragment = text.slice(0, offset).split(/\s+/).pop() ?? '';
    const prefix = fragment.slice(-24);
    setSuggestions((current) => {
      const next = prefix.length >= SUGGESTION_MIN_PREFIX ? assist.suggest(prefix) : [];
      if (next.length === 0 && current.length === 0) return current;
      return next;
    });
  }, [selectionNow]);
  const refreshSuggestionsRef = useRef(refreshSuggestions);
  refreshSuggestionsRef.current = refreshSuggestions;

  /** Reads the live DOM back into the model after the browser changed it. */ /** Reads the live DOM back into the model after the browser changed it. */
  const sync = useCallback((): RichText => {
    const editor = editorRef.current;
    if (!editor) return latest.current.value;
    // The caret is taken FIRST: moving a range normalises it, and the DOM is
    // about to be rewritten when the text or its styling changed.
    const caret = selectionNow();
    const read = readRichText(editor);
    const capitalised = normaliseLineStarts(read);
    const previous = latest.current.value;
    const changed = !richTextsSame(capitalised, previous);
    const length = capitalised.text.length;
    const caretOut = { start: Math.min(caret.start, length), end: Math.min(caret.end, length) };
    selectionRef.current = caretOut;
    if (changed) renderDom(capitalised, caretOut);
    setFormat(rangeFormat(capitalised, caretOut.start, caretOut.end));
    refreshSuggestions();
    if (changed) latest.current.onChange(capitalised);
    return capitalised;
  }, [refreshSuggestions, renderDom, selectionNow]);

  /** The model, after taking in whatever the browser changed since the last time. */
  const currentModel = useCallback((): RichText => {
    const editor = editorRef.current;
    if (!editor || domShowsRichText(editor, latest.current.value)) return latest.current.value;
    return sync();
  }, [sync]);

  /**
   * Runs one toolbar action on the remembered selection.
   *
   * The caret is put back and the DOM is written straight away (not only in
   * the effect): bold, then enlarge, then shrink on the same selection
   * therefore always find the same selection and the same caret, however
   * quickly the buttons are pressed.
   */
  const apply = useCallback(
    (action: FormatAction) => {
      const editor = editorRef.current;
      if (!editor) return;
      const base = currentModel();
      const offsets = selectionForCommand(false);
      // The selection the clinician made, taken literally. (A caret with
      // nothing selected still formats the word it sits in, see below.)
      const span =
        offsets.end > offsets.start
          ? rangeWithoutLineBreaks(base.text, offsets.start, offsets.end)
          : wordRangeAround(base.text, offsets.start, offsets.end);
      const next = applyFormatAction(base, span.start, span.end, action);
      const caret = span.end > span.start ? span : wordRangeAround(next.text, offsets.start, offsets.end);
      selectionRef.current = caret;
      if (next !== base) {
        latest.current.onChange(next);
        renderDom(next, caret);
      } else {
        // Nothing to change (an empty selection between words): the caret is
        // put back exactly where it was all the same.
        const length = base.text.length;
        setSelectionOffsets(editor, Math.min(offsets.start, length), Math.min(offsets.end, length));
      }
      setFormat(rangeFormat(next, caret.start, caret.end));
      refreshSuggestions();
    },
    [currentModel, refreshSuggestions, renderDom, selectionForCommand],
  );

  /** Gives the box the keyboard focus back. */
  const refocus = useCallback(() => {
    const editor = editorRef.current;
    if (!editor) return;
    // The caret is put back by the caller, AFTER it has read what is selected
    // (see `formatAction`): some engines keep a backwards range around when
    // the box is focused, and that must never replace the real selection.
    if (document.activeElement !== editor) editor.focus({ preventScroll: true });
  }, []);

  /** Puts the remembered selection back into the box, if the browser lost it. */
  const restoreSelection = useCallback(() => {
    const editor = editorRef.current;
    if (!editor) return;
    const length = editor.textContent?.length ?? 0;
    const { start, end } = selectionRef.current;
    const wanted = { start: Math.min(start, length), end: Math.min(end, length) };
    const live = editorContainsCaret() ? selectionOffsets(editor) : null;
    if (!live || live.start !== wanted.start || live.end !== wanted.end)
      setSelectionOffsets(editor, wanted.start, wanted.end);
  }, []);

  /** Replaces the selection by `insert` (the empty string deletes it). */
  const replaceSelection = useCallback(
    (insert: string) => {
      const base = currentModel();
      const offsets = selectionForCommand(false);
      const length = base.text.length;
      const from = Math.min(Math.min(offsets.start, offsets.end), length);
      const to = Math.min(Math.max(offsets.start, offsets.end), length);
      const text = base.text.slice(0, from) + insert + base.text.slice(to);
      const shift = insert.length - (to - from);
      const inserted =
        insert === ''
          ? []
          : [{ start: from, end: from + insert.length, format: formatAt(base, Math.max(0, from - 1)) }];
      const spans = base.spans
        .flatMap((span) => {
          if (span.end <= from) return [span];
          if (span.start >= to) return [{ ...span, start: span.start + shift, end: span.end + shift }];
          const head = span.start < from ? [{ ...span, end: from }] : [];
          const tail = span.end > to ? [{ ...span, start: span.start + shift, end: span.end + shift }] : [];
          return [...head, ...tail];
        })
        .concat(inserted);
      const caretAfter = from + insert.length;
      const next: RichText = { text, spans };
      selectionRef.current = { start: caretAfter, end: caretAfter };
      restoreCaret.current = { start: caretAfter, end: caretAfter };
      latest.current.onChange(next);
      renderDom(next, { start: caretAfter, end: caretAfter });
      setFormat(rangeFormat(next, caretAfter, caretAfter));
      refreshSuggestions();
    },
    [currentModel, refreshSuggestions, renderDom, selectionForCommand],
  );

  /** Opens the paste box of this box — the session's, or its own. */
  const showPasteBox = useCallback(() => {
    const activeSession = latest.current.session;
    if (activeSession) activeSession.setPasteBoxOpen(true);
    else setOwnPasteBox(true);
  }, []);

  const runEdit = useCallback(
    (action: EditAction) => {
      const current = selectionForCommand(false);
      pasteSelection.current = current;
      if (action === 'copy' || action === 'cut') {
        refocus();
        void (async () => {
          const editor = editorRef.current;
          const offsets = pasteSelection.current ?? current;
          if (editor && offsets.end > offsets.start) setSelectionOffsets(editor, offsets.start, offsets.end);
          if (action === 'copy') {
            await copySelection();
            return;
          }
          const done = await cutSelection(() => replaceSelection(''));
          if (done) refocus();
        })();
        return;
      }
      void (async () => {
        const text = await readClipboardText();
        if (text === null) {
          showPasteBox();
          return;
        }
        const editor = editorRef.current;
        if (!editor) return;
        refocus();
        const offsets = pasteSelection.current ?? current;
        const length = editor.textContent?.length ?? 0;
        setSelectionOffsets(editor, Math.min(offsets.start, length), Math.min(offsets.end, length));
        insertPlainText(text);
        sync();
      })();
    },
    [refocus, replaceSelection, selectionForCommand, showPasteBox, sync],
  );

  const acceptSuggestion = useCallback(
    (word: string) => {
      const editor = editorRef.current;
      const assist = latest.current.wordAssist;
      if (!editor || !assist) return;
      const offsets = selectionForCommand(false);
      const text = editor.textContent ?? '';
      const caret = Math.min(offsets.end, text.length);
      const before = text.slice(0, caret);
      const match = /[^\s]*$/.exec(before);
      const fragmentStart = caret - (match?.[0].length ?? 0);
      const after = text.slice(caret);
      const tail = /^\s/.test(after) ? '' : ' ';
      const replacement = word + tail;
      const nextText = text.slice(0, fragmentStart) + replacement + after;
      const styled = readRichText(editor);
      const base = styled.text === text ? styled : latest.current.value;
      // Text outside the replaced fragment keeps its emphasis.
      const shift = replacement.length - (caret - fragmentStart);
      const spans = base.spans.flatMap((span) => {
        if (span.end <= fragmentStart) return [span];
        if (span.start >= caret) return [{ ...span, start: span.start + shift, end: span.end + shift }];
        const head = span.start < fragmentStart ? [{ ...span, end: fragmentStart }] : [];
        const tailPart =
          span.end > caret ? [{ ...span, start: span.start + shift, end: span.end + shift }] : [];
        return [...head, ...tailPart];
      });
      const next: RichText = { text: nextText, spans };
      const caretAfter = fragmentStart + replacement.length;
      selectionRef.current = { start: caretAfter, end: caretAfter };
      restoreCaret.current = { start: caretAfter, end: caretAfter };
      assist.record(committedWords(nextText));
      latest.current.onChange(next);
      renderDom(next, { start: caretAfter, end: caretAfter });
      setSuggestions([]);
      refocus();
    },
    [refocus, renderDom, selectionForCommand],
  );

  // First paint and external updates (a restored report, a cleared box).
  useLayoutEffect(() => {
    const editor = editorRef.current;
    if (!editor) return;
    const { start, end } = selectionRef.current;
    const length = valueText.length;
    renderDom(
      { text: valueText, spans: valueSpans },
      { start: Math.min(start, length), end: Math.min(end, length) },
    );
    setFormat(rangeFormat({ text: valueText, spans: valueSpans }, start, end));
  }, [renderDom, valueText, valueSpans]);

  // The handle the editing bar talks to: ONE object for the whole life of the
  // box, with its fields refreshed on every render. A bar that was mounted ten
  // renders ago therefore always calls the current implementation.
  if (handle.current === null) {
    handle.current = {
      element: null,
      format: PLAIN_FORMAT,
      suggestions: [],
      active: () => false,
      restoreSelection: () => undefined,
      formatAction: () => undefined,
      editAction: () => undefined,
      acceptSuggestion: () => undefined,
      dismiss: () => undefined,
      refocus: () => undefined,
      openPasteBox: () => undefined,
    };
  }
  const current = handle.current;
  current.element = editorRef.current;
  current.format = format;
  current.suggestions = suggestions;
  current.openPasteBox = () => {
    pasteSelection.current = selectionNow();
    showPasteBox();
  };
  current.formatAction = (action) => {
    // The box keeps the keyboard focus — a button of the bar never takes it.
    // What is selected is noted first, then the box is focused, then formatted.
    selectionForCommand(false);
    refocus();
    apply(action);
  };
  editActionRef.current = runEdit;
  current.editAction = (action) => editActionRef.current(action);
  current.acceptSuggestion = acceptSuggestion;
  current.dismiss = () => {
    const editor = editorRef.current;
    if (editor && document.activeElement === editor) editor.blur();
    const activeSession = latest.current.session;
    if (activeSession) activeSession.dismiss();
    else {
      setOwnDismissed(true);
      setOwnPasteBox(false);
    }
  };
  current.refocus = refocus;
  current.restoreSelection = restoreSelection;
  current.active = beingEdited;

  // ------------------------------------------------------------ the bar
  // With a session the box owns no bar of its own: the session shows the bar of
  // whichever of its boxes is being edited, and this is that box. Used by
  // itself, the box shows its own bar while it is focused and not dismissed.
  const ownBarVisible = !session && ownFocused && !ownDismissed;
  const isSessionBox = !!session && session.active === current;
  const barVisible = isSessionBox || ownBarVisible;
  const pasteBoxOpen = isSessionBox ? session.pasteBoxOpen : ownBarVisible && ownPasteBox;
  // Readable from the stable callbacks above, which must never capture the
  // answer of an older render.
  barVisibleRef.current = barVisible;
  pasteBoxOpenRef.current = pasteBoxOpen;

  const closePasteBox = (): void => {
    const activeSession = latest.current.session;
    if (activeSession) activeSession.setPasteBoxOpen(false);
    else setOwnPasteBox(false);
    refocus();
  };
  const onPasteText = (text: string): void => {
    const editor = editorRef.current;
    if (!editor) return;
    closePasteBox();
    const offsets = pasteSelection.current ?? selectionRef.current;
    const length = editor.textContent?.length ?? 0;
    setSelectionOffsets(editor, Math.min(offsets.start, length), Math.min(offsets.end, length));
    insertPlainText(text);
    sync();
  };

  // A box that is taken off the page (another report was opened, the editor was
  // left) must never leave the session pointing at a handle nobody renders.
  useEffect(() => {
    const own = handle.current;
    return () => {
      const activeSession = latest.current.session;
      if (own && activeSession?.owns(own)) activeSession.end(own);
    };
  }, []);

  // Follow the caret and the selection while this box is being edited.
  useEffect(() => {
    if (!barVisible) return;
    const editor = editorRef.current;
    const onSelectionChange = (): void => {
      if (!editor || composing.current || document.activeElement !== editor) return;
      // A selection made by hand, by the keyboard or by a script in the focused
      // window is the clinician's own; without window focus it is not.
      noteSelectionRef.current(pressing.current || windowHasFocus());
      setFormat(rangeFormat(latest.current.value, selectionRef.current.start, selectionRef.current.end));
      refreshSuggestionsRef.current();
    };
    // A press of the mouse (or a finger) that starts a new selection: from here
    // on the browser's selection is the clinician's own, start included. (Some
    // engines announce that selection BEFORE the box reports its new focus, so
    // the caret noted at «first focus» must not outrank it.)
    const onPressDown = (): void => {
      selectionKnown.current = true;
      pressing.current = true;
      window.setTimeout(() => {
        pressing.current = false;
      }, PRESS_SELECTION_MS);
    };
    document.addEventListener('selectionchange', onSelectionChange);
    editor?.addEventListener('pointerdown', onPressDown);
    editor?.addEventListener('mousedown', onPressDown);
    return () => {
      document.removeEventListener('selectionchange', onSelectionChange);
      editor?.removeEventListener('pointerdown', onPressDown);
      editor?.removeEventListener('mousedown', onPressDown);
    };
  }, [barVisible]);

  // Caret left in an element after Enter / deletion is moved into text.
  useLayoutEffect(() => {
    const pending = restoreCaret.current;
    if (!pending) return;
    restoreCaret.current = null;
    const editor = editorRef.current;
    if (!editor || document.activeElement !== editor) return;
    if (!editorContainsCaret()) return;
    const selection = window.getSelection()!;
    const range = selection.getRangeAt(0);
    if (range.startContainer.nodeType === Node.TEXT_NODE && range.startContainer === range.endContainer)
      return;
    const fixed = document.createRange();
    fixed.setStart(range.startContainer, 0);
    fixed.collapse(true);
    selection.removeAllRanges();
    selection.addRange(fixed);
    const live = selectionOffsets(editor);
    if (live) selectionRef.current = live;
  });

  const onFocus = (): void => {
    const own = handle.current!;
    const activeSession = latest.current.session;
    if (activeSession) activeSession.begin(own);
    else {
      setOwnDismissed(false);
      setOwnFocused(true);
    }
    // Some engines (and the test DOM) open a freshly focused editable box with
    // the caret at its very start. That is never where the clinician left it:
    // the caret goes back to where it was — at the end of the text the first
    // time the box is focused — before anything is typed or pressed.
    const editor = editorRef.current;
    if (!editor) return;
    const length = editor.textContent?.length ?? 0;
    const remembered = selectionRef.current;
    const atStart = remembered.start === 0 && remembered.end === 0 && length > 0;
    if (atStart && !placedCaret.current) {
      selectionRef.current = { start: length, end: length };
      setSelectionOffsets(editor, length, length);
    } else if (selectionKnown.current) {
      // The clinician left a selection here: it comes back exactly as it was
      // (some engines open the box with the caret at its start instead).
      setSelectionOffsets(editor, Math.min(remembered.start, length), Math.min(remembered.end, length));
    } else if (remembered.end > 0 && !editorContainsCaret()) {
      setSelectionOffsets(editor, Math.min(remembered.start, length), Math.min(remembered.end, length));
    }
    if (length > 0) placedCaret.current = true;
  };

  const onBlur = (event: React.FocusEvent<HTMLDivElement>): void => {
    // The focus moved onto the editing bar or the paste box of this box: the
    // editing goes on and nothing is closed.
    if (barVisibleRef.current && isEditingChrome(event.relatedTarget)) return;
    // The whole window lost the focus (a system dialog, another program): the
    // editing of the clinician is untouched, so nothing is closed either.
    if (!windowHasFocus()) return;
    // `relatedTarget` is not reliable on every engine — a press on a button of
    // the bar, or one of the engine's own editing commands, can blur the box and
    // give it back within the same instant. The box therefore decides a moment
    // later, once the focus has settled, instead of closing its bar on a
    // flicker: that is what used to make the bar vanish between two presses.
    window.setTimeout(() => {
      const editor = editorRef.current;
      if (editor && document.activeElement === editor) return;
      if (barVisibleRef.current && isEditingChrome(document.activeElement)) return;
      if (!windowHasFocus()) return;
      const activeSession = latest.current.session;
      if (activeSession) activeSession.leave(handle.current!);
      else {
        setOwnFocused(false);
        setOwnPasteBox(false);
      }
    }, BLUR_SETTLE_MS);
  };

  const onInput = (): void => {
    if (composing.current) return;
    // Line breaks the browser made itself (<div>, <p>) become \n in the model;
    // a caret left in an element is moved into text.
    restoreCaret.current = selectionRef.current;
    sync();
  };

  const onKeyDown = (event: React.KeyboardEvent<HTMLDivElement>): void => {
    if (event.nativeEvent.isComposing) return;
    const modifier = event.ctrlKey || event.metaKey;
    if (modifier && !event.altKey) {
      const key = event.key.toLowerCase();
      if (key === 'b' || key === 'u') {
        event.preventDefault();
        selectionForCommand(false);
        refocus();
        apply(key === 'b' ? 'bold' : 'underline');
        return;
      }
      if (key === 'x' || key === 'c' || key === 'v') {
        // Handled the same way as the buttons of the bar (one path per shell).
        event.preventDefault();
        runEdit(key === 'x' ? 'cut' : key === 'c' ? 'copy' : 'paste');
        return;
      }
    }
    if (event.key === 'Enter' && !event.shiftKey) {
      // One press, one line, on every engine — and the caret in text after it.
      event.preventDefault();
      selectionForCommand(false);
      refocus();
      replaceSelection('\n');
    }
  };

  const onPaste = (event: React.ClipboardEvent<HTMLDivElement>): void => {
    event.preventDefault();
    const text = event.clipboardData?.getData('text/plain') ?? '';
    if (text === '') return;
    insertPlainText(text);
    sync();
  };

  return (
    <div className="editor-session">
      <div
        ref={editorRef}
        className={className ? `rich-text-editor ${className}` : 'rich-text-editor'}
        style={style}
        contentEditable
        suppressContentEditableWarning
        role="textbox"
        aria-multiline="true"
        aria-label={ariaLabel}
        data-placeholder={placeholder}
        spellCheck={false}
        autoCorrect="off"
        autoCapitalize="off"
        onFocus={onFocus}
        onBlur={onBlur}
        onInput={onInput}
        onKeyDown={onKeyDown}
        onPaste={onPaste}
        onCompositionStart={() => {
          composing.current = true;
        }}
        onCompositionEnd={() => {
          composing.current = false;
          sync();
        }}
      />
      {ownBarVisible ? (
        <FormatToolbar
          anchor={editorRef.current}
          format={format}
          language={language}
          suggestions={suggestions}
          onAction={(action) => handle.current!.formatAction(action)}
          onEditAction={runEdit}
          onSuggestion={acceptSuggestion}
          onDismiss={() => handle.current!.dismiss()}
        />
      ) : null}
      {ownBarVisible && pasteBoxOpen ? (
        <PasteBox language={language} onPasteText={onPasteText} onClose={closePasteBox} />
      ) : null}
    </div>
  );
}

/** Clipboard actions offered next to the formatting buttons. */
export type EditAction = 'cut' | 'copy' | 'paste';

/**
 * Scrolls the box (never the page) just enough to show the caret's line.
 *
 * `scrollHeight`/`clientHeight` are 0 wherever nothing is laid out (tests,
 * hidden boxes): then there is nothing to do.
 */
function revealCaret(editor: HTMLElement): void {
  const selection = window.getSelection();
  if (!selection || selection.rangeCount === 0) return;
  const range = selection.getRangeAt(0);
  if (!editor.contains(range.startContainer)) return;
  if (editor.scrollHeight <= editor.clientHeight) return;
  const box = editor.getBoundingClientRect();
  let caret: { top: number; bottom: number };
  if (typeof range.getClientRects === 'function') {
    const rects = range.getClientRects();
    const rect = rects.length > 0 ? rects[rects.length - 1]! : range.getBoundingClientRect();
    caret = { top: rect.top, bottom: rect.bottom };
  } else {
    caret = range.getBoundingClientRect();
  }
  if (caret.bottom === 0 && caret.top === 0) return;
  const margin = 4;
  if (caret.bottom > box.bottom - margin) editor.scrollTop += caret.bottom - box.bottom + margin + 6;
  else if (caret.top < box.top + margin) editor.scrollTop -= box.top - caret.top + margin + 6;
}

/** Time during which the browser's selection is taken as made by the clinician. */
const PRESS_SELECTION_MS = 400;

/**
 * `false` while the window itself does not have the keyboard focus.
 *
 * A system dialog or another program taking the focus fires the focus-out of
 * the box and resets its selection: neither is something the clinician did,
 * so the editing session stays open and the remembered selection is kept.
 */
function windowHasFocus(): boolean {
  return typeof document.hasFocus !== 'function' || document.hasFocus();
}

/**
 * How long a box waits before it believes that the keyboard focus has really
 * left it. A press on a button of the bar, and the engines' own editing
 * commands, blur the box and give it back within the same instant; deciding at
 * once is what made the bar disappear between two presses of «bold».
 */
const BLUR_SETTLE_MS = 120;

/**
 * The attribute that marks the floating editing bar.
 *
 * The bar is rendered in a portal on `document.body`, because the sheet is
 * CSS-scaled to fit the window and a bar inside it would be scaled — and
 * blurred — with it. So «inside the box» is not enough to tell whether the
 * focus left the editing: a press on the bar is still inside the session of
 * the box that shows it.
 */
export const EDITING_BAR_ATTRIBUTE = 'data-editing-bar';

/**
 * `true` when `target` belongs to the editing chrome — the formatting bar, the
 * word suggestions, the paste box — rather than to the page around it.
 */
export function isEditingChrome(target: EventTarget | null): boolean {
  if (!(target instanceof Element)) return false;
  return (
    target.closest(`[${EDITING_BAR_ATTRIBUTE}]`) !== null ||
    target.closest('.notice-overlay.paste-box-overlay') !== null
  );
}

/** True when two rich values hold the same text and the same character styling. */
function richTextsSame(a: RichText, b: RichText): boolean {
  if (a.text !== b.text || a.spans.length !== b.spans.length) return false;
  return a.spans.every((span, index) => {
    const other = b.spans[index];
    return (
      !!other &&
      other.start === span.start &&
      other.end === span.end &&
      formatsSame(span.format, other.format)
    );
  });
}

function formatsSame(a: TextFormat, b: TextFormat): boolean {
  return a.bold === b.bold && a.underline === b.underline && a.scale === b.scale;
}

interface PasteBoxProps {
  readonly language: Language;
  readonly onPasteText: (text: string) => void;
  readonly onClose: () => void;
}

/**
 * Where the clinician pastes when the page may not read the clipboard itself.
 *
 * Sandboxed frames can refuse `navigator.clipboard` and `execCommand('paste')`,
 * but the browser's own paste event never fails: pressing Ctrl+V (or using the
 * context menu) in this box delivers the clipboard content to the editor.
 */
function PasteBox({ language, onPasteText, onClose }: PasteBoxProps): JSX.Element {
  const areaRef = useRef<HTMLTextAreaElement | null>(null);
  useEffect(() => {
    areaRef.current?.focus();
  }, []);

  return (
    <div
      className="notice-overlay paste-box-overlay"
      role="dialog"
      aria-modal="true"
      aria-label={t('formatPaste', language)}
      onKeyDown={(event) => {
        if (event.key === 'Escape') onClose();
      }}
      onClick={(event) => {
        if (event.target === event.currentTarget) onClose();
      }}
    >
      <section className="notice-dialog paste-box">
        <p className="notice-message">{t('pasteFallback', language)}</p>
        <textarea
          ref={areaRef}
          className="paste-area"
          aria-label={t('formatPaste', language)}
          dir="auto"
          onPaste={(event) => {
            event.preventDefault();
            const text = event.clipboardData.getData('text/plain').replace(/\r\n?/g, '\n');
            if (text !== '') onPasteText(text);
          }}
        />
        <div className="update-actions">
          <button type="button" className="button" onClick={onClose}>
            {t('noticeOk', language)}
          </button>
        </div>
      </section>
    </div>
  );
}

export interface FormatToolbarProps {
  /** The box being edited: the bar is placed beside it. */
  readonly anchor: HTMLElement | null;
  readonly format: TextFormat;
  readonly language: Language;
  readonly onAction: (action: FormatAction) => void;
  readonly onEditAction?: (action: EditAction) => void;
  readonly suggestions?: readonly WordSuggestion[];
  readonly onSuggestion?: (word: string) => void;
  readonly onDismiss?: () => void;
}

/** Fallback metrics before the stack has been measured after its first paint. */
const TOOLBAR_ESTIMATE = { width: 340, height: 36 };

/** Keeps a dragged bar fully inside the viewport with a small margin. */
function clamp(value: number, min: number, max: number): number {
  return Math.max(min, Math.min(value, max));
}

/**
 * The rectangle that is actually visible on screen, in client coordinates.
 *
 * With `interactive-widget=overlays-content` (see index.html) the layout
 * viewport keeps its full height while the keyboard is open, so
 * `window.innerHeight` would happily place the floating bar *under* the
 * keys. The visual viewport is the part above the keyboard, so the bar is
 * clamped into that rectangle instead and stays reachable while typing.
 */
function visibleViewport(): { top: number; right: number; bottom: number; left: number } {
  const visual = typeof window !== 'undefined' ? window.visualViewport : null;
  if (visual) {
    return {
      top: visual.offsetTop,
      right: visual.offsetLeft + visual.width,
      bottom: visual.offsetTop + visual.height,
      left: visual.offsetLeft,
    };
  }
  return {
    top: 0,
    right: window.innerWidth,
    bottom: window.innerHeight,
    left: 0,
  };
}

/**
 * Floating editing bar: clipboard tools, text styling, font size — and, one row
 * below it, the learned-word suggestions.
 *
 * The whole stack is rendered in a portal with fixed coordinates so it keeps a
 * readable, clickable size while the page itself is CSS-scaled to fit the
 * window. By default its vertical position follows the *title* of the section
 * being edited (the printed "Report"/"Conclusion" heading), and every button
 * owns a fixed slot so no control can ever cover another — the dismiss ✕
 * included. The grip at the head of the bar lets the clinician drag the whole
 * stack anywhere on the screen; once dragged, the bar keeps that spot and the
 * automatic anchoring stops fighting the hand that moved it.
 */
export function FormatToolbar({
  anchor,
  format,
  language,
  onAction,
  onEditAction,
  suggestions = [],
  onSuggestion,
  onDismiss,
}: FormatToolbarProps): JSX.Element | null {
  const stackRef = useRef<HTMLDivElement | null>(null);
  const [position, setPosition] = useState<{ left: number; top: number } | null>(null);
  const [manual, setManual] = useState(false);
  const dragOffset = useRef<{ dx: number; dy: number } | null>(null);

  useLayoutEffect(() => {
    if (!anchor || typeof window === 'undefined') return;
    const update = (): void => {
      // A manually dragged bar owns its position; scrolling must not yank it back.
      if (dragOffset.current !== null || manual) return;
      const stack = stackRef.current;
      const width = stack?.offsetWidth || TOOLBAR_ESTIMATE.width;
      const height = stack?.offsetHeight || TOOLBAR_ESTIMATE.height;
      // "Above the box": the stack's bottom edge rests just above the box
      // being typed in ("Report" / "Conclusion").
      const level = anchor.getBoundingClientRect();
      const visible = visibleViewport();
      const top = Math.max(visible.top + 8, Math.min(level.top - height - 8, visible.bottom - height - 8));
      // Aligned to the editing box's end edge, clamped inside the visible area.
      const edge = anchor.getBoundingClientRect();
      const left = Math.max(visible.left + 8, Math.min(edge.right - width, visible.right - width - 8));
      setPosition((previous) =>
        previous && previous.left === left && previous.top === top ? previous : { left, top },
      );
    };
    update();
    window.addEventListener('scroll', update, true);
    window.addEventListener('resize', update);
    // The keyboard opening/closing changes the visual viewport (not the
    // layout size) under `overlays-content`: re-clamp the bar above the keys.
    const visual = window.visualViewport;
    visual?.addEventListener('resize', update);
    visual?.addEventListener('scroll', update);
    return () => {
      window.removeEventListener('scroll', update, true);
      window.removeEventListener('resize', update);
      visual?.removeEventListener('resize', update);
      visual?.removeEventListener('scroll', update);
    };
  });

  /** Starts a pointer drag from the grip: the bar follows the finger/pointer. */
  const beginDrag = (event: React.PointerEvent<HTMLButtonElement>): void => {
    event.preventDefault();
    const stack = stackRef.current;
    if (!stack) return;
    const rect = stack.getBoundingClientRect();
    dragOffset.current = { dx: event.clientX - rect.left, dy: event.clientY - rect.top };
    setManual(true);
    event.currentTarget.setPointerCapture?.(event.pointerId);
  };

  const moveDrag = (event: React.PointerEvent<HTMLButtonElement>): void => {
    const offset = dragOffset.current;
    if (!offset || typeof window === 'undefined') return;
    const width = stackRef.current?.offsetWidth || TOOLBAR_ESTIMATE.width;
    const height = stackRef.current?.offsetHeight || TOOLBAR_ESTIMATE.height;
    const visible = visibleViewport();
    const left = clamp(event.clientX - offset.dx, visible.left + 8, visible.right - width - 8);
    const top = clamp(event.clientY - offset.dy, visible.top + 8, visible.bottom - height - 8);
    setPosition((previous) =>
      previous && previous.left === left && previous.top === top ? previous : { left, top },
    );
  };

  const endDrag = (event: React.PointerEvent<HTMLButtonElement>): void => {
    if (dragOffset.current === null) return;
    dragOffset.current = null;
    event.currentTarget.releasePointerCapture?.(event.pointerId);
  };

  if (!anchor || typeof document === 'undefined') return null;

  // A press anywhere on the bar (a button, its icon, the suggestions strip, the
  // empty gap between two buttons) must never move the keyboard focus: the
  // box being edited keeps its focus, its caret and therefore this bar. A tap
  // has no «next focus», so a box that did lose focus to the tap takes it back
  // a moment later.
  const keepEditorFocus = (event: React.SyntheticEvent): void => {
    event.preventDefault();
  };
  const restoreEditorFocus = (): void => {
    window.setTimeout(() => {
      // A tap on a button of the bar can leave the focus nowhere: the box that
      // is being edited takes it straight back, caret included.
      const focused = document.activeElement;
      if (focused instanceof HTMLElement && focused.isContentEditable) return;
      const editable = anchor instanceof HTMLElement && anchor.isContentEditable ? anchor : null;
      editable?.focus({ preventScroll: true });
    }, 0);
  };

  const formatButtons: {
    action: FormatAction;
    label: string;
    content: JSX.Element;
    active?: boolean;
    modifier: string;
  }[] = [
    {
      action: 'bold',
      label: t('formatBold', language),
      content: <strong>B</strong>,
      active: format.bold,
      modifier: 'is-bold',
    },
    {
      action: 'underline',
      label: t('formatUnderline', language),
      content: <span style={{ textDecoration: 'underline' }}>U</span>,
      active: format.underline,
      modifier: 'is-underline',
    },
    {
      action: 'grow',
      label: t('formatEnlarge', language),
      content: (
        <span>
          A<sup>+</sup>
        </span>
      ),
      active: format.scale > 1,
      modifier: 'is-size is-grow',
    },
    {
      action: 'shrink',
      label: t('formatShrink', language),
      content: (
        <span className="shrink-glyph">
          A<sup>−</sup>
        </span>
      ),
      modifier: 'is-size is-shrink',
    },
    {
      action: 'clear',
      label: t('formatClear', language),
      content: (
        <span>
          A<sub>⌫</sub>
        </span>
      ),
      modifier: 'is-clear',
    },
  ];

  const editButtons: {
    action: EditAction;
    label: string;
    content: JSX.Element;
  }[] = [
    {
      action: 'cut',
      label: t('formatCut', language),
      content: (
        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" aria-hidden="true">
          <circle cx="6" cy="6" r="2.6" />
          <circle cx="6" cy="18" r="2.6" />
          <path strokeLinecap="round" d="M8.2 7.6 20 19M20 5 8.2 16.4" />
        </svg>
      ),
    },
    {
      action: 'copy',
      label: t('formatCopy', language),
      content: (
        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" aria-hidden="true">
          <rect x="9" y="9" width="11" height="11" rx="2" />
          <path d="M5 15V6a2 2 0 0 1 2-2h9" strokeLinecap="round" />
        </svg>
      ),
    },
    {
      action: 'paste',
      label: t('formatPaste', language),
      content: (
        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" aria-hidden="true">
          <rect x="6" y="4" width="12" height="16" rx="2" />
          <path d="M9 4.5h6v2.5H9z" />
          <path strokeLinecap="round" d="M9 12h6M9 15.5h4" />
        </svg>
      ),
    },
  ];

  return createPortal(
    <div
      ref={stackRef}
      className="editor-float-stack"
      {...{ [EDITING_BAR_ATTRIBUTE]: '' }}
      style={{
        left: position?.left ?? 0,
        top: position?.top ?? 0,
        visibility: position ? 'visible' : 'hidden',
      }}
      // A press anywhere on the bar (a button, its icon, the suggestions strip,
      // the gap between two buttons) must never move the keyboard focus: the
      // box being edited keeps its focus, its caret and therefore this bar.
      // A tap has no «next focus», so a box that did lose focus to the tap
      // takes it back a moment later.
      onPointerDownCapture={keepEditorFocus}
      onMouseDownCapture={keepEditorFocus}
      onPointerDown={keepEditorFocus}
      onMouseDown={keepEditorFocus}
      onClickCapture={restoreEditorFocus}
    >
      <div
        className="format-toolbar"
        role="toolbar"
        aria-label={t('formatting', language)}
        // The editor must keep its selection while a button is pressed.
        onMouseDown={(event) => event.preventDefault()}
      >
        {/* Drag grip: pick the bar up and park it anywhere on the screen. */}
        <button
          type="button"
          className="format-button is-drag"
          aria-label={t('formatDrag', language)}
          title={t('formatDrag', language)}
          onPointerDown={beginDrag}
          onPointerMove={moveDrag}
          onPointerUp={endDrag}
          onPointerCancel={endDrag}
        >
          <svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">
            <circle cx="9" cy="6" r="1.6" />
            <circle cx="15" cy="6" r="1.6" />
            <circle cx="9" cy="12" r="1.6" />
            <circle cx="15" cy="12" r="1.6" />
            <circle cx="9" cy="18" r="1.6" />
            <circle cx="15" cy="18" r="1.6" />
          </svg>
        </button>
        <span className="format-divider" aria-hidden="true" />
        {editButtons.map((button) => (
          <button
            key={button.action}
            type="button"
            className={`format-button is-clip is-${button.action}`}
            aria-label={button.label}
            title={button.label}
            onClick={() => onEditAction?.(button.action)}
          >
            {button.content}
          </button>
        ))}
        <span className="format-divider" aria-hidden="true" />
        {formatButtons.map((button) => (
          <button
            key={button.action}
            type="button"
            className={`format-button ${button.modifier}${button.active ? ' is-active' : ''}`}
            aria-label={button.label}
            aria-pressed={button.active}
            title={button.label}
            onClick={() => onAction(button.action)}
          >
            {button.content}
          </button>
        ))}
        {/* The dismiss ✕ owns the final slot: nothing can ever cover it. */}
        {onDismiss ? (
          <>
            <span className="format-divider" aria-hidden="true" />
            <button
              type="button"
              className="format-button is-dismiss"
              aria-label={t('formatDismiss', language)}
              title={t('formatDismiss', language)}
              onClick={onDismiss}
            >
              <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.9" aria-hidden="true">
                <path strokeLinecap="round" d="m7 7 10 10M17 7 7 17" />
              </svg>
            </button>
          </>
        ) : null}
      </div>
      {suggestions.length > 0 && onSuggestion ? (
        <div
          className="suggestion-bar"
          role="listbox"
          aria-label={t('suggestions', language)}
          // A word is chosen without taking the keyboard focus away from the
          // box: the box, its caret and this bar all stay exactly as they are.
          onMouseDown={(event) => event.preventDefault()}
          onPointerDown={(event) => event.preventDefault()}
        >
          {suggestions.map((suggestion) => (
            <button
              key={suggestion.word}
              type="button"
              role="option"
              aria-selected="false"
              className="suggestion-chip"
              onClick={() => onSuggestion(suggestion.word)}
            >
              {suggestion.word}
            </button>
          ))}
        </div>
      ) : null}
    </div>,
    document.body,
  );
}
