/**
 * Editor layout per platform — the behaviour the owner of the app fixed on
 * 2026-12-24 («التعديل الأخير يخص برنامج الوندوز فقط الاندرويد يبقى كما هو»):
 *
 *  - Android (and the plain browser, and the standalone Echo Studio) keep the
 *    editor from before the Windows rail: horizontal top bar, horizontal action
 *    bar above the sheet, no side rail.
 *  - The WINDOWS program — the Patient Register Windows shell, which serves the
 *    page from its loopback server and marks `<html
 *    data-patient-register-platform="windows">`, and the Electron build — gets
 *    the side rail with every control beside a sheet that takes the rest of the
 *    window.
 *
 * Every test here mounts the real application, so a regression in either
 * direction (Android losing its layout, Windows losing the rail) fails here.
 *
 * «Back» with a report that has not been saved yet asks in the app's OWN
 * dialog: the Windows WebView can be created without a script-dialog delegate,
 * and `window.confirm` then answers «no» silently — the button appeared dead.
 */
import { render, screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { App } from '@/ui/App';
import { deleteStudioDatabase } from '@/services/database';
import { setPlatform } from '@/platform';
import type { PlatformAdapter } from '@/platform/types';

/** The mark `EchoStudioLocalServer` writes into the page it serves on Windows. */
const WINDOWS_HOST_MARK = 'windows';

/** Boots the app the way one of its hosts does. */
function installPlatform(kind: PlatformAdapter['kind'] = 'browser', hostMark?: string): void {
  const platform: PlatformAdapter = {
    kind,
    saveExport: vi.fn(async () => ({ location: 'Downloads' })),
    saveBackup: vi.fn(async () => ({ location: 'Downloads' })),
    pickFile: vi.fn(async () => null),
    print: vi.fn(async () => undefined),
  };
  setPlatform(platform);
  if (hostMark !== undefined) document.documentElement.dataset.patientRegisterPlatform = hostMark;
}

async function openEditor(): Promise<void> {
  render(<App />);
  await waitFor(() => expect(screen.getByText('No reports yet')).toBeInTheDocument());
  await userEvent.click(screen.getByRole('navigation', { name: 'primary' }).querySelector('button.primary')!);
  await screen.findByLabelText('Patient name', { selector: '.sheet-cell' });
}

/**
 * Creates a report from the Arabic archive, once the language was switched.
 *
 * The printed sheet keeps the labels of the A4 template in both languages, so
 * the patient field is found by its own label; what changes with the language
 * is everything the app itself says — the rail, the headings and the two
 * narrative boxes («التقرير» / «الاستنتاج»).
 */
async function openEditorInArabic(): Promise<void> {
  await userEvent.click(screen.getByRole('navigation', { name: 'primary' }).querySelector('button.primary')!);
  await screen.findByLabelText('Patient name', { selector: '.sheet-cell' });
  expect(screen.getByLabelText('التقرير')).toBeInTheDocument();
  expect(screen.getByLabelText('الاستنتاج')).toBeInTheDocument();
}

/** Switches the interface to Arabic from the settings screen. */
async function switchToArabic(): Promise<void> {
  await userEvent.click(screen.getByRole('button', { name: 'Settings' }));
  await userEvent.click(screen.getByRole('radio', { name: 'العربية' }));
  await waitFor(() => expect(document.documentElement.dir).toBe('rtl'));
}

/**
 * What the editor looks like in the rendered DOM. Structural on purpose: jsdom
 * applies no stylesheet, so placement is asserted through the tree the CSS
 * selectors are written against (`.app-editor-windows`, `.editor-rail`, …).
 */
function editorShape() {
  const app = document.querySelector('.app')!;
  const topbar = app.querySelector(':scope > header.topbar');
  const main = app.querySelector(':scope > main.main-editor')!;
  const editor = main.querySelector(':scope > .editor')!;
  const toolbar = screen.getByRole('toolbar');
  return {
    appClasses: Array.from(app.classList),
    hasTopbar: topbar !== null,
    hasRail: app.querySelector('.editor-rail') !== null,
    /** `main` starts with the action row directly above the sheet area. */
    actionBarAboveSheet:
      editor.firstElementChild === toolbar &&
      toolbar.nextElementSibling?.classList.contains('editor-grid') === true,
    /** Every button of the app is inside the rail, none in a top bar. */
    actionBarInRail: toolbar.closest('.editor-rail') !== null,
    toolbarOrientation: toolbar.getAttribute('aria-orientation'),
    buttonLabels: Array.from(toolbar.querySelectorAll('button')).map((button) => button.textContent?.trim()),
    hasSheet: editor.querySelector('.editor-grid > .editor-page') !== null,
  };
}

const WINDOWS_RAIL_SHAPE = {
  appClasses: ['app', 'app-editor', 'app-editor-windows'],
  hasTopbar: false,
  hasRail: true,
  actionBarAboveSheet: false,
  actionBarInRail: true,
  toolbarOrientation: 'vertical',
  // The rail spells export and print out; «Draft conclusion» was removed on
  // 2026-12-24 together with the rest of the conclusion-generating feature.
  buttonLabels: ['← Back', 'Export image', 'Print'],
  hasSheet: true,
};

const PREVIOUS_SHAPE = {
  appClasses: ['app', 'app-editor'],
  hasTopbar: true,
  hasRail: false,
  actionBarAboveSheet: true,
  actionBarInRail: false,
  toolbarOrientation: 'horizontal',
  // Export image and Print are icons alone, as they were before the rail.
  buttonLabels: ['← Back', '', ''],
  hasSheet: true,
};

beforeEach(async () => {
  await deleteStudioDatabase();
});

afterEach(async () => {
  vi.restoreAllMocks();
  setPlatform(null);
  delete document.documentElement.dataset.patientRegisterPlatform;
  await deleteStudioDatabase();
});

describe('editor layout: Android and the browser keep the editor they had before the Windows rail', () => {
  it('uses the top bar and the action bar above the sheet in a plain browser', async () => {
    installPlatform('browser');
    await openEditor();
    expect(editorShape()).toEqual(PREVIOUS_SHAPE);
  });

  it('uses the top bar and the action bar above the sheet on Android', async () => {
    installPlatform('android', 'android');
    await openEditor();
    expect(editorShape()).toEqual(PREVIOUS_SHAPE);
  });

  it('never gives Android the Windows rail, even if the page carries the Windows mark', async () => {
    installPlatform('android', WINDOWS_HOST_MARK);
    await openEditor();
    expect(editorShape()).toEqual(PREVIOUS_SHAPE);
  });

  it('has no side rail and no Windows class in the archive either', async () => {
    installPlatform('android', 'android');
    render(<App />);
    await waitFor(() => expect(screen.getByText('No reports yet')).toBeInTheDocument());
    const app = document.querySelector('.app')!;
    expect(app.className).toBe('app');
    expect(app.querySelector('.editor-rail')).toBeNull();
    expect(app.querySelector('header.topbar')).not.toBeNull();
  });

  it('keeps the top-bar navigation available in the editor', async () => {
    installPlatform('android', 'android');
    await openEditor();
    const topbar = document.querySelector('header.topbar')!;
    for (const name of ['Archive', 'New report', 'Search', 'Settings']) {
      expect(within(topbar as HTMLElement).getAllByRole('button', { name }).length).toBeGreaterThanOrEqual(1);
    }
    expect(within(topbar as HTMLElement).getByRole('navigation', { name: 'primary' })).toBeInTheDocument();
  });

  it('keeps export and print pressable and labelled for assistive technology', async () => {
    installPlatform('android', 'android');
    await openEditor();
    const toolbar = screen.getByRole('toolbar');
    expect(within(toolbar).getByRole('button', { name: 'Print' })).toBeEnabled();
    expect(within(toolbar).getAllByRole('button', { name: /Export image/ })).toHaveLength(1);
    expect(within(toolbar).getByRole('button', { name: /Back/ })).toBeEnabled();
  });

  it('prints from the action bar and lists the saved report in the archive afterwards', async () => {
    installPlatform('android', 'android');
    await openEditor();
    await userEvent.type(screen.getByLabelText('Patient name', { selector: '.sheet-cell' }), 'Sara');
    await userEvent.type(screen.getByLabelText('Age'), '33');
    const toolbar = screen.getByRole('toolbar');
    await userEvent.click(within(toolbar).getByRole('button', { name: 'Print' }));
    await waitFor(() => expect(screen.getByText('Report saved')).toBeInTheDocument());

    // Printing saves, so «Back» leaves without asking anything.
    expect(document.querySelector('.save-state')).toHaveTextContent('Saved');
    await userEvent.click(within(toolbar).getByRole('button', { name: /Back/ }));

    // The saved report is listed in the archive under the patient's name.
    expect((await screen.findAllByText('Sara')).length).toBeGreaterThanOrEqual(1);
    expect(document.querySelector('.editor-rail')).toBeNull();
  });
});

describe('editor layout: the Windows program has the side rail beside a full-screen sheet', () => {
  it('puts every control in the side rail when the Patient Register Windows shell serves the page', async () => {
    installPlatform('browser', WINDOWS_HOST_MARK);
    await openEditor();
    expect(editorShape()).toEqual(WINDOWS_RAIL_SHAPE);
  });

  it('puts every control in the side rail in the Electron desktop build', async () => {
    installPlatform('desktop');
    await openEditor();
    expect(editorShape()).toEqual(WINDOWS_RAIL_SHAPE);
  });

  it('keeps the top bar and shows no rail while the rail controls do not apply (archive, settings)', async () => {
    installPlatform('browser', WINDOWS_HOST_MARK);
    render(<App />);
    await waitFor(() => expect(screen.getByText('No reports yet')).toBeInTheDocument());
    const app = document.querySelector('.app')!;
    expect(app.className).toBe('app');
    expect(app.querySelector('.editor-rail')).toBeNull();
    expect(app.querySelector('header.topbar')).not.toBeNull();

    await userEvent.click(screen.getByRole('button', { name: 'Settings' }));
    expect(document.querySelector('.app')!.className).toBe('app');
    expect(document.querySelector('.editor-rail')).toBeNull();
    expect(document.querySelector('header.topbar')).not.toBeNull();
  });

  it('holds the app navigation and every editor control in one side column', async () => {
    installPlatform('browser', WINDOWS_HOST_MARK);
    await openEditor();

    const rail = document.querySelector('.editor-rail') as HTMLElement;
    expect(rail).not.toBeNull();
    expect(rail.tagName).toBe('ASIDE');
    for (const name of ['Archive', 'Settings', 'New report', 'Search']) {
      expect(within(rail).getAllByRole('button', { name }).length).toBeGreaterThanOrEqual(1);
    }
    expect(within(rail).getByRole('navigation', { name: 'primary' })).toBeInTheDocument();
    expect(within(rail).getByRole('button', { name: /Back/ })).toBeInTheDocument();
    // The save state («تم الحفظ» / «Saved») is one of the rail's own entries.
    expect(rail.querySelector('.save-state')).toHaveTextContent('Unsaved changes');

    const toolbars = screen.getAllByRole('toolbar');
    expect(toolbars).toHaveLength(1);
    const toolbar = toolbars[0]!;
    expect(rail).toContainElement(toolbar);
    expect(within(toolbar).getByRole('button', { name: 'Print' })).toBeInTheDocument();
    expect(within(toolbar).getAllByRole('button', { name: /Export image/ })).toHaveLength(1);
    expect(within(toolbar).queryByRole('button', { name: 'Save' })).toBeNull();

    // The sheet area is the only other part of the editor.
    expect(document.querySelector('.editor .action-bar')).toBeNull();
    expect(document.querySelector('.editor .editor-grid > .editor-page')).not.toBeNull();
  });

  it('shows the Arabic rail in Arabic', async () => {
    installPlatform('browser', WINDOWS_HOST_MARK);
    render(<App />);
    await waitFor(() => expect(screen.getByText('No reports yet')).toBeInTheDocument());
    await switchToArabic();
    await openEditorInArabic();

    const rail = document.querySelector('.editor-rail') as HTMLElement;
    expect(rail).not.toBeNull();
    // The back button carries its arrow, in Arabic too.
    expect(within(rail).getByRole('button', { name: /رجوع/ })).toBeInTheDocument();
    expect(rail.querySelector('.save-state')).toHaveTextContent('تغييرات غير محفوظة');
    expect(within(rail).getByRole('button', { name: 'الأرشيف' })).toBeInTheDocument();
    expect(within(rail).getByRole('button', { name: 'الإعدادات' })).toBeInTheDocument();
    expect(within(rail).getByRole('button', { name: 'تقرير جديد' })).toBeInTheDocument();
    expect(within(rail).getByRole('button', { name: /تصدير صورة/ })).toBeInTheDocument();
    expect(within(rail).getByRole('button', { name: 'طباعة' })).toBeInTheDocument();
    expect(screen.getByRole('toolbar')).toHaveAttribute('aria-orientation', 'vertical');
  });

  it('keeps the Arabic action bar horizontal and unlabelled on Android', async () => {
    installPlatform('android', 'android');
    render(<App />);
    await waitFor(() => expect(screen.getByText('No reports yet')).toBeInTheDocument());
    await switchToArabic();
    await openEditorInArabic();

    const app = document.querySelector('.app')!;
    expect(app.className).toBe('app app-editor');
    expect(app.querySelector('.editor-rail')).toBeNull();
    expect(app.querySelector('header.topbar')).not.toBeNull();
    const toolbar = screen.getByRole('toolbar');
    expect(toolbar).toHaveAttribute('aria-orientation', 'horizontal');
    expect(toolbar.closest('.editor')!.firstElementChild).toBe(toolbar);
    // No «حساب Conclusion» any more, and the icons stay unlabelled.
    expect(
      Array.from(toolbar.querySelectorAll('button')).map((button) => button.textContent?.trim()),
    ).toEqual(['← رجوع', '', '']);
  });

  it('goes back to the archive from the rail and returns to the plain top bar', async () => {
    installPlatform('browser', WINDOWS_HOST_MARK);
    await openEditor();

    // The new report was never saved, so the app asks first — in its own dialog.
    await userEvent.click(
      within(document.querySelector('.editor-rail') as HTMLElement).getByRole('button', { name: /Back/ }),
    );
    const dialog = await screen.findByRole('alertdialog');
    expect(dialog).toHaveTextContent('Unsaved changes. Leave anyway?');
    await userEvent.click(within(dialog).getByRole('button', { name: 'OK' }));

    expect(await screen.findByText('No reports yet')).toBeInTheDocument();
    expect(document.querySelector('.editor-rail')).toBeNull();
    expect(document.querySelector('header.topbar')).not.toBeNull();
  });

  it('keeps an unsaved change from being lost by the rail Back button', async () => {
    installPlatform('browser', WINDOWS_HOST_MARK);
    const confirm = vi.spyOn(window, 'confirm').mockReturnValue(false);
    await openEditor();
    await userEvent.type(screen.getByLabelText('Patient name', { selector: '.sheet-cell' }), 'Sara');
    const rail = document.querySelector('.editor-rail') as HTMLElement;
    expect(rail.querySelector('.save-state')).toHaveTextContent('Unsaved changes');

    await userEvent.click(within(rail).getByRole('button', { name: /Back/ }));

    // The question is asked INSIDE the app: a Windows WebView without a dialog
    // delegate would answer `window.confirm` with «no» and the button would
    // look dead. So the browser dialog is never used.
    const dialog = await screen.findByRole('alertdialog');
    expect(dialog).toHaveTextContent('Unsaved changes. Leave anyway?');
    expect(confirm).not.toHaveBeenCalled();

    // «Cancel» keeps the clinician in the editor with everything they typed.
    await userEvent.click(within(dialog).getByRole('button', { name: 'Cancel' }));
    expect(screen.queryByRole('alertdialog')).toBeNull();
    expect(document.querySelector('.editor-rail')).not.toBeNull();
    expect(screen.getByLabelText('Patient name', { selector: '.sheet-cell' })).toHaveValue('Sara');

    // …and «OK» really leaves.
    await userEvent.click(within(rail).getByRole('button', { name: /Back/ }));
    await userEvent.click(within(await screen.findByRole('alertdialog')).getByRole('button', { name: 'OK' }));
    expect(await screen.findByText('No reports yet')).toBeInTheDocument();
    expect(confirm).not.toHaveBeenCalled();
  });
});
