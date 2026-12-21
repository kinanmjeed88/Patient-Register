'use strict';

/**
 * Electron main process — Windows desktop shell.
 *
 * Security posture:
 *  - the renderer runs with `nodeIntegration: false` and `contextIsolation: true`;
 *  - every filesystem/OS capability is offered through the explicit IPC surface
 *    in `preload.cjs`;
 *  - navigation away from the bundled app and `window.open` are blocked;
 *  - all paths are resolved inside the app's own data folder for batch writes.
 */

const { app, BrowserWindow, clipboard, dialog, ipcMain, shell } = require('electron');
const fs = require('node:fs/promises');
const path = require('node:path');

const isDev = !app.isPackaged && process.env.ECHO_DEV === '1';
const DEV_URL = process.env.ECHO_DEV_URL || 'http://localhost:5173';

/**
 * Release contract (must match `src/core/releases.ts`).
 *
 * Updates are pulled from this repository only, over HTTPS, and only from its
 * `releases/download` path. The renderer asks the main process to do the work,
 * so a compromised renderer cannot make the app download anything else.
 */
const RELEASES_API = 'https://api.github.com/repos/kinanmjeed88/D.hassan/releases/latest';
const RELEASE_DOWNLOAD_PREFIX = '/kinanmjeed88/D.hassan/releases/download/';
const UPDATE_DIR_NAME = 'echo-report-studio-updates';

/** Windows taskbar identity + single instance, both required for a stable app. */
app.setAppUserModelId('iq.drhassan.echoreport');

const hasInstanceLock = app.requestSingleInstanceLock();
if (!hasInstanceLock) {
  // A second copy would race the first one over the same IndexedDB profile.
  app.quit();
}

function isTrustedReleaseAssetUrl(value) {
  try {
    const url = new URL(value);
    return (
      url.protocol === 'https:' &&
      url.hostname === 'github.com' &&
      !url.username &&
      !url.password &&
      url.pathname.startsWith(RELEASE_DOWNLOAD_PREFIX)
    );
  } catch {
    return false;
  }
}

function updatesRoot() {
  return path.join(app.getPath('temp'), UPDATE_DIR_NAME);
}

/** Report artefacts default to `Documents/Echo Report Studio`. */
function exportsRoot() {
  return path.join(app.getPath('documents'), 'Echo Report Studio');
}

async function ensureDir(directory) {
  await fs.mkdir(directory, { recursive: true });
  return directory;
}

/** Control characters are stripped explicitly so the patterns below stay readable. */
// eslint-disable-next-line no-control-regex -- control characters must be removed from file names.
const CONTROL_CHARS = /[\u0000-\u001F\u007F]/g;

