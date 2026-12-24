import { useArabicSelection } from '@/ui/hooks/useArabicSelection';
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { setNarrativeRichText, type NarrativeKey } from '@/core/narrative';
import type { RichText } from '@/core/richText';
import { useLexicon } from '@/ui/hooks/useLexicon';
import { isPatientReady, type PatientInfo } from '@/core/report';
import {
  sendReportToPatientRegister,
  normaliseBridgePatientName,
  type PatientRegisterPatientContext,
} from '@/platform/patientRegisterBridge';
import { fitNarratives } from '@/core/template/layout';
import { NARRATIVE_BOXES } from '@/core/template/geometry';
import { getPlatform, readPatientRegisterHost, usesWindowsEditorLayout } from '@/platform';
import { useStudio } from '@/ui/hooks/useStudio';
import { useAppUpdate } from '@/ui/hooks/useAppUpdate';
import { useRuntimeVersion } from '@/ui/hooks/useRuntimeVersion';
import { ArchiveView } from '@/ui/components/ArchiveView';
import { EditableSheet, type BoxHeights } from '@/ui/components/EditableSheet';
import { SheetPreview } from '@/ui/components/SheetPreview';
import { SettingsPanel } from '@/ui/components/SettingsPanel';
import { AppMark } from '@/ui/components/AppMark';
import { SearchIcon } from '@/ui/components/SearchIcon';
import { isRtl, t } from '@/ui/i18n';

type View = 'archive' | 'editor' | 'settings';

const DEFAULT_BOX_HEIGHTS: BoxHeights = {
  report: NARRATIVE_BOXES.report.height,
  conclusion: NARRATIVE_BOXES.conclusion.height,
};

