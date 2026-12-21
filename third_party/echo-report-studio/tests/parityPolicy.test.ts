import { existsSync, readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { describe, expect, it } from 'vitest';

/**
 * The standing rule of this repository: Android and Windows are one product, so
 * every change ships to both. The rule is written down for any agent or
 * developer in `AGENTS.md`; these checks keep that document alive and make
 * deleting it — or quietly weakening the guards — a test failure.
 */

const root = resolve(process.cwd());
const read = (path: string): string => readFileSync(resolve(root, path), 'utf8');

const AGENTS = read('AGENTS.md');
const README = read('README.md');

describe('Android/Windows parity policy', () => {
  it('documents the standing rule for every agent', () => {
    expect(AGENTS).toMatch(/كل تعديل/);
    expect(AGENTS).toMatch(/الأندرويد/);
    expect(AGENTS).toMatch(/الوندوز/);
    expect(AGENTS.toLowerCase()).toContain('android');
    expect(AGENTS.toLowerCase()).toContain('windows');
    // The same change, both shells, at the same quality.
    expect(AGENTS).toMatch(/same commit|نفس التغيير/i);
    expect(AGENTS).toMatch(/no patching|بدون ترقيع/i);
  });

  it('names the files that make the parity real', () => {
    for (const path of [
      'src/core/releases.ts',
      'src/platform/types.ts',
      'src/platform/androidUpdater.ts',
      'src/platform/desktopUpdater.ts',
      'electron/main.cjs',
    ]) {
      expect(AGENTS).toContain(path);
      expect(existsSync(resolve(root, path))).toBe(true);
    }
  });

  it('keeps the automatic guards in place', () => {
    expect(existsSync(resolve(root, 'tests/desktopParity.test.ts'))).toBe(true);
    expect(existsSync(resolve(root, 'tests/parityPolicy.test.ts'))).toBe(true);
    expect(AGENTS).toContain('tests/desktopParity.test.ts');
    expect(AGENTS).toContain('tests/parityPolicy.test.ts');

    const parity = read('tests/desktopParity.test.ts');
    // The IPC/bridge/organisation checks must still be asserted, not skipped.
    expect(parity).toContain('ipcMain');
    expect(parity).toContain('EchoBridge');
    expect(parity).toContain('electron-builder.yml');
    expect(parity).not.toContain('.skip(');
  });

  it('is discoverable from the tool-specific instruction files', () => {
    const copilot = read('.github/copilot-instructions.md');
    expect(copilot).toContain('AGENTS.md');
    expect(copilot.toLowerCase()).toContain('android');
    expect(copilot.toLowerCase()).toContain('windows');
    expect(copilot).toMatch(/same\s+commit/i);
    expect(copilot).toMatch(/no patching/i);
  });

  it('is discoverable from the README', () => {
    expect(README).toContain('AGENTS.md');
    expect(README).toContain('قاعدة ثابتة');
    expect(README.toLowerCase()).toContain('android');
    expect(README.toLowerCase()).toContain('windows');
  });

  it('keeps both shells buildable from CI', () => {
    const ci = read('.github/workflows/ci.yml');
    const desktop = read('.github/workflows/desktop.yml');
    expect(ci).toMatch(/npm run verify|npm test/);
    expect(desktop).toMatch(/electron-builder|desktop:dist/);
    expect(desktop).toContain('windows-latest');
  });
});