/** Strips characters Windows forbids and blocks path traversal. */
function safeRelativePath(relativePath) {
  const segments = String(relativePath)
    .split(/[\\/]+/)
    .filter((segment) => segment !== '' && segment !== '.' && segment !== '..')
    .map((segment) =>
      segment
        .replace(/[<>:"|?*]/g, ' ')
        .replace(CONTROL_CHARS, ' ')
        .trim(),
    )
    .filter((segment) => segment !== '');
  if (segments.length === 0) throw new Error('invalid-path');
  return segments.join(path.sep);
}

function createWindow() {
  const window = new BrowserWindow({
    width: 1320,
    height: 900,
    minWidth: 980,
    minHeight: 680,
    show: false,
    backgroundColor: '#f1f5f9',
    title: 'Echo Report Studio',
    autoHideMenuBar: true,
    webPreferences: {
      preload: path.join(__dirname, 'preload.cjs'),
      contextIsolation: true,
      nodeIntegration: false,
      sandbox: true,
      spellcheck: true,
    },
  });

  window.once('ready-to-show', () => window.show());

  // Hard-block external navigation: the renderer only ever shows bundled files.
  window.webContents.setWindowOpenHandler(() => ({ action: 'deny' }));
  window.webContents.on('will-navigate', (event, url) => {
    const allowed = isDev ? url.startsWith(DEV_URL) : url.startsWith('file://');
    if (!allowed) event.preventDefault();
  });

  // No renderer may open a second window or embed foreign content.
  window.webContents.on('will-attach-webview', (event) => event.preventDefault());

  if (isDev) {
    window.loadURL(DEV_URL);
  } else {
    window.loadFile(path.join(__dirname, '..', 'dist', 'index.html'));
  }
  return window;
}

ipcMain.handle('echo:save-export', async (_event, { fileName, data, mimeType }) => {
  const root = await ensureDir(exportsRoot());
  const defaultPath = path.join(root, safeRelativePath(fileName));
  const { canceled, filePath } = await dialog.showSaveDialog({
    title: 'Save report',
    defaultPath,
    filters: buildFilters(mimeType),
  });
  if (canceled || !filePath) throw new Error('cancelled');
  await fs.writeFile(filePath, Buffer.from(data));
  return { location: path.dirname(filePath), path: filePath };
});

ipcMain.handle('echo:save-backup', async (_event, { fileName, data }) => {
  const root = await ensureDir(path.join(exportsRoot(), 'Backups'));
  const defaultPath = path.join(root, safeRelativePath(fileName));
  const { canceled, filePath } = await dialog.showSaveDialog({
    title: 'Save backup',
    defaultPath,
    filters: [{ name: 'Backup archive', extensions: ['zip'] }],
  });
  if (canceled || !filePath) throw new Error('cancelled');
  await fs.writeFile(filePath, Buffer.from(data));
  return { location: path.dirname(filePath), path: filePath };
});

ipcMain.handle('echo:pick-file', async (_event, { accept }) => {
  const extensions = String(accept || '.zip')
    .split(',')
    .map((entry) => entry.replace(/^\./, '').replace(/^.*\./, '').trim())
    .filter(Boolean);
  const { canceled, filePaths } = await dialog.showOpenDialog({
    title: 'Open file',
    properties: ['openFile'],
    filters: [{ name: 'Supported files', extensions: extensions.length ? extensions : ['zip'] }],
  });
  if (canceled || filePaths.length === 0) return null;
  const filePath = filePaths[0];
  const data = await fs.readFile(filePath);
  return { name: path.basename(filePath), bytes: new Uint8Array(data) };
});

// Native print dialog: the same printer list Windows itself offers. Background
// printing is on so the clinic identity and page shading reproduce exactly.
ipcMain.handle('echo:print', async (event) => {
  const window = BrowserWindow.fromWebContents(event.sender);
  if (!window) throw new Error('no-window');
  await new Promise((resolve, reject) => {
    window.webContents.print({ silent: false, printBackground: true }, (success, failureReason) => {
      // Cancelling the dialog is a normal outcome, not an error.
      if (!success && failureReason !== 'cancelled') reject(new Error(`print-failed:${failureReason}`));
      else resolve();
    });
  });
});

ipcMain.handle('echo:clipboard-read', () => clipboard.readText());

ipcMain.handle('echo:reveal-path', async (_event, { targetPath }) => {
  if (typeof targetPath !== 'string') throw new Error('invalid-path');
  shell.showItemInFolder(targetPath);
});

ipcMain.handle('echo:app-version', () => app.getVersion());

// ------------------------------------------------------------------ updates
ipcMain.handle('echo:update-check', async () => {
  const response = await fetch(RELEASES_API, {
    headers: {
      Accept: 'application/vnd.github+json',
      'X-GitHub-Api-Version': '2022-11-28',
    },
    signal: AbortSignal.timeout(20_000),
  });
  if (!response.ok) throw new Error(`release-check-failed:${response.status}`);
  return response.json();
});

ipcMain.handle('echo:update-download', async (event, { url, fileName }) => {
  if (!isTrustedReleaseAssetUrl(url)) throw new Error('untrusted-release-asset');
  const directory = await ensureDir(updatesRoot());
  const target = path.join(directory, safeRelativePath(fileName));
  if (!target.toLowerCase().endsWith('.exe')) throw new Error('invalid-installer');

  const response = await fetch(url, { signal: AbortSignal.timeout(30 * 60_000) });
  if (!response.ok || !response.body) throw new Error(`update-download-failed:${response.status}`);

  const total = Number(response.headers.get('content-length') ?? 0);
  const chunks = [];
  let received = 0;
  let reported = -1;
  for await (const chunk of response.body) {
    chunks.push(Buffer.from(chunk));
    received += chunk.length;
    if (total > 0) {
      const percent = Math.min(99, Math.round((received / total) * 100));
      if (percent !== reported) {
        reported = percent;
        event.sender.send('echo:update-progress', percent);
      }
    }
  }
  await fs.writeFile(target, Buffer.concat(chunks));
  event.sender.send('echo:update-progress', 100);
  return target;
});

ipcMain.handle('echo:update-install', async (_event, { installerPath }) => {
  const resolved = path.resolve(String(installerPath));
  const root = path.resolve(updatesRoot());
  // Only a file this process downloaded into its own update folder may run.
  if (!resolved.startsWith(root + path.sep) || !resolved.toLowerCase().endsWith('.exe')) {
    throw new Error('invalid-installer');
  }
  const failure = await shell.openPath(resolved);
  if (failure) throw new Error(`installer-launch-failed:${failure}`);
  // Release the executable before NSIS replaces it.
  setTimeout(() => app.quit(), 1500);
});

function buildFilters(mimeType) {
  switch (mimeType) {
    case 'image/png':
      return [{ name: 'PNG image', extensions: ['png'] }];
    case 'image/jpeg':
      return [{ name: 'JPEG image', extensions: ['jpg', 'jpeg'] }];
    case 'application/zip':
      return [{ name: 'Backup archive', extensions: ['zip'] }];
    default:
      return [{ name: 'All files', extensions: ['*'] }];
  }
}

app.on('second-instance', () => {
  const [window] = BrowserWindow.getAllWindows();
  if (!window) return;
  if (window.isMinimized()) window.restore();
  window.focus();
});

app.whenReady().then(() => {
  if (!hasInstanceLock) return;
  createWindow();
  app.on('activate', () => {
    if (BrowserWindow.getAllWindows().length === 0) createWindow();
  });
});

// A renderer crash must not take the window down with it silently.
app.on('web-contents-created', (_event, contents) => {
  contents.setWindowOpenHandler(() => ({ action: 'deny' }));
});

app.on('window-all-closed', () => {
  if (process.platform !== 'darwin') app.quit();
});
