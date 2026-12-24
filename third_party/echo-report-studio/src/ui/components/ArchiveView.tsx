import { useMemo, useState } from 'react';
import { buildDateGroups } from '@/core/archive';
import type { PatientFolder } from '@/core/archive';
import type { EchoReport } from '@/core/report';
import { formatStudyDate, formatTimestamp } from '@/ui/formatDate';
import { t, type Language } from '@/ui/i18n';

export interface ArchiveViewProps {
  readonly folders: readonly PatientFolder[];
  readonly language: Language;
  readonly query: string;
  readonly selectedPatientKey: string | null;
  readonly onSelectPatient: (key: string | null) => void;
  readonly onOpen: (id: string) => void;
  /**
   * The clinician asked to delete a report.
   *
   * The question («Delete this report permanently?») is asked by the owner of
   * this view, in the app's own dialog — never by `window.confirm`, which the
   * Windows WebView can suppress, and never twice: this view only reports the
   * wish, it does not confirm it itself.
   */
  readonly onRequestDelete: (id: string) => void;
  readonly onDuplicate: (id: string) => void;
  readonly onNew: () => void;
}

/**
 * The patient file cabinet.
 *
 * Two panes: a patient list (folders) and the selected patient's studies grouped
 * by month, newest first. The same tree is what the desktop batch export mirrors
 * on disk (`Patient/Year/Month/report.json`).
 */
export function ArchiveView(props: ArchiveViewProps): JSX.Element {
  const { folders, language, selectedPatientKey, onSelectPatient } = props;
  const selected = useMemo(
    () => folders.find((folder) => folder.key === selectedPatientKey) ?? folders[0] ?? null,
    [folders, selectedPatientKey],
  );

  if (folders.length === 0) {
    return (
      <div className="empty-state">
        <h2>{props.query.trim() === '' ? t('noReports', language) : t('noResults', language)}</h2>
        <p>{props.query.trim() === '' ? t('noReportsHint', language) : ''}</p>
        {props.query.trim() === '' ? (
          <button type="button" className="button primary" onClick={props.onNew}>
            {t('newReport', language)}
          </button>
        ) : null}
      </div>
    );
  }

  return (
    <div className="archive">
      <aside className="patient-list" aria-label={t('patientFolders', language)}>
        <button
          type="button"
          className={`patient-item${selectedPatientKey === null ? ' is-selected' : ''}`}
          onClick={() => onSelectPatient(null)}
        >
          <span className="patient-name">{t('showAll', language)}</span>
          <span className="patient-count">{folders.reduce((sum, folder) => sum + folder.studyCount, 0)}</span>
        </button>
        {folders.map((folder) => (
          <button
            key={folder.key}
            type="button"
            className={`patient-item${folder.key === selected?.key ? ' is-selected' : ''}`}
            onClick={() => onSelectPatient(folder.key)}
          >
            <span className="patient-name">{folder.displayName}</span>
            <span className="patient-meta">
              {formatStudyDate(folder.latestStudyDate, language)}
              <span className="patient-count">
                {folder.studyCount} {t('studies', language)}
              </span>
            </span>
          </button>
        ))}
      </aside>
      <section className="study-panel">
        {selected ? (
          <StudyTree
            folder={selected}
            allFolders={selectedPatientKey === null ? folders : [selected]}
            language={language}
            onOpen={props.onOpen}
            onRequestDelete={props.onRequestDelete}
            onDuplicate={props.onDuplicate}
          />
        ) : null}
      </section>
    </div>
  );
}

interface StudyTreeProps {
  readonly folder: PatientFolder;
  readonly allFolders: readonly PatientFolder[];
  readonly language: Language;
  readonly onOpen: (id: string) => void;
  readonly onRequestDelete: (id: string) => void;
  readonly onDuplicate: (id: string) => void;
}

function StudyTree({
  folder,
  allFolders,
  language,
  onOpen,
  onRequestDelete,
  onDuplicate,
}: StudyTreeProps): JSX.Element {
  const [expanded, setExpanded] = useState(true);
  const groups = useMemo(
    () => buildDateGroups([...allFolders.flatMap((item) => item.reports)]),
    [allFolders],
  );

  return (
    <div className="study-tree">
      <header className="study-header">
        <div>
          <h2>{allFolders.length === 1 ? folder.displayName : t('studies', language)}</h2>
          <p className="muted">
            {allFolders.reduce((sum, item) => sum + item.studyCount, 0)} {t('studies', language)}
          </p>
        </div>
        <button type="button" className="button ghost" onClick={() => setExpanded((value) => !value)}>
          {expanded ? t('collapseAll', language) : t('expandAll', language)}
        </button>
      </header>
      {groups.map((group) => (
        <div className="month-group" key={group.month}>
          <h3 className="month-label">{group.label}</h3>
          {expanded
            ? group.reports.map((report) => (
                <StudyRow
                  key={report.id}
                  report={report}
                  language={language}
                  onOpen={onOpen}
                  onRequestDelete={onRequestDelete}
                  onDuplicate={onDuplicate}
                />
              ))
            : null}
        </div>
      ))}
    </div>
  );
}

interface StudyRowProps {
  readonly report: EchoReport;
  readonly language: Language;
  readonly onOpen: (id: string) => void;
  readonly onRequestDelete: (id: string) => void;
  readonly onDuplicate: (id: string) => void;
}

function StudyRow({ report, language, onOpen, onRequestDelete, onDuplicate }: StudyRowProps): JSX.Element {
  const summary = report.conclusion.trim() || report.reportText.trim();
  return (
    <article className="study-row">
      <button type="button" className="study-main" onClick={() => onOpen(report.id)}>
        <span className="study-date">{formatStudyDate(report.patient.studyDate, language)}</span>
        <span className="study-name">{report.patient.name}</span>
        <span className="study-summary">
          {summary === '' ? t('notMeasured', language) : truncate(summary, 120)}
        </span>
        <span className="study-updated">
          {t('lastSaved', language)}: {formatTimestamp(report.updatedAt, language)}
        </span>
      </button>
      <div className="study-actions">
        <button
          type="button"
          className="icon-button"
          onClick={() => onOpen(report.id)}
          title={t('open', language)}
        >
          ✎
        </button>
        <button
          type="button"
          className="icon-button"
          onClick={() => onDuplicate(report.id)}
          title={t('duplicate', language)}
        >
          ⧉
        </button>
        <button
          type="button"
          className="icon-button danger"
          onClick={() => onRequestDelete(report.id)}
          title={t('delete', language)}
        >
          🗑
        </button>
      </div>
    </article>
  );
}

function truncate(value: string, max: number): string {
  return value.length <= max ? value : `${value.slice(0, max - 1)}…`;
}
