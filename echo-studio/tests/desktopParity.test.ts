import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { describe, expect, it } from 'vitest';

const root = resolve(process.cwd());
const read = (path: string): string => readFileSync(resolve(root, path), 'utf8');

const MAIN = read('electron/main.cjs');
const PRELOAD = read('electron/preload.cjs');
const BUILDER = read('electron-builder.yml');
const ADAPTER = read('src/platform/electronAdapter.ts');
const CAPACITOR = read('capacitor.config.ts');
const PACKAGE = JSON.parse(read('package.json')) as { version: string; build?: unknown; main?: string };

/** Channels the preload bridge asks the main process for. */
function invokedChannels(source: string): string[] {
  return [...source.matchAll(/ipcRenderer\.invoke\('([^']+)'/g)].map((match) => match[1]!);
}

/** Channels the main process answers. */
function handledChannels(source: string): string[] {
  return [...matchAll(/ipcMain\.handle\('([^']+)'/g, source)].map((match) => match[1]!);
}

function matchAll(pattern: RegExp, source: string): RegExpMatchArray[] {
  return [...source.matchAll(pattern)];
}

const INVOKED = invokedChannels(PRELOAD);
const HANDLED = handledChannels(MAIN);

describe('Windows shell parity with the Android app', () => {
  it('answers every IPC channel the bridge calls, and nothing is unused', () => {
    expect(INVOKED.length).toBeGreaterThan(5);
    for (const channel of INVOKED) expect(HANDLED).toContain(channel);
    for (const channel of HANDLED) expect(INVOKED).toContain(channel);
  });

  it('exposes every member of the declared bridge interface', () => {
    const body = /export interface EchoBridge \{([\s\S]*?)\n\}/.exec(ADAPTER)?.[1] ?? '';
    const members = [...body.matchAll(/^\s{2}(\w+)\(/gm)].map((match) => match[1]!);
    expect(members).toEqual(
      expect.arrayContaining([
        'saveExport',
        'saveBackup',
        'pickFile',
        'print',
        'readClipboardText',
        'revealPath',
        'appVersion',
        'checkUpdate',
        'downloadUpdate',
        'installUpdate',
        'onUpdateProgress',
      ]),
    );
    for (const member of members) {
      expect(PRELOAD).toContain(`${member}:`);
    }
  });

  it('keeps the renderer isolated from node and the filesystem', () => {
    expect(MAIN).toContain('contextIsolation: true');
    expect(MAIN).toContain('nodeIntegration: false');
    expect(MAIN).toContain('sandbox: true');
    expect(PRELOAD).not.toMatch(/require\('fs'\)|require\('node:fs'\)|require\('child_process'\)/);
    expect(PRELOAD).not.toContain("exposeInMainWorld('require'");
    // Windows may not open a second window or embed foreign content.
    expect(MAIN).toContain("setWindowOpenHandler(() => ({ action: 'deny' }))");
    expect(MAIN).toContain("on('will-attach-webview'");
  });

  it('checks the same release the Android build checks', () => {
    expect(MAIN).toContain('https://api.github.com/repos/kinanmjeed88/D.hassan/releases/latest');
    expect(MAIN).toContain("'/kinanmjeed88/D.hassan/releases/download/'");
    expect(MAIN).toContain("url.protocol === 'https:'");
    expect(MAIN).toContain("url.hostname === 'github.com'");
    // The renderer must never fetch a release itself.
    expect(read('src/ui/hooks/useAppUpdate.ts')).not.toContain('fetch(');
    expect(read('src/platform/desktopUpdater.ts')).not.toContain('fetch(');
  });

  it('downloads only exe installers into its own update folder', () => {
    expect(MAIN).toContain('function updatesRoot()');
    expect(MAIN).toContain('safeRelativePath(fileName)');
    expect(MAIN).toContain("endsWith('.exe')");
    expect(MAIN).toContain('root + path.sep');
    expect(MAIN).toContain('installer-launch-failed');
  });

  it('quits after launching the installer so NSIS can replace the app', () => {
    expect(MAIN).toMatch(/shell\.openPath\(resolved\)/);
    expect(MAIN).toMatch(/setTimeout\(\(\) => app\.quit\(\), 1500\)/);
  });

  it('ships a Windows 10/11 x64 build with a per-user installer', () => {
    expect(BUILDER).toContain('productName: Echo Report Studio');
    expect(BUILDER).toContain('target: nsis');
    expect(BUILDER).toContain('target: portable');
    expect(BUILDER).toContain('arch: [x64]');
    expect(BUILDER).toContain('oneClick: false');
    expect(BUILDER).toContain('perMachine: false');
    expect(BUILDER).toContain('allowElevation: true');
    // An upgrade or uninstall must never drop the clinic's archive.
    expect(BUILDER).toContain('deleteAppDataOnUninstall: false');
    expect(BUILDER).toContain('asar: true');
  });

  it('uses the same application identity on both platforms', () => {
    const appId = /appId: (.+)/.exec(BUILDER)?.[1]?.trim();
    expect(appId).toBe('iq.drhassan.echoreport');
    expect(CAPACITOR).toContain(`appId: '${appId}'`);
    // Windows notifications and installs need the identifier at runtime too.
    expect(MAIN).toContain(`app.setAppUserModelId('${appId}')`);
  });

  it('starts the packaged window on the built renderer, never a remote page', () => {
    expect(MAIN).toContain("loadFile(path.join(__dirname, '..', 'dist', 'index.html'))");
    expect(MAIN).not.toMatch(/loadURL\('https?:/);
    expect(PACKAGE.main).toBe('electron/main.cjs');
  });

  it('agrees with the app version the release workflow publishes', () => {
    expect(PACKAGE.version).toMatch(/^\d+\.\d+\.\d+$/);
    // The installer name is derived from that version, not hard-coded.
    expect(BUILDER).toContain("artifactName: 'EchoReportStudio-${version}-${arch}.${ext}'");
  });
});