export function App(): JSX.Element {
  const platform = useMemo(() => getPlatform(), []);
  // The side-rail editor (every control in one side column, the sheet in the
  // rest of the window) is for the WINDOWS program only. The owner of the app
  // asked for exactly that on 2026-12-24 («التعديل الأخير يخص برنامج الوندوز
  // فقط الاندرويد يبقى كما هو»): Android keeps the editor it had before the
  // rail — horizontal top bar plus horizontal action bar above the sheet.
  // The rule and its reasons live in `usesWindowsEditorLayout`: the Electron
  // desktop build, or the Patient Register Windows shell, whose loopback
  // server marks this page with `data-patient-register-platform="windows"`.
  const windowsEditorLayout = usesWindowsEditorLayout({
    platformKind: platform.kind,
    hostMarker: readPatientRegisterHost(),
  });
  const { state, actions } = useStudio({ platform });
  const language = state.settings.language;
  const rtl = isRtl(language);
  useArabicSelection();
  // One shared, learned vocabulary for both narrative editors.
  const wordAssist = useLexicon();
  const [searchOpen, setSearchOpen] = useState(false);
  const [noticeOpen, setNoticeOpen] = useState(false);
  const [noticeMessage, setNoticeMessage] = useState<string | null>(null);
  // The question the app is asking («leave without saving?»): answered in the
  // app's own dialog, never by `window.confirm` (see `ConfirmationDialog`).
  const [question, setQuestion] = useState<{ message: string; action: () => void } | null>(null);
  const [patientContext, setPatientContext] = useState<PatientRegisterPatientContext | null>(null);
  const handledContext = useRef<string | null>(null);
  const [view, setView] = useState<View>('archive');
  // The archive's «open this report» action while that very report is the one
  // already open: switching the key makes the editor effect below run again.
  const [openRequest, setOpenRequest] = useState<{ id: string } | null>(null);
  const runtimeVersion = useRuntimeVersion(platform);
  const update = useAppUpdate({
    platformKind: platform.kind,
    currentVersion: runtimeVersion,
    language,
  });

  const report = state.activeReport;
  const reportId = report?.id;
  const boxHeights: BoxHeights = report
    ? fitNarratives(report, report.boxHeights ?? DEFAULT_BOX_HEIGHTS)
    : DEFAULT_BOX_HEIGHTS;

  useEffect(() => {
    document.documentElement.lang = language;
    document.documentElement.dir = rtl ? 'rtl' : 'ltr';
  }, [language, rtl]);

  useEffect(() => {
    const receivePatientContext = (event: Event) => {
      const detail = (event as CustomEvent<PatientRegisterPatientContext>).detail;
      if (detail?.patientId && detail.patient?.name?.trim()) setPatientContext(detail);
    };
    const openEchoReport = (event: Event) => {
      const detail = (event as CustomEvent<{ reportId?: string }>).detail;
      if (detail?.reportId) {
        actions.openReport(detail.reportId);
        setView('editor');
      }
    };
    window.addEventListener('patient-register-context', receivePatientContext);
    window.addEventListener('patient-register-open-report', openEchoReport);
    return () => {
      window.removeEventListener('patient-register-context', receivePatientContext);
      window.removeEventListener('patient-register-open-report', openEchoReport);
    };
  }, [actions]);

  useEffect(() => {
    if (!patientContext || state.busy) return;
    const key = `${patientContext.patientId}:${normaliseBridgePatientName(patientContext.patient.name)}`;
    if (handledContext.current === key) return;
    handledContext.current = key;

    const patientKey = normaliseBridgePatientName(patientContext.patient.name);
    const matches = state.reports
      .filter((item) => normaliseBridgePatientName(item.patient.name) === patientKey)
      .sort((a, b) => b.patient.studyDate.localeCompare(a.patient.studyDate));
    const latest = matches[0];
    if (latest) {
      void sendReportToPatientRegister('echoReportFound', latest);
      return;
    }

    actions.createReport(patientContext.patient);
    setView('editor');
  }, [actions, patientContext, state.busy, state.reports]);

  useEffect(() => {
    // A report that is open (just opened from the archive, duplicated, created
    // from the patient's file) is edited in the editor. Clicking the report
    // that is already open in the archive opens the editor for it too.
    if (reportId || openRequest) setView('editor');
  }, [openRequest, reportId]);

  const dismissToast = actions.dismissToast;
  const toastId = state.toast?.id;
  useEffect(() => {
    if (toastId === undefined) return;
    const timer = setTimeout(dismissToast, 6500);
    return () => clearTimeout(timer);
  }, [dismissToast, toastId]);

  // ------------------------------------------------------------- callbacks
  const patchReport = actions.patchReport;

  const updatePatient = useCallback(
    (patch: Partial<PatientInfo>) => {
      patchReport((current) => ({ ...current, patient: { ...current.patient, ...patch } }));
    },
    [patchReport],
  );

  const updateNarrative = useCallback(
    (key: NarrativeKey, next: RichText) => {
      patchReport((current) => setNarrativeRichText(current, key, next));
    },
    [patchReport],
  );

  const updateFindingValue = useCallback(
    (fieldId: string, value: string) => {
      patchReport((current) => {
        const exists = current.findings.some((finding) => finding.fieldId === fieldId);
        const findings = exists
          ? current.findings.map((finding) => (finding.fieldId === fieldId ? { ...finding, value } : finding))
          : [...current.findings, { fieldId, value, note: '' }];
        return { ...current, findings };
      });
    },
    [patchReport],
  );

  const updateBoxHeights = useCallback(
    (next: BoxHeights) => {
      patchReport((current) => ({ ...current, boxHeights: next }));
    },
    [patchReport],
  );

  const handleSaveToPatient = useCallback(async () => {
    if (!report || !patientContext) return;
    if (
      normaliseBridgePatientName(report.patient.name) !==
      normaliseBridgePatientName(patientContext.patient.name)
    ) {
      setNoticeMessage(
        language === 'ar'
          ? 'اسم التقرير لا يطابق المريض المحدد؛ لم يُرسل التقرير.'
          : 'The report name does not match the selected patient; nothing was sent.',
      );
      setNoticeOpen(true);
      return;
    }
    if (!report.conclusion.trim()) {
      setNoticeMessage(
        language === 'ar'
          ? 'اكتب الخلاصة قبل إرسالها إلى ملف المريض.'
          : 'Enter a conclusion before sending it to the patient file.',
      );
      setNoticeOpen(true);
      return;
    }
    if (await actions.saveReport({ silent: true })) {
      await sendReportToPatientRegister('echoReportSaved', report);
    }
  }, [actions, language, patientContext, report]);

  const handleNew = useCallback(() => {
    actions.createReport();
    setView('editor');
  }, [actions]);

  const handleOpen = useCallback(
    (id: string) => {
      if (id !== reportId) actions.openReport(id);
      else setOpenRequest({ id });
      setView('editor');
    },
    [actions, reportId],
  );

  // What «New report» and «open a saved report» do with the report that is on
  // screen — done only once the clinician has said OK to it. Both actions are
  // reached from the archive and from the Windows side rail, where the report
  // on screen may still hold unsaved changes: they are never dropped silently.
  const requestNewReport = useCallback(() => {
    if (!report) {
      handleNew();
      return;
    }
    // A report is on screen: the clinician is asked first — in the app's own
    // dialog, which looks the same in the Windows program, on Android and in a
    // browser — and nothing is replaced or dropped until «OK» is pressed.
    setQuestion({
      message: state.dirty ? t('confirmLeave', language) : t('confirmNewReport', language),
      action: () => {
        if (!state.dirty) {
          handleNew();
          return;
        }
        // The unsaved report is left behind: the screen changes, and the
        // clinician is told in words that it was closed without being saved.
        actions.createReport();
        actions.dismissToast();
        actions.notifyToast('info', 'draftClosed');
      },
    });
  }, [actions, handleNew, language, report, state.dirty]);

  const requestOpenReport = useCallback(
    (id: string) => {
      if (id === reportId || !state.dirty) {
        handleOpen(id);
        return;
      }
      setQuestion({ message: t('confirmLeave', language), action: () => handleOpen(id) });
    },
    [handleOpen, language, reportId, state.dirty],
  );

  const leaveEditor = useCallback(() => {
    actions.closeReport();
    setView('archive');
  }, [actions]);

  const handleBack = useCallback(() => {
    // Unsaved work is never dropped silently: the clinician is asked first,
    // in the app (the Windows WebView does not always show `window.confirm`).
    if (state.dirty) {
      setQuestion({
        message: t('confirmLeave', language),
        action: leaveEditor,
      });
      return;
    }
    leaveEditor();
  }, [language, leaveEditor, state.dirty]);

  /**
   * Identity gate: printing and exporting need the patient's name and age on
   * the page first. The buttons stay pressable — pressing them too early opens
   * an in-app alert that says exactly what is missing, then stops.
   */
  const ensurePatientReady = useCallback((): boolean => {
    if (report && isPatientReady(report.patient)) return true;
    setNoticeOpen(true);
    return false;
  }, [report]);

  const handleExportImage = useCallback(() => {
    if (!ensurePatientReady()) return;
    // Exporting saves the report automatically — there is no separate save step.
    void actions.exportImage();
  }, [actions, ensurePatientReady]);

  const handlePrint = useCallback(() => {
    if (!ensurePatientReady()) return;
    // printReport saves the record, then opens the system print dialog.
    void actions.printReport();
  }, [actions, ensurePatientReady]);

  // One editor action group, two presentations: the vertical labelled stack in
  // the Windows side rail, or the previous horizontal icon row above the sheet
  // on Android and in the browser.
  const editorActions = report ? (
    <ActionBar
      variant={windowsEditorLayout ? 'rail' : 'bar'}
      language={language}
      dirty={state.dirty}
      busy={state.busy}
      imageScale={state.settings.imageScale}
      onBack={handleBack}
      onExportImage={handleExportImage}
      onPrint={handlePrint}
      onSaveToPatient={patientContext ? handleSaveToPatient : undefined}
    />
  ) : null;

  // The brand / tools / primary-navigation pieces are shared verbatim by the
  // normal top bar and by the Windows editor's side rail (see `.editor-rail`).
  // Everywhere else the editor keeps the horizontal top bar, so these pieces
  // render there exactly as before.
  const brand = (
    <div className="brand">
      <span className="brand-mark" aria-hidden="true">
        <AppMark />
      </span>
      <div className="brand-text">
        <strong>{t('appName', language)}</strong>
        <span>{t('doctorName', language)}</span>
      </div>
    </div>
  );
  const headerTools = (
    <div className="header-tools">
      <button
        type="button"
        className="nav-button icon-button"
        aria-label={t('search', language)}
        aria-expanded={searchOpen && view === 'archive'}
        onClick={() => {
          const open = !searchOpen || view !== 'archive';
          setSearchOpen(open);
          setView('archive');
          if (!open) actions.setQuery('');
        }}
      >
        <SearchIcon />
      </button>
      <button
        type="button"
        className={`nav-button icon-button${view === 'settings' ? ' is-active' : ''}`}
        aria-label={t('settings', language)}
        onClick={() => setView('settings')}
      >
        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" aria-hidden="true">
          <circle cx="12" cy="12" r="3.3" />
          <path
            strokeLinejoin="round"
            d="M9.5 3.5 10 2h4l.5 1.5.6 1.3 1.7.9 2.8-.3 2 3.4-1.8 2.2v2l1.8 2.2-2 3.4-2.8-.3-1.7.9-.6 1.3L14 22h-4l-1.1-2.8-1.7-.9-2.8.3-2-3.4L4.2 13v-2L2.4 8.8l2-3.4 2.8.3 1.7-.9z"
          />
        </svg>
      </button>
    </div>
  );
  const resumeReport = useCallback(() => {
    setView('editor');
  }, []);
  const topNav = (
    <nav className="topnav" aria-label="primary">
      <button
        type="button"
        className={`nav-button${view === 'archive' ? ' is-active' : ''}`}
        onClick={() => setView('archive')}
      >
        {t('archive', language)}
      </button>
      {report && view !== 'editor' && (
        <button type="button" className="nav-button" onClick={resumeReport}>
          {language === 'ar' ? 'متابعة التقرير' : 'Resume report'}
        </button>
      )}
      <button type="button" className="button primary" onClick={handleNew}>
        {t('newReport', language)}
      </button>
    </nav>
  );

  return (
    <div
      className={
        view === 'editor'
          ? windowsEditorLayout
            ? 'app app-editor app-editor-windows'
            : 'app app-editor'
          : 'app'
      }
    >
      {view === 'editor' && windowsEditorLayout ? (
        <aside className="editor-rail" aria-label={language === 'ar' ? 'أدوات المحرر' : 'Editor tools'}>
          {brand}
          {headerTools}
          {editorActions}
          {topNav}
        </aside>
      ) : (
        <header className="topbar">
          {brand}
          {headerTools}
          {topNav}
        </header>
      )}
      {searchOpen && view === 'archive' && (
        <div className="searchbar">
          <SearchIcon />
          <input
            type="search"
            autoFocus
            onKeyDown={(event) => {
              if (event.key === 'Escape') {
                setSearchOpen(false);
                actions.setQuery('');
              }
            }}
            dir="auto"
            value={state.query}
            placeholder={t('searchPlaceholder', language)}
            aria-label={t('search', language)}
            onChange={(event) => actions.setQuery(event.target.value)}
          />
        </div>
      )}

      <main className={view === 'editor' ? 'main main-editor' : 'main'}>
        {view === 'archive' ? (
          <ArchiveView
            folders={state.folders}
            language={language}
            query={state.query}
            selectedPatientKey={state.selectedPatientKey}
            onSelectPatient={actions.selectPatient}
            onOpen={requestOpenReport}
            onRequestDelete={(id) =>
              setQuestion({
                message: t('confirmDelete', language),
                action: () => void actions.deleteReport(id),
              })
            }
            onDuplicate={(id) => {
              actions.duplicateReport(id);
              setView('editor');
            }}
            onNew={requestNewReport}
          />
        ) : null}

        {view === 'settings' ? (
          <SettingsPanel
            settings={state.settings}
            language={language}
            platformKind={platform.kind}
            appVersion={runtimeVersion}
            reportCount={state.reports.length}
            busy={state.busy}
            onChange={(patch) => void actions.updateSettings(patch)}
            onCreateBackup={() => void actions.createBackup()}
            onRestoreBackup={() => void actions.restoreBackup()}
            onCheckForUpdates={() => void update.check()}
          />
        ) : null}

        {view === 'editor' && report ? (
          // Windows: the sheet area only (every control is in the side rail).
          // Android/browser: the action bar row sits above the sheet, as before.
          <div className="editor">
            {!windowsEditorLayout ? editorActions : null}
            <div className="editor-grid">
              <div className="editor-page">
                <EditableSheet
                  report={report}
                  language={language}
                  boxHeights={boxHeights}
                  clinic={state.settings.clinic}
                  chrome
                  onBoxHeightsChange={updateBoxHeights}
                  onPatientChange={updatePatient}
                  onFindingChange={updateFindingValue}
                  onNarrativeChange={updateNarrative}
                  wordAssist={wordAssist}
                />
              </div>
            </div>

            {/*
              Print layer: the fully painted A4 page, hidden on screen and the
              only thing `window.print()` sends to the printer — identical to
              the exported sheet.
            */}
            <div className="print-sheet" aria-hidden="true">
              <SheetPreview report={report} boxHeights={boxHeights} clinic={state.settings.clinic} />
            </div>
          </div>
        ) : null}

        {view === 'editor' && !report ? (
          <div className="empty-state">
            <h2>{t('noReports', language)}</h2>
            <button type="button" className="button primary" onClick={handleNew}>
              {t('newReport', language)}
            </button>
          </div>
        ) : null}
      </main>

      {update.update ? (
        <div className="update-overlay" role="dialog" aria-modal="true" aria-labelledby="update-title">
          <section className="update-dialog">
            <h2 id="update-title">{language === 'ar' ? 'يتوفر تحديث جديد' : 'Update available'}</h2>
            <p>
              {language === 'ar' ? 'الإصدار الجديد:' : 'New version:'}{' '}
              <strong>{update.update.version}</strong>
            </p>
            <p>
              {update.update.kind === 'android'
                ? language === 'ar'
                  ? 'سيُنزّل التطبيق ملف التحديث داخلياً، ثم يعرض Android شاشة التثبيت. وافق هناك لإكمال التحديث.'
                  : 'The APK downloads inside the app. Android then shows its secure installer; confirm there to finish updating.'
                : language === 'ar'
                  ? 'سيُنزّل التطبيق مثبّت ويندوز ويشغّله، ثم يُغلق نفسه لإكمال التحديث. تبقى جميع التقارير والإعدادات كما هي.'
                  : 'The app downloads the Windows installer, starts it and then closes itself to finish the update. All reports and settings stay exactly as they are.'}
            </p>
            {update.error ? <p role="alert">{update.error}</p> : null}
            <div className="update-actions">
              <button
                type="button"
                className="button primary"
                disabled={update.installing}
                onClick={() => void update.install()}
              >
                {update.installing
                  ? language === 'ar'
                    ? update.progress === null
                      ? 'جارٍ التنزيل…'
                      : `جارٍ التنزيل ${update.progress}٪`
                    : update.progress === null
                      ? 'Downloading…'
                      : `Downloading ${update.progress}%`
                  : language === 'ar'
                    ? 'تنزيل التحديث وتثبيته'
                    : 'Download and install update'}
              </button>
              <button type="button" className="button" onClick={update.dismiss}>
                {language === 'ar' ? 'لاحقاً' : 'Later'}
              </button>
            </div>
          </section>
        </div>
      ) : null}

      {noticeOpen ? (
        <NoticeDialog
          message={noticeMessage ?? t('patientRequired', language)}
          closeLabel={t('noticeOk', language)}
          onClose={() => {
            setNoticeOpen(false);
            setNoticeMessage(null);
          }}
        />
      ) : null}

      {question ? (
        <ConfirmationDialog
          message={question.message}
          confirmLabel={t('confirmYes', language)}
          cancelLabel={t('confirmNo', language)}
          onConfirm={() => {
            const { action } = question;
            setQuestion(null);
            action();
          }}
          onCancel={() => setQuestion(null)}
        />
      ) : null}

      {state.toast ? (
        <div className={`toast toast-${state.toast.tone}`} role="status" onClick={dismissToast}>
          {renderToast(state.toast.text, language)}
        </div>
      ) : null}
    </div>
  );
}

