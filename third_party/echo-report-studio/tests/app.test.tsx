import { fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { App } from '@/ui/App';
import { deleteStudioDatabase } from '@/services/database';
import { setPlatform } from '@/platform';
import type { PlatformAdapter } from '@/platform/types';

/**
 * Marks this page as served by the Patient Register program on WINDOWS.
 *
 * The Windows shell serves the Echo page from its loopback server and writes
 * `<html data-patient-register-platform="windows">` before the app boots; that
 * mark is the only thing that selects the side-rail editor layout. Android and
 * a plain browser keep the layout they had, which the tests below check too.
 */
function markWindowsHost(): void {
  document.documentElement.dataset.patientRegisterPlatform = 'windows';
}

function clearHostMark(): void {
  delete document.documentElement.dataset.patientRegisterPlatform;
}

/** Helper: type the patient's name and age straight onto the printed sheet. */
async function fillPatientIdentity(name: string, age: string): Promise<void> {
  await userEvent.type(screen.getByLabelText('Patient name', { selector: '.sheet-cell' }), name);
  await userEvent.type(screen.getByLabelText('Age'), age);
}

/**
 * Whole-tree smoke test: mounts the real application exactly as `main.tsx` does.
 * This is the closest verification to launching the packaged app that the
 * sandbox supports (no browser/emulator is available here).
 */
function installPlatform(): { exported: Uint8Array[]; print: ReturnType<typeof vi.fn> } {
  const exported: Uint8Array[] = [];
  const print = vi.fn(async () => undefined);
  const platform: PlatformAdapter = {
    kind: 'browser',
    saveExport: vi.fn(async (_name: string, bytes: Uint8Array) => {
      exported.push(bytes);
      return { location: 'Downloads' };
    }),
    saveBackup: vi.fn(async () => ({ location: 'Downloads' })),
    pickFile: vi.fn(async () => null),
    print,
  };
  setPlatform(platform);
  return { exported, print };
}

describe('App', () => {
  beforeEach(async () => {
    await deleteStudioDatabase();
    installPlatform();
  });

  afterEach(async () => {
    vi.restoreAllMocks();
    setPlatform(null);
    clearHostMark();
    await deleteStudioDatabase();
  });

  it('mounts and shows the empty archive with a call to action', async () => {
    render(<App />);
    await waitFor(() => expect(screen.getByText('No reports yet')).toBeInTheDocument());
    // Both the top navigation and the empty state offer the action.
    expect(screen.getAllByRole('button', { name: 'New report' }).length).toBeGreaterThanOrEqual(1);
    expect(screen.getByRole('navigation', { name: 'primary' })).toBeInTheDocument();
    expect(screen.queryByRole('searchbox')).toBeNull();
    await userEvent.click(screen.getByRole('button', { name: 'Search' }));
    expect(screen.getByRole('searchbox', { name: 'Search' })).toBeInTheDocument();
  });

  it('creates a report and lists the patient after print saves it', async () => {
    const { print } = installPlatform();
    render(<App />);
    await waitFor(() => expect(screen.getByText('No reports yet')).toBeInTheDocument());

    await userEvent.click(
      screen.getByRole('navigation', { name: 'primary' }).querySelector('button.primary')!,
    );

    // The page itself is the only editor — there is no form workspace.
    expect(screen.getByLabelText('Patient name', { selector: '.sheet-cell' })).toBeInTheDocument();
    expect(document.getElementById('patient-name')).toBeNull();
    expect(document.getElementById('field-lvef')).toBeNull();

    await fillPatientIdentity('Ahmad Ali', '54');

    // Printing saves automatically — there is no Save button anywhere.
    expect(screen.queryByRole('button', { name: 'Save' })).toBeNull();
    await userEvent.click(screen.getAllByRole('button', { name: 'Print' })[0]!);

    await waitFor(() => expect(screen.getByText('Report saved')).toBeInTheDocument());
    expect(print).toHaveBeenCalledOnce();

    await userEvent.click(screen.getAllByRole('button', { name: /Back/ })[0]!);
    const patientList = await screen.findByRole('complementary', { name: 'Patients' });
    await waitFor(() =>
      expect(within(patientList).getByRole('button', { name: /Ahmad Ali/ })).toBeInTheDocument(),
    );
  });

  it('switches the UI to Arabic and flips the document direction', async () => {
    render(<App />);
    await waitFor(() => expect(screen.getByText('No reports yet')).toBeInTheDocument());

    await userEvent.click(screen.getByRole('button', { name: 'Settings' }));
    await userEvent.click(screen.getByRole('radio', { name: 'العربية' }));

    await waitFor(() => expect(document.documentElement.dir).toBe('rtl'));
    expect(document.documentElement.lang).toBe('ar');
    expect(screen.getByRole('button', { name: 'تقرير جديد' })).toBeInTheDocument();
  });

  it('alerts instead of printing until the patient name and age are written', async () => {
    const { print } = installPlatform();
    render(<App />);
    await waitFor(() => expect(screen.getByText('No reports yet')).toBeInTheDocument());
    await userEvent.click(
      screen.getByRole('navigation', { name: 'primary' }).querySelector('button.primary')!,
    );

    // The buttons stay pressable — pressing them early explains what is missing.
    const prints = await screen.findAllByRole('button', { name: 'Print' });
    expect(prints).toHaveLength(1);
    for (const button of prints) expect(button).toBeEnabled();
    await userEvent.click(prints[0]!);
    expect(await screen.findByRole('alertdialog')).toHaveTextContent('Enter the patient name and age first.');
    expect(print).not.toHaveBeenCalled();
    await userEvent.click(screen.getByRole('button', { name: 'OK' }));

    await userEvent.click(screen.getAllByRole('button', { name: /Export image/ })[0]!);
    expect(await screen.findByRole('alertdialog')).toBeInTheDocument();
    expect(print).not.toHaveBeenCalled();
    await userEvent.click(screen.getByRole('button', { name: 'OK' }));

    // A name alone is not enough — the age counts too.
    await userEvent.type(screen.getByLabelText('Patient name', { selector: '.sheet-cell' }), 'Sara');
    await userEvent.click(screen.getAllByRole('button', { name: 'Print' })[0]!);
    expect(await screen.findByRole('alertdialog')).toBeInTheDocument();
    await userEvent.click(screen.getByRole('button', { name: 'OK' }));
    expect(print).not.toHaveBeenCalled();

    await userEvent.type(screen.getByLabelText('Age'), '33');
    await userEvent.click(screen.getAllByRole('button', { name: 'Print' })[0]!);
    expect(screen.queryByRole('alertdialog')).toBeNull();
    expect(print).toHaveBeenCalledOnce();
  });

  it('keeps every control in the side rail beside the sheet in the Windows program', async () => {
    markWindowsHost();
    render(<App />);
    await waitFor(() => expect(screen.getByText('No reports yet')).toBeInTheDocument());
    await userEvent.click(
      screen.getByRole('navigation', { name: 'primary' }).querySelector('button.primary')!,
    );
    await screen.findByLabelText('Patient name', { selector: '.sheet-cell' });

    // One side rail holds BOTH the app navigation and the editor actions;
    // no action bar sits above the sheet any more.
    const rail = document.querySelector('.editor-rail')!;
    expect(rail).not.toBeNull();
    expect(within(rail as HTMLElement).getByRole('button', { name: 'Archive' })).toBeInTheDocument();
    expect(within(rail as HTMLElement).getByRole('button', { name: 'Settings' })).toBeInTheDocument();
    expect(within(rail as HTMLElement).getByRole('button', { name: 'New report' })).toBeInTheDocument();
    expect(within(rail as HTMLElement).getByRole('button', { name: 'Search' })).toBeInTheDocument();

    const toolbars = screen.getAllByRole('toolbar');
    expect(toolbars).toHaveLength(1);
    for (const toolbar of toolbars) {
      expect(rail).toContainElement(toolbar);
      expect(within(toolbar).getByRole('button', { name: 'Print' })).toBeInTheDocument();
      expect(within(toolbar).getAllByRole('button', { name: /Export image/ })).toHaveLength(1);
      expect(within(toolbar).queryByRole('button', { name: 'Save' })).toBeNull();
    }
    expect(document.querySelector('.editor .action-bar')).toBeNull();
    expect(document.querySelector('.editor .editor-page')).not.toBeNull();
  });

  it('keeps the top bar and the action bar above the sheet everywhere else', async () => {
    // Android and a plain browser keep the editor they had before the Windows
    // rail — the owner asked for the rail in the Windows program only.
    render(<App />);
    await waitFor(() => expect(screen.getByText('No reports yet')).toBeInTheDocument());
    await userEvent.click(
      screen.getByRole('navigation', { name: 'primary' }).querySelector('button.primary')!,
    );
    await screen.findByLabelText('Patient name', { selector: '.sheet-cell' });

    expect(document.querySelector('.editor-rail')).toBeNull();
    expect(document.querySelector('.app-editor-windows')).toBeNull();
    const toolbar = screen.getByRole('toolbar');
    expect(within(toolbar).getByRole('button', { name: 'Print' })).toBeInTheDocument();
    expect(within(toolbar).getAllByRole('button', { name: /Export image/ })).toHaveLength(1);
  });

  it('opens directly on the editable sheet with its fill-in fields', async () => {
    render(<App />);
    await waitFor(() => expect(screen.getByText('No reports yet')).toBeInTheDocument());
    await userEvent.click(
      screen.getByRole('navigation', { name: 'primary' }).querySelector('button.primary')!,
    );

    // No read-only preview inside the editing grid — the page itself is the
    // editor (a hidden painted copy exists only for the printer).
    expect(document.querySelector('.editor-grid [data-testid="sheet-image"]')).toBeNull();
    await waitFor(() => expect(screen.getAllByRole('separator')).toHaveLength(2));
    expect(screen.getByLabelText('Patient name', { selector: '.sheet-cell' })).toBeInTheDocument();
    // Still no side panel: editing happens on the page itself.
    expect(document.getElementById('field-lvef')).toBeNull();

    const name = screen.getByLabelText('Patient name', { selector: '.sheet-cell' });
    await userEvent.type(name, 'أحمد علي');
    await userEvent.type(screen.getByLabelText('Age'), '٥٤');
    // The referring physician is never pre-filled: it starts empty.
    const doctor = screen.getByLabelText('Referring physician');
    expect(doctor).toHaveValue('');
    await userEvent.clear(doctor);
    await userEvent.type(doctor, 'Dr Ali');
    const date = (screen.getByLabelText('Study date') as HTMLInputElement).value;
    await userEvent.click(screen.getByRole('button', { name: 'Settings' }));
    await userEvent.click(screen.getByText('Resume report'));
    expect(screen.getByLabelText('Study date')).toHaveValue(date);
    expect(screen.getByLabelText('Referring physician')).toHaveValue('Dr Ali');
    expect(screen.getByLabelText('Age')).toHaveValue('٥٤');
  });

  it('preserves the complete Arabic patient name after editing another field', async () => {
    render(<App />);
    await screen.findByText('No reports yet');
    await userEvent.click(screen.getByRole('navigation').querySelector('button.primary')!);
    const name = await screen.findByLabelText('Patient name', { selector: '.sheet-cell' });
    const full = 'حيدر كرار جاسم';
    await userEvent.type(name, 'حيدر كرار ');
    fireEvent.compositionStart(name);
    fireEvent.input(name, { target: { value: full }, isComposing: true });
    // Some Android keyboards commit the final composition into the input but
    // omit compositionend when focus moves to another field.
    await userEvent.click(screen.getByLabelText('Age'));
    expect(name).toHaveValue(full);
    expect(name).toHaveAttribute('autocorrect', 'off');
    // The same input keeps the name across a view switch and back.
    await userEvent.click(screen.getByRole('button', { name: 'Settings' }));
    await userEvent.click(screen.getByText('Resume report'));
    expect(screen.getByLabelText('Patient name', { selector: '.sheet-cell' })).toHaveValue(full);
  });

  it('deletes the selected Arabic ending including marks', async () => {
    render(<App />);
    await screen.findByText('No reports yet');
    await userEvent.click(screen.getByRole('navigation').querySelector('button.primary')!);
    const field = (await screen.findByLabelText('Patient name', {
      selector: '.sheet-cell',
    })) as HTMLInputElement;
    fireEvent.change(field, { target: { value: 'حسن عليّ' } });
    field.setSelectionRange(4, 7, 'backward');
    fireEvent(
      field,
      new InputEvent('beforeinput', { inputType: 'deleteContentBackward', bubbles: true, cancelable: true }),
    );
    expect(field).toHaveValue('حسن ');
    expect(field.selectionStart).toBe(4);
  });
});
