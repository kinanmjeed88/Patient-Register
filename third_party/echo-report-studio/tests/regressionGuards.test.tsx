import { readFileSync, readdirSync, statSync } from 'node:fs';
import { join } from 'node:path';
import { render, screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { App } from '@/ui/App';
import { deleteStudioDatabase } from '@/services/database';
import { setPlatform } from '@/platform';
import type { PlatformAdapter } from '@/platform/types';

/**
 * Guards for two things the owner of the app asked for on 2026-12-24.
 *
 *  1. «حذف خاصية حساب conclusion» — the app must never again offer to draft a
 *     conclusion, in either language. The conclusion is written by the
 *     clinician, by hand, and nothing else.
 *  2. The questions the app asks («leave without saving?», «delete this report?»)
 *     are asked INSIDE the app. The Windows program hosts its WebView without a
 *     script-dialog delegate, so `window.confirm` answers «no» silently there
 *     and the button the clinician pressed appears to do nothing.
 */

const ROOT = process.cwd();

function sourceFiles(directory: string): string[] {
  return readdirSync(directory).flatMap((name) => {
    const full = join(directory, name);
    if (statSync(full).isDirectory()) return sourceFiles(full);
    return /\.(ts|tsx)$/.test(name) ? [full] : [];
  });
}

/** What must never be offered to the clinician again, in either language. */
const DRAFT_CONCLUSION = [
  'Draft conclusion',
  'حساب Conclusion',
  'Generate conclusion',
  'توليد الاستنتاج',
  'generateConclusionDraft',
];

describe('the app never offers to draft a conclusion', () => {
  it('has no wording and no code for it anywhere in the sources', () => {
    const offenders: string[] = [];
    for (const file of sourceFiles(join(ROOT, 'src'))) {
      const text = readFileSync(file, 'utf8');
      for (const phrase of DRAFT_CONCLUSION) {
        if (text.includes(phrase)) offenders.push(`${file.replace(ROOT, '.')}: ${phrase}`);
      }
    }
    expect(offenders).toEqual([]);
  });

  it('has no such wording in the shipped interface strings', () => {
    const i18n = readFileSync(join(ROOT, 'src/ui/i18n.ts'), 'utf8');
    expect(i18n).not.toMatch(/Draft conclusion|حساب Conclusion/);
  });

  it('never shows such a button in the editor, in either language', async () => {
    mountApp();
    await openEditor();
    expect(document.body.textContent).not.toMatch(/Draft conclusion|حساب Conclusion/);
    for (const button of screen.getAllByRole('button')) {
      expect(button.textContent ?? '').not.toMatch(/Draft conclusion|حساب Conclusion/);
    }
  });
});

/** Boots the app in a plain browser, the way the standalone Echo Studio runs. */
function mountApp(): void {
  const platform: PlatformAdapter = {
    kind: 'browser',
    saveExport: vi.fn(async () => ({ location: 'Downloads' })),
    saveBackup: vi.fn(async () => ({ location: 'Downloads' })),
    pickFile: vi.fn(async () => null),
    print: vi.fn(async () => undefined),
  };
  setPlatform(platform);
  render(<App />);
}

async function openEditor(): Promise<void> {
  await waitFor(() => expect(screen.getByText('No reports yet')).toBeInTheDocument());
  await userEvent.click(screen.getByRole('navigation', { name: 'primary' }).querySelector('button.primary')!);
  await screen.findByLabelText('Patient name', { selector: '.sheet-cell' });
}

/** Saves one report with a patient, so the archive has a row to act on. */
async function createSavedReport(): Promise<void> {
  await userEvent.type(screen.getByLabelText('Patient name', { selector: '.sheet-cell' }), 'Huda Sami');
  await userEvent.type(screen.getByLabelText('Age'), '45');
  await userEvent.click(screen.getAllByRole('button', { name: 'Print' })[0]!);
  await waitFor(() => expect(screen.getByText('Report saved')).toBeInTheDocument());
  await userEvent.click(screen.getAllByRole('button', { name: /Back/ })[0]!);
  await waitFor(() => expect(screen.getAllByText('Huda Sami').length).toBeGreaterThanOrEqual(1));
}

beforeEach(async () => {
  await deleteStudioDatabase();
});

afterEach(async () => {
  vi.restoreAllMocks();
  setPlatform(null);
  await deleteStudioDatabase();
});

describe('the questions of the app are asked inside the app', () => {
  it('asks in its own dialog before deleting a report, and never calls window.confirm', async () => {
    const confirm = vi.spyOn(window, 'confirm').mockReturnValue(false);
    mountApp();
    await openEditor();
    await createSavedReport();

    await userEvent.click(screen.getByTitle('Delete'));

    const question = await screen.findByRole('alertdialog');
    expect(question).toHaveTextContent('Delete this report permanently?');
    expect(confirm).not.toHaveBeenCalled();

    // Cancel keeps the report — and it is the answer that has the focus.
    await userEvent.click(within(question).getByRole('button', { name: 'Cancel' }));
    expect(screen.queryByRole('alertdialog')).toBeNull();
    expect(screen.getAllByText('Huda Sami').length).toBeGreaterThanOrEqual(1);
    expect(confirm).not.toHaveBeenCalled();
  });

  it('deletes once the question is answered with OK', async () => {
    const confirm = vi.spyOn(window, 'confirm').mockReturnValue(false);
    mountApp();
    await openEditor();
    await createSavedReport();

    await userEvent.click(screen.getByTitle('Delete'));
    const question = await screen.findByRole('alertdialog');
    await userEvent.click(within(question).getByRole('button', { name: 'OK' }));

    await waitFor(() => expect(screen.getByText('No reports yet')).toBeInTheDocument());
    expect(confirm).not.toHaveBeenCalled();
  });

  it('asks in its own dialog before leaving an unsaved report', async () => {
    const confirm = vi.spyOn(window, 'confirm').mockReturnValue(false);
    mountApp();
    await openEditor();
    await userEvent.type(screen.getByLabelText('Patient name', { selector: '.sheet-cell' }), 'Mona');

    await userEvent.click(screen.getAllByRole('button', { name: /Back/ })[0]!);

    const question = await screen.findByRole('alertdialog');
    expect(question).toHaveTextContent('Unsaved changes. Leave anyway?');
    expect(confirm).not.toHaveBeenCalled();

    // Cancel keeps the clinician in the editor with what they typed.
    await userEvent.click(within(question).getByRole('button', { name: 'Cancel' }));
    expect(screen.getByLabelText('Patient name', { selector: '.sheet-cell' })).toHaveValue('Mona');
    expect(confirm).not.toHaveBeenCalled();
  });

  it('never uses a browser dialog anywhere in the sources', () => {
    // Comments may explain why the browser dialog is not used; a CALL may not.
    const offenders = sourceFiles(join(ROOT, 'src')).filter((file) =>
      readFileSync(file, 'utf8')
        .split('\n')
        .some((line) => !/^\s*(\/\/|\*|\/\*)/.test(line) && line.includes('window.confirm(')),
    );
    expect(offenders).toEqual([]);
  });
});