interface NoticeDialogProps {
  readonly message: string;
  readonly closeLabel: string;
  readonly onClose: () => void;
}

/**
 * The alert shown when an action needs the patient identity first. It is an
 * in-app dialog rather than `window.alert` so it works identically in every
 * shell — including preview frames where browser modals are suppressed.
 */
function NoticeDialog({ message, closeLabel, onClose }: NoticeDialogProps): JSX.Element {
  const closeRef = useRef<HTMLButtonElement | null>(null);
  useEffect(() => {
    closeRef.current?.focus();
  }, []);

  return (
    <div
      className="notice-overlay"
      role="alertdialog"
      aria-modal="true"
      aria-label={message}
      onKeyDown={(event) => {
        if (event.key === 'Escape') onClose();
      }}
      onClick={(event) => {
        if (event.target === event.currentTarget) onClose();
      }}
    >
      <section className="notice-dialog">
        <p className="notice-message">{message}</p>
        <div className="update-actions">
          <button ref={closeRef} type="button" className="button primary" onClick={onClose}>
            {closeLabel}
          </button>
        </div>
      </section>
    </div>
  );
}

interface ConfirmationDialogProps {
  readonly message: string;
  readonly confirmLabel: string;
  readonly cancelLabel: string;
  readonly onConfirm: () => void;
  readonly onCancel: () => void;
}

