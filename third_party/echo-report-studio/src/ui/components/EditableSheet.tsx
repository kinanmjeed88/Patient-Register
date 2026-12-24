import { TEXT_INPUT_GUARD, usePatientName } from '@/ui/hooks/usePatientName';
import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from 'react';
import type { EchoReport } from '@/core/report';
import type { ClinicProfile } from '@/core/clinic';
import { DEFAULT_CLINIC_PROFILE } from '@/core/clinic';
import { narrativeRichText, type NarrativeKey } from '@/core/narrative';
import type { RichText } from '@/core/richText';
import {
  NarrativeFormattingBar,
  RichTextEditor,
  type NarrativeEditorSession,
  type RichTextEditorHandle,
} from '@/ui/components/RichTextEditor';
import { paintTemplate } from '@/core/template/paint';
import { templateLayout } from '@/core/template/layout';
import {
  hotspotValue,
  resizeBoxes,
  templateHotspots,
  type HotspotKey,
  type ResizableBoxKey,
} from '@/core/template/hotspots';
import {
  ENTRY_SIZE_PT,
  RESIZE,
  TEMPLATE_HEIGHT,
  TEMPLATE_WIDTH,
  printPixels,
} from '@/core/template/geometry';
import { clinicImageCache, subscribeToClinicImages } from '@/services/clinicImage';
import type { WordAssist } from '@/ui/hooks/useLexicon';
import type { Language } from '@/ui/i18n';

const EDITOR_FONT_PX = 16;
export interface BoxHeights {
  readonly report: number;
  readonly conclusion: number;
}

/** Sets the CSS custom properties every cell and text box is sized from. */
type SheetVars = React.CSSProperties & Record<`--${string}`, string>;

export interface SheetCanvasProps {
  readonly report: EchoReport;
  readonly boxHeights: BoxHeights;
  /** Doctor / clinic identity block printed at the top of the page. */
  readonly clinic?: ClinicProfile;
  /**
   * `false` skips the values the clinician is currently typing over (the sheet
   * is being edited in place): the transparent inputs already show them, and
   * painting both would double-print values and hide text under the caret.
   */
  readonly paintCellValues?: boolean;
  /** `false` skips the two narrative bodies for the same reason. */
  readonly paintNarrative?: boolean;
}

/**
 * The printed sheet itself: painted once at the template's native resolution and
 * scaled by CSS, so it stays sharp at every zoom level and identical to export.
 *
 * A logo is decoded asynchronously, so the canvas subscribes to the image cache
 * and repaints exactly once when the picture becomes available.
 */
export function SheetCanvas({
  report,
  boxHeights,
  clinic,
  paintCellValues = true,
  paintNarrative = true,
}: SheetCanvasProps): JSX.Element {
  const canvasRef = useRef<HTMLCanvasElement | null>(null);
  const [logoRevision, setLogoRevision] = useState(0);

  useEffect(() => subscribeToClinicImages(() => setLogoRevision((value) => value + 1)), []);

  useEffect(() => {
    const canvas = canvasRef.current;
    if (!canvas) return;
    const layout = templateLayout(
      {
        ...report,
        // Blanking the text the inputs already show keeps the page free of
        // double-printed values while it is being edited.
        findings: paintCellValues
          ? report.findings
          : report.findings.map((finding) => ({ ...finding, value: '' })),
        reportText: paintNarrative ? report.reportText : '',
        conclusion: paintNarrative ? report.conclusion : '',
        // Formatting belongs to the text: a blanked box prints no spans either.
        narrativeFormat: paintNarrative ? report.narrativeFormat : null,
      },
      { boxHeights, clinic, hidePatientValues: !paintCellValues },
    );
    canvas.width = layout.width;
    canvas.height = layout.height;
    const context = canvas.getContext('2d');
    if (!context) return;
    paintTemplate(context as never, layout, { scale: 1, images: clinicImageCache() });
  }, [boxHeights, clinic, logoRevision, paintCellValues, paintNarrative, report]);

  return <canvas ref={canvasRef} className="sheet-canvas" aria-hidden="true" />;
}

export interface EditableSheetProps {
  readonly report: EchoReport;
  readonly language: Language;
  readonly boxHeights: BoxHeights;
  readonly clinic?: ClinicProfile;
  /**
   * `true` shows the resize handles and the fill-in hint (the "write on the
   * page" workspace). `false` is the clean page: the sheet and its inputs only.
   */
  readonly chrome?: boolean;
  readonly onBoxHeightsChange: (next: BoxHeights) => void;
  readonly onPatientChange: (patch: {
    name?: string;
    age?: string;
    referredBy?: string;
    studyDate?: string;
  }) => void;
  readonly onFindingChange: (fieldId: string, value: string) => void;
  /** Formatted narrative edits; scoped to the Report and Conclusion boxes. */
  readonly onNarrativeChange: (key: NarrativeKey, next: RichText) => void;
  /** Learned-word suggestions for the two narrative editors. */
  readonly wordAssist?: WordAssist;
}

/**
 * "Fill in the page itself" mode.
 *
 * The template is painted onto a canvas at its native resolution and transparent
 * inputs are positioned exactly over its cells, so the clinician types straight
 * onto the sheet. Each entry follows its own writing direction.
 *
 * The canvas deliberately paints *no* value or narrative text here: the inputs
 * are the single renderer of what is being typed. That removes the two failure
 * modes of the previous overlay — a Latin-only font falling back to tofu for
 * Arabic, and a value painted twice (once by the canvas, once by the input) so
 * that one copy hid the other.
 */