/**
 * The app's own «are you sure?» dialog.
 *
 * `window.confirm()` is not reliable in the Windows program: its WebView can be
 * hosted without a dialog delegate, and then the native box is silently
 * suppressed and the answer is always «no» — a report could never be left
 * without saving, nor be deleted. This dialog is part of the page, so it looks
 * and behaves the same in the Windows program, on Android and in a browser.
 * The safe answer (Cancel) has the focus; Escape and a tap outside both cancel.
 */
function ConfirmationDialog({
  message,
  confirmLabel,
  cancelLabel,
  onConfirm,
  onCancel,
}: ConfirmationDialogProps): JSX.Element {
  const cancelRef = useRef<HTMLButtonElement | null>(null);
  useEffect(() => {
    cancelRef.current?.focus();
  }, []);

  return (
    <div
      className="notice-overlay"
      role="alertdialog"
      aria-modal="true"
      aria-label={message}
      onKeyDown={(event) => {
        if (event.key === 'Escape') onCancel();
      }}
      onClick={(event) => {
        if (event.target === event.currentTarget) onCancel();
      }}
    >
      <section className="notice-dialog">
        <p className="notice-message">{message}</p>
        <div className="update-actions">
          <button ref={cancelRef} type="button" className="button" onClick={onCancel}>
            {cancelLabel}
          </button>
          <button type="button" className="button primary" onClick={onConfirm}>
            {confirmLabel}
          </button>
        </div>
      </section>
    </div>
  );
}