export function EditableSheet(props: EditableSheetProps): JSX.Element {
  const {
    report,
    language,
    boxHeights,
    clinic,
    chrome = true,
    onBoxHeightsChange,
    onPatientChange,
    onFindingChange,
    onNarrativeChange,
    wordAssist,
  } = props;

  const nameProps = usePatientName(report.patient.name);
  const frameRef = useRef<HTMLDivElement>(null);
  // ONE editing bar for the two narrative boxes (see NarrativeFormattingBar).
  // The sheet owns the session and `activeBox` is the single source of truth
  // for «the bar is open»: the boxes only report that they are being edited, so
  // nothing the clinician does while typing, selecting or pressing a button of
  // the bar can take the bar away between two presses.
  const sessionBoxes = useRef(new Set<RichTextEditorHandle>());
  const [activeBox, setActiveBox] = useState<RichTextEditorHandle | null>(null);
  const [pasteBoxOpen, setPasteBoxOpen] = useState(false);
  const session = useMemo<NarrativeEditorSession>(
    () => ({
      active: activeBox,
      pasteBoxOpen,
      owns: (handle) => handle !== null && sessionBoxes.current.has(handle),
      begin: (handle) => {
        sessionBoxes.current.add(handle);
        if (activeBox !== handle) setPasteBoxOpen(false);
        setActiveBox(handle);
      },
      end: (handle) => {
        // The box is taken off the page: the bar goes with it, unless the other
        // box took the editing over in the meantime.
        sessionBoxes.current.delete(handle);
        if (activeBox === handle) {
          setActiveBox(null);
          setPasteBoxOpen(false);
        }
      },
      leave: (handle) => {
        // The keyboard focus left the box for something else on the page. The
        // bar closes — unless the box took the focus back in the meantime, or
        // the other box is the one being edited now.
        if (handle.active() || activeBox !== handle) return;
        setActiveBox(null);
        setPasteBoxOpen(false);
      },
      dismiss: () => {
        setActiveBox(null);
        setPasteBoxOpen(false);
      },
      setPasteBoxOpen,
    }),
    // `activeBox` and `pasteBoxOpen` are read while the sheet renders; every
    // change of either of them re-renders the bar with the new answer.
    [activeBox, pasteBoxOpen],
  );
  // Fit the WHOLE A4 sheet inside the editor viewport (the area between the
  // top bar and the action bar): never wider than the viewport, and never
  // taller than it either. On tall/narrow screens the width decides; on
  // wide/short ones the height does. There is deliberately no pinch zoom —
  // the sheet always stays at this fit size, so it can never slide under or
  // over the bars. The viewport (`.editor-page`) has a definite height from
  // the fixed editor layout, and observing IT (not the frame) avoids a
  // feedback loop: the frame size follows the viewport, never the reverse.
  useLayoutEffect(() => {
    const frame = frameRef.current;
    const viewport = frame?.parentElement;
    if (!frame || !viewport || typeof ResizeObserver === 'undefined') return;
    // Match the printed line lengths while retaining a native 16px editing font.
    const paperWidth = (TEMPLATE_WIDTH * EDITOR_FONT_PX) / printPixels(ENTRY_SIZE_PT);
    const fit = (width: number, height: number) => {
      if (width <= 0) return;
      const fitWidth = height > 0 ? Math.min(width, (height * TEMPLATE_WIDTH) / TEMPLATE_HEIGHT) : width;
      if (fitWidth <= 0) return;
      frame.style.width = `${fitWidth}px`;
      frame.style.setProperty('--paper-width', `${paperWidth}px`);
      frame.style.setProperty('--paper-scale', String(fitWidth / paperWidth));
    };
    const bounds = viewport.getBoundingClientRect();
    fit(bounds.width, bounds.height);
    const observer = new ResizeObserver((entries) => {
      for (const entry of entries) fit(entry.contentRect.width, entry.contentRect.height);
    });
    observer.observe(viewport);
    return () => observer.disconnect();
  }, []);
  const pageRef = useRef<HTMLDivElement | null>(null);
  const dragState = useRef<{ key: ResizableBoxKey; startY: number; startHeight: number } | null>(null);

  const [dragging, setDragging] = useState<ResizableBoxKey | null>(null);

  const findings = useMemo(
    () => new Map(report.findings.map((finding) => [finding.fieldId, finding.value])),
    [report.findings],
  );
  const hotspots = useMemo(
    () => templateHotspots({ boxHeights, studyDate: report.patient.studyDate }),
    [boxHeights, report.patient.studyDate],
  );

  // ------------------------------------------------------------- resizing
  const startDrag = useCallback(
    (key: ResizableBoxKey, event: React.PointerEvent<HTMLDivElement>) => {
      if (!event.isPrimary && event.pointerType === 'touch') return;
      event.preventDefault();
      (event.currentTarget as HTMLElement).setPointerCapture?.(event.pointerId);
      dragState.current = { key, startY: event.clientY, startHeight: boxHeights[key] };
      setDragging(key);
    },
    [boxHeights],
  );

  const onPointerMove = useCallback(
    (event: React.PointerEvent<HTMLDivElement>) => {
      const state = dragState.current;
      if (!state) return;
      const page = pageRef.current;
      if (!page) return;
      // Falls back to author units when the sheet has not been laid out yet.
      const displayWidth = page.getBoundingClientRect().width || TEMPLATE_WIDTH;
      const deltaAuthor = ((event.clientY - state.startY) / displayWidth) * TEMPLATE_WIDTH;
      const next = resizeBoxes(boxHeights, state.key, state.startHeight + deltaAuthor);
      if (next[state.key] !== boxHeights[state.key]) onBoxHeightsChange(next);
    },
    [boxHeights, onBoxHeightsChange],
  );

  const endDrag = useCallback(() => {
    dragState.current = null;
    setDragging(null);
  }, []);

  const nudge = useCallback(
    (key: ResizableBoxKey, delta: number) => {
      const next = resizeBoxes(boxHeights, key, boxHeights[key] + delta);
      if (next[key] !== boxHeights[key]) onBoxHeightsChange(next);
    },
    [boxHeights, onBoxHeightsChange],
  );

  // --------------------------------------------------------------- editing
  const setCell = useCallback(
    (key: HotspotKey, value: string) => {
      if (key.startsWith('field.')) {
        onFindingChange(key.slice('field.'.length), value);
        return;
      }
      if (key === 'patient.name') onPatientChange({ name: value });
      else if (key === 'patient.age') onPatientChange({ age: value });
      else if (key === 'patient.referredBy') onPatientChange({ referredBy: value });
      else if (key === 'patient.studyDate') onPatientChange({ studyDate: value });
    },
    [onFindingChange, onPatientChange],
  );

  // One reader for both layers: the printed value and the input agree by
  // construction (`hotspotValue` is the same helper the painter uses).
  const cellValue = (key: HotspotKey): string => hotspotValue(key, report.patient, findings);

  const textStyle = (box: { x: number; y: number; width: number; height: number }): SheetVars => ({
    left: `${(box.x / TEMPLATE_WIDTH) * 100}%`,
    top: `${(box.y / hotspots.pageHeight) * 100}%`,
    width: `${(box.width / TEMPLATE_WIDTH) * 100}%`,
    height: `${(box.height / hotspots.pageHeight) * 100}%`,
  });

  return (
    <div
      className="sheet-frame"
      ref={frameRef}
      style={{ aspectRatio: `${TEMPLATE_WIDTH} / ${hotspots.pageHeight}` }}
    >
      <div
        ref={pageRef}
        className={`sheet${dragging ? ' is-resizing' : ''}`}
        data-page-size="a4"
        style={
          {
            '--cell-font': `${EDITOR_FONT_PX}px`,
            aspectRatio: `${TEMPLATE_WIDTH} / ${hotspots.pageHeight}`,
          } as SheetVars
        }
        onPointerMove={onPointerMove}
        onPointerUp={endDrag}
        onPointerCancel={endDrag}
      >
        <SheetCanvas
          report={report}
          boxHeights={boxHeights}
          clinic={clinic ?? DEFAULT_CLINIC_PROFILE}
          paintCellValues={false}
          paintNarrative={false}
        />

        {hotspots.cells.map((cell) => {
          const value = cellValue(cell.key);
          const showUnit = cell.unit && value.trim() && !value.trimEnd().endsWith(cell.unit);
          return (
            <div key={cell.key} className="sheet-entry" style={textStyle(cell.box)}>
              <input
                className={`sheet-cell align-${cell.align}${cell.kind === 'parameter' ? ' is-parameter' : ''}`}
                {...TEXT_INPUT_GUARD}
                {...(cell.key === 'patient.name' ? nameProps : {})}
                value={value}
                aria-label={cell.label}
                style={cell.key === 'patient.age' ? { textAlign: 'right' } : undefined}
                inputMode={cell.key === 'patient.age' ? 'numeric' : 'text'}
                // `dir="auto"` lets the browser derive the paragraph direction from the
                // first strong character, so Arabic, Latin and digits all behave the
                // same way as the printed sheet instead of being forced LTR.
                dir="auto"
                data-kind={cell.kind}
                // Keep the ISO date intact across editor modes.
                type={cell.key === 'patient.studyDate' ? 'date' : 'text'}
                onChange={(event) => setCell(cell.key, event.currentTarget.value)}
                onBlur={
                  cell.key === 'patient.name'
                    ? (event) => setCell(cell.key, event.currentTarget.value)
                    : undefined
                }
              />
              {showUnit && <span dir="ltr">{cell.unit}</span>}
            </div>
          );
        })}

        <RichTextEditor
          className="sheet-text"
          style={textStyle(hotspots.boxes.report)}
          value={narrativeRichText(report, 'report')}
          language={language}
          session={session}
          wordAssist={wordAssist}
          ariaLabel={language === 'ar' ? 'التقرير' : 'Report'}
          placeholder={language === 'ar' ? 'اكتب التقرير هنا…' : 'Type the report here…'}
          onChange={(next) => onNarrativeChange('report', next)}
        />

        <RichTextEditor
          className="sheet-text"
          style={textStyle(hotspots.boxes.conclusion)}
          value={narrativeRichText(report, 'conclusion')}
          language={language}
          session={session}
          wordAssist={wordAssist}
          ariaLabel={language === 'ar' ? 'الاستنتاج' : 'Conclusion'}
          placeholder={language === 'ar' ? 'الاستنتاج…' : 'Conclusion…'}
          onChange={(next) => onNarrativeChange('conclusion', next)}
        />

        {chrome
          ? hotspots.handles.map((handle) => (
              <div
                key={handle.key}
                className={`sheet-resize${dragging === handle.key ? ' is-active' : ''}`}
                style={{
                  left: `${(handle.box.x / TEMPLATE_WIDTH) * 100}%`,
                  top: `${((handle.box.y + RESIZE.handleHeight / 2) / hotspots.pageHeight) * 100}%`,
                  width: `${(handle.box.width / TEMPLATE_WIDTH) * 100}%`,
                }}
                role="separator"
                aria-orientation="horizontal"
                aria-label={
                  language === 'ar'
                    ? `تغيير ارتفاع ${handle.key === 'report' ? 'التقرير' : 'الاستنتاج'}`
                    : `Resize ${handle.key} area`
                }
                aria-valuenow={Math.round(handle.height)}
                aria-valuemin={handle.minHeight}
                aria-valuemax={handle.maxHeight}
                tabIndex={0}
                onPointerDown={(event) => startDrag(handle.key, event)}
                onKeyDown={(event) => {
                  if (event.key !== 'ArrowUp' && event.key !== 'ArrowDown') return;
                  event.preventDefault();
                  const step = event.shiftKey ? RESIZE.pageStep : RESIZE.step;
                  nudge(handle.key, event.key === 'ArrowDown' ? step : -step);
                }}
              >
                <span className="sheet-resize-grip" aria-hidden="true" />
              </div>
            ))
          : null}
      </div>

      {/* The editing bar of the two narrative boxes. It is rendered OUTSIDE the
          paper on purpose: the sheet is CSS-scaled to fit the window, and a bar
          inside it would be scaled — and blurred — along with the text. */}
      <NarrativeFormattingBar session={session} language={language} />
    </div>
  );
}