interface ActionBarProps {
  /** `rail` = Windows side-rail stack with visible labels; `bar` = Android/browser row. */
  readonly variant: 'rail' | 'bar';
  readonly language: 'en' | 'ar';
  readonly dirty: boolean;
  readonly busy: boolean;
  readonly imageScale: number;
  readonly onBack: () => void;
  readonly onExportImage: () => void;
  readonly onPrint: () => void;
  readonly onSaveToPatient?: () => void;
}

/**
 * The editor actions: back, save-state chip, save-to-patient, export image and
 * print. There is no save button: saving happens automatically
 * the moment export/print is pressed. Both stay pressable at all times; if the
 * patient name and age are missing the press says so instead of exporting.
 * The `rail` variant (Windows) stacks them with visible export/print labels;
 * the `bar` variant (Android/browser) is the single horizontal row with
 * icon-only export/print buttons that was there before the Windows rail.
 */
function ActionBar(props: ActionBarProps): JSX.Element {
  const { variant, language, dirty, busy, imageScale } = props;
  const inRail = variant === 'rail';
  return (
    <div
      className="action-bar"
      role="toolbar"
      aria-orientation={inRail ? 'vertical' : 'horizontal'}
      aria-label={language === 'ar' ? 'إجراءات' : 'Actions'}
    >
      <button type="button" className="button ghost small" onClick={props.onBack}>
        ← {t('back', language)}
      </button>
      <span className={`save-state${dirty ? ' is-dirty' : ''}`}>
        {dirty ? t('unsaved', language) : t('saved', language)}
      </span>

      <div className="spacer" />

      {props.onSaveToPatient ? (
        <button
          type="button"
          className="button primary small"
          onClick={props.onSaveToPatient}
          disabled={busy}
        >
          {language === 'ar' ? 'إرسال إلى ملف المريض' : 'Save to patient'}
        </button>
      ) : null}

      {/* Export image: download icon; the label is visible only in the Windows rail. */}
      <button
        type="button"
        className="button small icon-button export-image-button"
        onClick={props.onExportImage}
        disabled={busy}
        aria-label={`${t('exportImage', language)} · ${imageScale}×`}
        title={`${t('exportImage', language)} · ${imageScale}×`}
      >
        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.9" aria-hidden="true">
          <path strokeLinecap="round" strokeLinejoin="round" d="M12 4v10m0 0 4-4m-4 4-4-4" />
          <path strokeLinecap="round" d="M5 17.5V19a1 1 0 0 0 1 1h12a1 1 0 0 0 1-1v-1.5" />
        </svg>
        {inRail ? <span>{t('exportImage', language)}</span> : null}
      </button>
      {/* Print: opens the system print dialog (every installed printer). */}
      <button
        type="button"
        className="button primary small icon-button"
        onClick={props.onPrint}
        disabled={busy}
        aria-label={t('print', language)}
        title={t('printHint', language)}
      >
        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.9" aria-hidden="true">
          <path strokeLinejoin="round" d="M7 9V4h10v5" />
          <path
            strokeLinejoin="round"
            d="M7 18H5a2 2 0 0 1-2-2v-4a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v4a2 2 0 0 1-2 2h-2"
          />
          <path strokeLinejoin="round" d="M7 14h10v6H7z" />
        </svg>
        {inRail ? <span>{t('print', language)}</span> : null}
      </button>
    </div>
  );
}

/** Maps a `key: detail` toast code to localised text. */
/**
 * The sentence a toast shows, in the language of the interface.
 *
 * A toast never carries a translated sentence: `ToastMessage.text` is a stable
 * code, optionally followed by `: detail` (a file location, a number), so the
 * message follows the language the clinician is using instead of the one that
 * happened to be set when the action ran. A detail is shown only where it helps
 * — after a failure the technical reason stays in the console.
 */
function renderToast(text: string, language: 'en' | 'ar'): string {
  if (text.includes('image-text-overflow'))
    return language === 'ar'
      ? 'يتجاوز النص مساحة صفحة A4. اختصر النص أو احذف الأسطر الفارغة قبل التصدير. لم يُحذف أي محتوى.'
      : 'Text exceeds one A4 page. Remove extra lines or shorten the text before exporting. No content was removed.';
  const [code = '', ...rest] = text.split(':');
  const detail = rest.join(':').trim();
  const sentences: Record<string, { en: string; ar: string }> = {
    saved: { en: 'Report saved', ar: 'تم حفظ التقرير' },
    deleted: { en: 'Report deleted', ar: 'تم حذف التقرير' },
    cancelled: { en: 'Cancelled', ar: 'تم الإلغاء' },
    exportSuccess: { en: 'Exported to', ar: 'تم التصدير إلى' },
    exportFailed: { en: 'Export failed', ar: 'فشل التصدير' },
    printFailed: {
      en: 'Printing is unavailable here — use your device’s print command.',
      ar: 'الطباعة غير متاحة هنا — استخدم أمر الطباعة في جهازك.',
    },
    backupSuccess: { en: 'Backup created at', ar: 'تم إنشاء النسخة في' },
    backupFailed: { en: 'Backup failed', ar: 'فشل النسخ الاحتياطي' },
    restoreSuccess: { en: 'Reports restored', ar: 'تمت الاستعادة' },
    restoreFailed: { en: 'Restore failed', ar: 'فشل الاستعادة' },
    'save-failed': { en: 'Save failed', ar: 'فشل الحفظ' },
    'delete-failed': { en: 'Delete failed', ar: 'فشل الحذف' },
    'settings-failed': { en: 'Settings not saved', ar: 'لم تُحفظ الإعدادات' },
    'load-failed': { en: 'Could not load data', ar: 'تعذر تحميل البيانات' },
    draftClosed: { en: t('draftClosed', 'en'), ar: t('draftClosed', 'ar') },
  };
  const sentence = sentences[code];
  // A code without a sentence (nothing should produce one) is shown as it is,
  // rather than hidden: a silent failure is worse than an untranslated one.
  if (!sentence) return text;
  const failure = code.endsWith('Failed') || code.endsWith('-failed');
  return detail && !failure ? `${sentence[language]}: ${detail}` : sentence[language];
}
