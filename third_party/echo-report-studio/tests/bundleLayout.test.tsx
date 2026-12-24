/**
 * Boots the PRODUCTION bundle (not the TypeScript sources) in jsdom the way
 * each Patient Register shell serves it:
 *
 *  - Windows program: `EchoStudioLocalServer` inlines the bundle into a page
 *    whose `<html>` carries `data-patient-register-platform="windows"`, next to
 *    the bridge shim. No `window.Capacitor`, no Electron bridge.
 *  - Android program: `EchoStudioAssetInterceptor` serves `index.html` with
 *    `data-patient-register-platform="android"` on a virtual HTTPS host; the
 *    Capacitor runtime defines `window.Capacitor`.
 *  - Plain browser / standalone Echo Studio: the same `index.html`, no mark.
 *
 * The layout each of them shows is what the owner of the app asked for on
 * 2026-12-24 («التعديل الأخير يخص برنامج الوندوز فقط الاندرويد يبقى كما هو»):
 * the side rail only in the Windows program, the previous top bar + action bar
 * everywhere else. The bundle is built by the global setup from the current
 * sources (see `helpers/productionBundle.ts`), so this can never check a stale
 * artefact; run with `ECHO_BUNDLE_FORK_ROOT=<checkout of the Echo Studio as it
 * was before the rail>` to run the same scenarios against that unmodified app.
 */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { createRecorderContext } from './setup';
import { PRODUCTION_BUNDLE_DIR } from './helpers/productionBundle';

type Shell = 'windows' | 'android' | 'browser' | 'electron';

/**
 * `ECHO_BUNDLE_FORK_ROOT`: a checkout of the Echo Studio as it was BEFORE the
 * Windows rail (the `echo-studio/` folder of the Patient Register repository is
 * one). When set, the whole file runs against that unmodified app instead of the
 * current sources — the proof that Android gets exactly what it had before.
 */
const FORK_RUN = Boolean(process.env.ECHO_BUNDLE_FORK_ROOT);

/**
 * Entry points the bundle puts on `window` so the harness can start and stop
 * it. They belong to the loaded page, not to the module: every scenario runs in
 * a fresh module graph (like a freshly loaded WebView) and finds the bundle the
 * first scenario loaded still there.
 */
interface HarnessWindow {
  __echoHarness?: { unmount(): void };
  __echoStart?: () => void;
  __echoReset?: () => Promise<void>;
}
const host = window as unknown as HarnessWindow;

/** Everything a page defines before the app starts and a later page must not inherit. */
interface PageGlobals extends HarnessWindow {
  androidBridge?: unknown;
  Capacitor?: unknown;
  echoBridge?: unknown;
  flutter_inappwebview?: unknown;
}

const page = window as unknown as PageGlobals;

/**
 * The Capacitor runtime of the Android WebView, in place BEFORE the bundle is
 * evaluated for the first time (see `forgetPreviousPage` for why that order
 * matters). The bundle's own copy of `@capacitor/core` adopts this object.
 */
const capacitorRuntime = {
  nativePromise: (plugin: string, method: string, options: unknown): Promise<unknown> =>
    answerNativeCall(plugin, method, options),
  PluginHeaders: [
    {
      name: 'Filesystem',
      methods: [
        { name: 'mkdir', rtype: 'promise' as const },
        { name: 'writeFile', rtype: 'promise' as const },
      ],
    },
    { name: 'EchoPrint', methods: [{ name: 'print', rtype: 'promise' as const }] },
  ],
};

/**
 * Drops what the previous page had on `window` (a new WebView starts without it).
 *
 * The `__echo…` entry points stay: they are the program itself, evaluated once
 * for this file. What the previous page left behind INSIDE the app — an open
 * database connection, the platform it resolved — is released by `resetApp()`.
 *
 * The native bridge goes, because it is what makes a page an Android page. The
 * Capacitor global itself stays: Capacitor registers the app's plugins once,
 * while the bundle is evaluated, and remembers the platform and the native
 * method headers of that moment. Whether the page IS an Android page is decided
 * by `androidBridge` alone — which is exactly what `CapacitorAdapter.isAvailable()`
 * asks, so a browser or Windows page never reaches the Android adapter.
 */
function forgetPreviousPage(): void {
  delete page.androidBridge;
  delete page.echoBridge;
  delete page.flutter_inappwebview;
  page.Capacitor ??= capacitorRuntime;
}

// The Android runtime has to be in place before the bundle is evaluated for the
// first time, so it is put on the page here, at module scope, and not per scenario.
page.androidBridge = {};
page.Capacitor = capacitorRuntime;

/** What `window.confirm` answers (the app asks before leaving unsaved changes). */
let confirmAnswer = true;

/** The `<a download>` elements the app clicked to hand over a file. */
let clickedDownloads: { href: string; download: string }[] = [];

/**
 * The Capacitor global the BUNDLE created when it was evaluated.
 *
 * The shipped bundle carries its own copy of `@capacitor/core`, and that copy
 * initialises `window.Capacitor` when the bundle first runs. The app's Android
 * adapter talks to THAT object, so the harness keeps hold of it: the simulated
 * page deletes `window.Capacitor` between scenarios, exactly as a new WebView
 * would start without it, while the app keeps the reference it captured.
 */
let bundleCapacitor: unknown = null;

/**
 * Loads the bundle for one simulated page.
 *
 * The app of one file is evaluated once by the test runner, exactly like one
 * copy of the program; a page that is loaded again is therefore made fresh
 * explicitly (`resetEchoApp`: unmount, close the database connection, forget
 * the resolved platform) instead of by a second evaluation the runner would
 * never perform. The bundle registers its entry points itself, asynchronously.
 */
async function loadBundle(): Promise<void> {
  await import(/* @vite-ignore */ `${PRODUCTION_BUNDLE_DIR}/index.js`);
  bundleCapacitor ??= page.Capacitor ?? null;
  const deadline = Date.now() + 5000;
  while (!host.__echoStart && Date.now() < deadline) await sleep(10);
  if (!host.__echoStart) throw new Error('production bundle did not register its entry');
}

/** Unmounts the app and waits for React to release it. */
async function unmountApp(): Promise<void> {
  host.__echoHarness?.unmount();
  await sleep(20);
}

/**
 * Returns the app to the state of a page that has just been loaded: unmounted,
 * with no database connection open and no platform resolved yet. The database
 * CONTENT is untouched — that belongs to the device, not to the page.
 */
async function resetApp(): Promise<void> {
  if (!host.__echoReset) return;
  await host.__echoReset();
  await sleep(20);
}

/**
 * The database belongs to the running page, so every scenario gets its own
 * empty IndexedDB: the store list of a fresh page starts empty, exactly like a
 * new WebView or a reloaded loopback page. (Deleting a database from a second
 * realm while the bundle's own handle is open never completes in the fake.)
 */
async function wipeDatabase(): Promise<void> {
  const { IDBFactory } = await import('fake-indexeddb');
  (globalThis as { indexedDB: IDBFactory }).indexedDB = new IDBFactory();
}

/**
 * The page the app runs in, with nothing of a previous page left in it.
 *
 * The database is deliberately NOT touched here: two scenarios load the page a
 * second time and expect the settings the first page stored to be there — on
 * the same device, the storage outlives the page. Wiping happens once per
 * scenario, in `beforeEach`.
 */
async function freshDocument(): Promise<void> {
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
  // Spies are rebuilt per scenario so their call counts start at zero.
  electronBridge = null;
  for (const spy of Object.values(androidNative)) spy.mockClear();
  delete (window.navigator as { userAgent?: string }).userAgent;
  delete (window as { isSecureContext?: boolean }).isSecureContext;
  await unmountApp();
  forgetPreviousPage();
  await resetApp();
  document.head.innerHTML = '';
  document.body.innerHTML = '<div id="root"></div>';
  const root = document.documentElement;
  root.removeAttribute('data-patient-register-platform');
  root.lang = 'en';
  root.dir = 'ltr';
  confirmAnswer = true;
}

/** What the app gets when it decodes a picture (`new Image()`). */
interface FakeImage {
  src: string;
  decoding: string;
  alt: string;
  onload: (() => void) | null;
  onerror: (() => void) | null;
}

/** A doctor's answer, or a refusal, for the next picture the app decodes. */
let imageAnswers: ((image: FakeImage) => void)[] = [];

/** One transparent pixel of each format the sheet can be exported in. */
const PNG_PIXEL =
  'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';
const JPEG_PIXEL =
  'data:image/jpeg;base64,/9j/4AAQSkZJRgABAQEASABIAAD/2wBDAP//////////////////////////////////////////////////////////////////////////////////////wAALCAABAAEBAREA/8QAFAABAAAAAAAAAAAAAAAAAAAAA//aAAgBAQAAPwB//9k=';

/**
 * The network of the machine this suite runs on: none.
 *
 * The app makes a QUIET start-up check for a newer release on the two shells
 * that can install one (Android and the packaged desktop build). The bundle
 * under test is built with `VITE_APP_VERSION = '0.0.0-test'` (see
 * `helpers/productionBundle.ts`), so that check always finds a real, newer
 * release on GitHub and puts «Update available» over the editor — or does not,
 * depending on how fast the runner's connection answered that second. A suite
 * whose assertions are about the editor's layout must not depend on that, and
 * must not reach the internet at all.
 *
 * Every request is therefore refused here, the way a clinic computer without
 * internet refuses it. The app is expected to start normally anyway — that is
 * the documented behaviour of the check («Offline start-up: the clinician can
 * retry from Settings»). `networkAttempts` records what the app tried, so the
 * scenario «starts without internet» proves the code path ran and coped instead
 * of having been switched off for the test.
 */
let networkAttempts: string[] = [];

function stubOfflineNetwork(): void {
  networkAttempts = [];
  vi.stubGlobal('fetch', (input: unknown) => {
    networkAttempts.push(String(input));
    return Promise.reject(new TypeError('Failed to fetch'));
  });
}

/** Stands in for the browser pieces jsdom does not have: dialogs, canvas, downloads. */
function stubBrowser(): void {
  stubOfflineNetwork();
  URL.createObjectURL = vi.fn(() => 'blob:echo');
  URL.revokeObjectURL = vi.fn();
  window.confirm = vi.fn(() => confirmAnswer);
  // A browser that opens its print dialog fires `beforeprint` first.
  window.print = vi.fn(() => {
    window.dispatchEvent(new Event('beforeprint'));
  });
  clickedDownloads = [];
  vi.spyOn(HTMLAnchorElement.prototype, 'click').mockImplementation(function click(this: HTMLAnchorElement) {
    clickedDownloads.push({
      href: this.getAttribute('href') ?? '',
      download: this.getAttribute('download') ?? '',
    });
  });
  // jsdom has no canvas; a recorder stands in for it so the sheet can be
  // painted and exported (the same stub as `setup.ts`).
  HTMLCanvasElement.prototype.getContext = function getContext() {
    return createRecorderContext() as unknown as CanvasRenderingContext2D;
  } as unknown as typeof HTMLCanvasElement.prototype.getContext;
  HTMLCanvasElement.prototype.toDataURL = function toDataURL(this: HTMLCanvasElement, type?: string) {
    return type === 'image/jpeg' ? JPEG_PIXEL : PNG_PIXEL;
  } as unknown as typeof HTMLCanvasElement.prototype.toDataURL;
  // The clinic logo is decoded through `new Image()`: nothing loads in jsdom,
  // so every picture is answered by the next queued answer (or fails).
  imageAnswers = [];
  vi.stubGlobal('Image', function FakeImageConstructor(this: FakeImage) {
    const image: FakeImage = { src: '', decoding: '', alt: '', onload: null, onerror: null };
    Object.defineProperty(image, 'src', {
      set: (value: string) => {
        void value;
        imageAnswers.shift()?.(image);
      },
    });
    return image;
  });
}

/** The bridge the Electron build of Echo Studio exposes to the page. */
interface ElectronBridge {
  platform: 'desktop';
  saveExport: ReturnType<typeof vi.fn>;
  saveBackup: ReturnType<typeof vi.fn>;
  pickFile: ReturnType<typeof vi.fn>;
  print: ReturnType<typeof vi.fn>;
  readClipboardText: ReturnType<typeof vi.fn>;
  revealPath: ReturnType<typeof vi.fn>;
  appVersion: ReturnType<typeof vi.fn>;
  checkUpdate: ReturnType<typeof vi.fn>;
  downloadUpdate: ReturnType<typeof vi.fn>;
  installUpdate: ReturnType<typeof vi.fn>;
  onUpdateProgress: ReturnType<typeof vi.fn>;
}

let electronBridge: ElectronBridge | null = null;

function installElectronBridge(): void {
  electronBridge = {
    platform: 'desktop',
    saveExport: vi.fn(async () => ({ location: 'C:/Docs' })),
    saveBackup: vi.fn(async () => ({ location: 'C:/Docs' })),
    pickFile: vi.fn(async () => null),
    print: vi.fn(async () => undefined),
    readClipboardText: vi.fn(async () => ''),
    revealPath: vi.fn(async () => undefined),
    appVersion: vi.fn(async () => '1.0.19'),
    checkUpdate: vi.fn(async () => null),
    downloadUpdate: vi.fn(async () => 'C:/x'),
    installUpdate: vi.fn(async () => undefined),
    onUpdateProgress: vi.fn(() => () => undefined),
  };
  page.echoBridge = electronBridge;
}

/**
 * Spies on the native plugins the real Capacitor runtime reaches through the
 * Android WebView's bridge (`Capacitor.Plugins.<Name>.<method>` calls
 * `Capacitor.nativePromise(<Name>, <method>, options)`).
 */
const androidNative = {
  mkdir: vi.fn(async (_options: unknown) => undefined),
  writeFile: vi.fn(async (options: { path: string; data: string }) => ({
    uri: `file:///documents/${options.path}`,
  })),
  print: vi.fn(async (_options: unknown) => undefined),
};

/**
 * The native plugins of the Android app, as the Capacitor bridge names them:
 * `Capacitor.nativePromise('<Plugin>', '<method>', options)`. Anything the app
 * calls that is not listed here answers with an empty result, exactly like a
 * plugin the installed app does not provide.
 */
const nativePlugins: Record<string, Record<string, (options: never) => unknown>> = {
  filesystem: {
    mkdir: (options) => androidNative.mkdir(options),
    writeFile: (options) => androidNative.writeFile(options),
  },
  echoprint: {
    print: (options) => androidNative.print(options),
  },
};

/** Answers one native call of the bridge the Android WebView injects. */
function answerNativeCall(plugin: string, method: string, options: unknown): Promise<unknown> {
  const handler = nativePlugins[plugin.toLowerCase()]?.[method];
  return handler ? Promise.resolve(handler(options as never)) : Promise.resolve({});
}

/**
 * The Capacitor runtime of the Android WebView, built by the real
 * `@capacitor/core`: with `window.androidBridge` present it reports the
 * `android` platform and hands every plugin call to the native bridge.
 */
async function installCapacitor(): Promise<void> {
  // The Android WebView injects `androidBridge` before any page script runs,
  // and Capacitor builds its global around it, resolving the platform from the
  // bridge on every call. Both copies are wired up: the one the bundle carries
  // (the app's own adapter uses it) and the one this file imports.
  page.androidBridge = {};
  const runtime = await import('@capacitor/core');
  const targets = new Set(
    [bundleCapacitor, page.Capacitor, runtime.Capacitor].filter(
      (value) => value !== null && value !== undefined,
    ),
  );
  for (const target of targets) {
    const capacitor = target as {
      nativePromise?: typeof answerNativeCall;
      PluginHeaders?: { name: string; methods: { name: string; rtype: 'promise' }[] }[];
    };
    capacitor.nativePromise = answerNativeCall;
    capacitor.PluginHeaders = capacitorRuntime.PluginHeaders;
  }
  page.Capacitor = (bundleCapacitor ?? capacitorRuntime) as unknown;
}

async function boot(shell: Shell): Promise<void> {
  await freshDocument();
  stubBrowser();
  if (shell === 'windows') {
    document.documentElement.setAttribute('data-patient-register-platform', 'windows');
    // The shim EchoStudioLocalServer serves on Windows.
    page.flutter_inappwebview = { callHandler: async () => ({ ok: true }) };
  }
  if (shell === 'android') {
    document.documentElement.setAttribute('data-patient-register-platform', 'android');
    await installCapacitor();
  }
  if (shell === 'electron') {
    // The packaged desktop app: an `http:` page with the preload bridge, the
    // same Chrome/Edge engine the Windows program's WebView uses, no mark.
    Object.defineProperty(window, 'isSecureContext', { configurable: true, value: false });
    Object.defineProperty(window.navigator, 'userAgent', {
      configurable: true,
      value:
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) EchoStudio/1.0.19 Chrome/140.0.0.0 Electron/38.8.6 Safari/537.36',
    });
    installElectronBridge();
  }
  await loadBundle();
  host.__echoStart!();
}

const sleep = (ms: number): Promise<void> => new Promise((resolve) => setTimeout(resolve, ms));
const tick = (): Promise<void> => sleep(40);

/** Polls until `check` stops throwing; fails the test with the last reason after five seconds. */
async function settle(check: () => void, label: string): Promise<void> {
  const deadline = Date.now() + 5000;
  for (;;) {
    try {
      check();
      return;
    } catch (error) {
      if (Date.now() > deadline) throw new Error(`${label}: ${(error as Error).message}`);
      await sleep(10);
    }
  }
}

/** A wait that only reports whether the condition came true (for things that must NOT happen, see `quiet`). */
async function waitFor(check: () => boolean): Promise<boolean> {
  const deadline = Date.now() + 3000;
  while (!check()) {
    if (Date.now() > deadline) return false;
    await sleep(10);
  }
  return true;
}

/** Text a button shows beside its icon (icon-only buttons show none). */
function visibleText(button: Element): string[] {
  return Array.from(button.children)
    .filter((child) => child.tagName.toLowerCase() !== 'svg')
    .map((child) => (child.textContent ?? '').replace(/\s+/g, ' ').trim());
}

/** What a screen reader announces for a button: its label, or its text. */
function accessibleName(element: Element): string {
  return (element.getAttribute('aria-label') ?? element.textContent ?? '').replace(/\s+/g, ' ').trim();
}

function buttons(scope: ParentNode): HTMLButtonElement[] {
  return Array.from(scope.querySelectorAll('button'));
}

function describeButtons(scope: ParentNode): string {
  return buttons(scope).map(accessibleName).join(' | ');
}

function buttonNamed(scope: ParentNode, name: string | RegExp): HTMLButtonElement {
  const found = buttons(scope).find((button) => {
    const accessible = accessibleName(button);
    return typeof name === 'string' ? accessible === name : name.test(accessible);
  });
  if (!found) throw new Error(`no button "${String(name)}" in: ${describeButtons(scope)}`);
  return found;
}

async function click(element: HTMLElement): Promise<void> {
  element.click();
  await tick();
}

/** Loads the page and starts a new report from the primary navigation. */
async function openEditor(): Promise<void> {
  await settle(() => {
    if (!document.querySelector('.app')) throw new Error('app not mounted');
  }, 'mount');
  await tick();
  const nav = document.querySelector('nav[aria-label="primary"]')!;
  await click(buttonNamed(nav, /New report|تقرير جديد/));
  await settle(() => {
    if (!document.querySelector('.editor-page')) throw new Error('editor not shown');
  }, 'open editor');
  await tick();
}

function sheetField(label: string): HTMLInputElement {
  const labels = Array.from(document.querySelectorAll<HTMLInputElement>('input.sheet-cell')).map((element) =>
    element.getAttribute('aria-label'),
  );
  const input = Array.from(document.querySelectorAll<HTMLInputElement>('input.sheet-cell')).find(
    (element) => element.getAttribute('aria-label') === label,
  );
  if (!input) throw new Error(`no sheet field "${label}" in: ${labels.join(' | ')}`);
  return input;
}

function fieldValue(label: string): string {
  return sheetField(label).value;
}

/** Types into any text field the way the browser reports it to React. */
function typeInto(input: HTMLInputElement, value: string): void {
  if (input.disabled || input.readOnly) throw new Error('field cannot be typed in');
  const setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')!.set!;
  setter.call(input, value);
  input.dispatchEvent(new Event('input', { bubbles: true }));
}

/** Types into a sheet field the way the browser reports it to React. */
function typeField(label: string, value: string): void {
  typeInto(sheetField(label), value);
}

/** Patient names on the reports the archive lists for a patient folder (what the clinician sees). */
function archivedPatientNames(): string[] {
  return Array.from(document.querySelectorAll('.patient-list .patient-item .patient-name')).map(
    (name) => name.textContent ?? '',
  );
}

function withoutCells(shape: Shape): Omit<Shape, 'sheetCells'> {
  const { sheetCells: _cells, ...rest } = shape;
  return rest;
}

/** Where the app looks for the patient's name field, in either language. */
/**
 * The label of the patient's name field.
 *
 * The printed sheet is the same A4 page in both languages, so this label is
 * always the one of the template — «Patient name» — even in the Arabic
 * interface. It is found by scanning, so a future translation of the sheet
 * itself would not break these tests.
 */
function nameFieldLabel(): string | undefined {
  return Array.from(document.querySelectorAll('input.sheet-cell'))
    .map((input) => input.getAttribute('aria-label') ?? '')
    .find((label) => ['Patient name', 'اسم المريض'].includes(label));
}

/** Lets everything the app started in the background finish, as a click in the app would. */
async function quiet(): Promise<void> {
  for (let round = 0; round < 3; round += 1) await tick();
}

/** «Settings» from the top bar of the archive, a language, then back to the report being written. */
async function switchLanguageFromSettings(language: 'en' | 'ar'): Promise<void> {
  const topbar = document.querySelector('#root > .app > header.topbar')!;
  await click(buttonNamed(topbar, /Settings|الإعدادات/));
  const choices: Record<typeof language, string> = { en: 'English', ar: 'العربية' };
  await click(buttonNamed(document.querySelector('.settings-panel')!, choices[language]));
  const resume = language === 'ar' ? 'متابعة التقرير' : 'Resume report';
  await click(buttonNamed(document.querySelector('#root > .app > header.topbar')!, resume));
  await tick();
}

/** «Settings» from the Windows rail, a language, then back to the report being written. */
async function switchLanguageFromRail(language: 'en' | 'ar'): Promise<void> {
  const rail = document.querySelector('.editor-rail')!;
  await click(buttonNamed(rail, /Settings|الإعدادات/));
  const choices: Record<typeof language, string> = { en: 'English', ar: 'العربية' };
  await click(buttonNamed(document.querySelector('.settings-panel')!, choices[language]));
  const resume = language === 'ar' ? 'متابعة التقرير' : 'Resume report';
  await click(buttonNamed(document.querySelector('#root > .app > header.topbar')!, resume));
  await settle(() => {
    if (!document.querySelector('.editor-page')) throw new Error('editor not shown');
  }, 'back in the editor');
  await tick();
}

/** The canvas of the editable sheet inside the page body. */
function sheetCanvas(): HTMLCanvasElement {
  const canvas = document.querySelector<HTMLCanvasElement>('.editor-page canvas.sheet-canvas');
  if (!canvas) throw new Error('no sheet canvas in the page');
  return canvas;
}

function paintedText(canvas: HTMLCanvasElement): string[] {
  return ((canvas.getContext('2d') as unknown as { calls?: string[] } | null)?.calls ?? []).filter((call) =>
    call.startsWith('fillText '),
  );
}

/** The DOM shape of the editor — what the stylesheet's selectors act on. */
function editorShape() {
  const app = document.querySelector('#root > .app')!;
  const editor = app.querySelector('.editor')!;
  const toolbar = app.querySelector('[role="toolbar"]')!;
  const rail = app.querySelector('.editor-rail');
  const cells = Array.from(document.querySelectorAll('input.sheet-cell'));
  return {
    appClass: app.className,
    topbar: app.querySelector(':scope > header.topbar') !== null,
    rail: app.querySelector(':scope > aside.editor-rail') !== null,
    toolbarInRail: toolbar.closest('.editor-rail') !== null,
    toolbarAboveSheet:
      editor.firstElementChild === toolbar && editor.children[1]?.classList.contains('editor-grid') === true,
    orientation: toolbar.getAttribute('aria-orientation'),
    toolbarButtons: Array.from(toolbar.querySelectorAll('button')).map(accessibleName),
    toolbarLabelsVisible: Array.from(toolbar.querySelectorAll('button')).map((button) =>
      visibleText(button).filter((part) => part !== ''),
    ),
    railButtons: rail ? Array.from(rail.querySelectorAll('button')).map(accessibleName) : null,
    railSaveState: rail?.querySelector('.save-state')?.textContent ?? null,
    saveStateInToolbar: toolbar.querySelector('.save-state')?.textContent ?? null,
    sheetCells: cells.map((input) => input.getAttribute('aria-label')),
    sheetCellCount: cells.length,
    patientCellDir: cells.find((input) => input.getAttribute('dir') === 'auto')?.getAttribute('dir') ?? null,
    hasSheetCanvas: document.querySelector('.editor-page canvas.sheet-canvas') !== null,
    hasPrintLayer: document.querySelector('.editor .print-sheet [data-testid="sheet-image"]') !== null,
    dir: document.documentElement.dir,
    lang: document.documentElement.lang,
  };
}

type Shape = ReturnType<typeof editorShape>;

/**
 * How many fields the printed sheet offers, in either language: Age, Study date,
 * Patient name, Referring physician, LVEF, PASP, LVEDD, TAPSE, IVS, Aortic ring,
 * LA dimension and Ascending aorta. The two narrative boxes are not cells.
 */
const SHEET_CELL_COUNT = 12;

/**
 * The editor of the Windows program: one side rail with every control, the
 * sheet in the rest of the window. A new report is an unsaved draft, so the
 * save-state chip reads «Unsaved changes» until it is saved.
 */
const WINDOWS_RAIL = {
  appClass: 'app app-editor app-editor-windows',
  topbar: false,
  rail: true,
  toolbarInRail: true,
  toolbarAboveSheet: false,
  orientation: 'vertical',
  toolbarButtons: ['← Back', 'Export image · 3×', 'Print'],
  // In the rail export and print show their label beside the icon; the back
  // button and the icon-only parts carry their text as a plain text node.
  toolbarLabelsVisible: [[], ['Export image'], ['Print']],
  railButtons: ['Search', 'Settings', '← Back', 'Export image · 3×', 'Print', 'Archive', 'New report'],
  railSaveState: 'Unsaved changes',
  saveStateInToolbar: 'Unsaved changes',
  sheetCellCount: SHEET_CELL_COUNT,
  patientCellDir: 'auto',
  hasSheetCanvas: true,
  hasPrintLayer: true,
  dir: 'ltr',
  lang: 'en',
};

/** The same rail in the Electron build, which also offers to send the report to the patient's file. */
const ELECTRON_RAIL_BUTTONS = [
  'Search',
  'Settings',
  '← Back',
  'Export image · 3×',
  'Print',
  'Archive',
  'New report',
];

/** The same rail once the clinic app handed a patient over: the report can be sent to the file. */
const PATIENT_RAIL_BUTTONS = [
  'Search',
  'Settings',
  '← Back',
  'Save to patient',
  'Export image · 3×',
  'Print',
  'Archive',
  'New report',
];

/** The editor Android and the browser had before the Windows rail. */
const BEFORE_THE_RAIL = {
  appClass: 'app app-editor',
  topbar: true,
  rail: false,
  toolbarInRail: false,
  toolbarAboveSheet: true,
  orientation: 'horizontal',
  toolbarButtons: ['← Back', 'Export image · 3×', 'Print'],
  // Export and print are icon-only in the horizontal action bar.
  toolbarLabelsVisible: [[], [], []],
  railButtons: null,
  railSaveState: null,
  saveStateInToolbar: 'Unsaved changes',
  sheetCellCount: SHEET_CELL_COUNT,
  patientCellDir: 'auto',
  hasSheetCanvas: true,
  hasPrintLayer: true,
  dir: 'ltr',
  lang: 'en',
};

/**
 * The same editor, as the upstream `echo-studio/` build has it.
 *
 * The unmodified app still carries the «Draft conclusion» button that was
 * removed from this fork on 2026-12-24, so its action bar has one entry more.
 */
const BEFORE_THE_RAIL_UPSTREAM = {
  ...BEFORE_THE_RAIL,
  toolbarButtons: ['← Back', 'Draft conclusion', 'Export image · 3×', 'Print'],
  toolbarLabelsVisible: [[], ['Draft conclusion'], [], []],
};

beforeEach(async () => {
  localStorage.clear();
  await freshDocument();
  // Every scenario starts on a device whose Echo database is empty — otherwise
  // the language one scenario switched to would still be set in the next.
  await wipeDatabase();
});

afterEach(async () => {
  networkAttempts = [];
  await unmountApp();
  forgetPreviousPage();
  document.documentElement.removeAttribute('data-patient-register-platform');
});

// ---------------------------------------------------------------------------
// Scenarios. Each one boots the real bundle in a fresh document, exactly like
// one freshly loaded WebView, and looks at what the clinician would see.
// ---------------------------------------------------------------------------

describe.skipIf(FORK_RUN)('production bundle: the Windows program has the side rail', () => {
  it('shows every control in the side rail beside the sheet (page marked by the Windows loopback server)', async () => {
    await boot('windows');
    await openEditor();
    const shape = editorShape();
    expect(withoutCells(shape)).toEqual(WINDOWS_RAIL);
    expect(shape.toolbarButtons).toEqual(['← Back', 'Export image · 3×', 'Print']);
    // The conclusion is written by the clinician: nothing in the app offers to
    // draft one any more.
    expect(document.body.textContent).not.toMatch(/Draft conclusion|حساب Conclusion/);
    expect(shape.sheetCells).toContain('Patient name');
    expect(nameFieldLabel()).toBe('Patient name');
  });

  it('gives the sheet the rest of the window, complete and with no zoom control', async () => {
    await boot('windows');
    await openEditor();
    const app = document.querySelector('#root > .app')!;
    // The rail is a sibling of the main area — never on top of the sheet.
    expect(Array.from(app.children).map((child) => child.className)).toEqual([
      'editor-rail',
      'main main-editor',
    ]);
    expect(app.querySelector('.editor-rail .editor-page')).toBeNull();
    expect(app.querySelector('.editor-rail .editor-grid')).toBeNull();
    expect(app.querySelector('.editor-rail [role="toolbar"]')).not.toBeNull();
    expect(app.querySelector('.main-editor .editor-page')).not.toBeNull();
    expect(document.querySelectorAll('[role="toolbar"]')).toHaveLength(1);
    // One A4 sheet with its canvas and its editable cells.
    const page = document.querySelector('.editor-page')!;
    expect(page.querySelector('.sheet canvas.sheet-canvas')).not.toBeNull();
    expect(page.querySelector('.sheet[data-page-size="a4"]')).not.toBeNull();
    expect(page.querySelectorAll('input.sheet-cell')).toHaveLength(SHEET_CELL_COUNT);
    expect(page.querySelectorAll('.sheet-entry')).toHaveLength(SHEET_CELL_COUNT);
    // The painted A4 page lives in the hidden print layer beside the grid.
    expect(document.querySelector('.editor .print-sheet [data-testid="sheet-image"]')).not.toBeNull();
    // No pinch/zoom control of any kind: the page's own buttons are only the
    // two narrative editors' formatting tools, and none of them zooms.
    const pageButtons = Array.from(page.querySelectorAll('button')).map(accessibleName);
    expect(pageButtons.filter((name) => /zoom|%|fit|تكبير|تصغير/i.test(name))).toEqual([]);
    expect(
      pageButtons.filter(
        (name) =>
          !/^(Bold|Italic|Underline|List|Bulleted list|Numbered list|Bullet list|Copy|Paste|Undo|Redo|مسح|عريض|مائل|تسطير|قائمة)$/.test(
            name,
          ),
      ),
    ).toEqual([]);
    expect(document.body.textContent).not.toMatch(/\bzoom\b/i);
  });

  it('gives the side rail to the Electron build of Echo Studio too', async () => {
    // The standalone Windows program of Echo Studio itself: one side column,
    // the labelled stack, the bridge instead of browser downloads and print.
    await boot('electron');
    await openEditor();
    expect(withoutCells(editorShape())).toEqual({ ...WINDOWS_RAIL, railButtons: ELECTRON_RAIL_BUTTONS });
    expect(await waitFor(() => electronBridge!.appVersion.mock.calls.length > 0)).toBe(true);

    const rail = document.querySelector('.editor-rail')!;
    typeField('Patient name', 'Huda Sami');
    typeField('Age', '45');
    await tick();
    await click(buttonNamed(rail, /Export image/));
    await settle(() => {
      if (!electronBridge!.saveExport.mock.calls.length) throw new Error('nothing handed to the shell');
    }, 'export image');
    const [fileName, bytes, mimeType] = electronBridge!.saveExport.mock.calls[0]!;
    expect(fileName).toMatch(/\.png$/);
    expect(bytes).toBeInstanceOf(Uint8Array);
    expect(mimeType).toBe('image/png');
    expect(clickedDownloads).toHaveLength(0);

    await click(buttonNamed(rail, 'Print'));
    await settle(() => {
      if (!electronBridge!.print.mock.calls.length) throw new Error('no print job');
    }, 'print');
    expect(window.print).not.toHaveBeenCalled();
  });

  it('has no rail in the archive and in settings, only in the editor', async () => {
    await boot('windows');
    await settle(() => {
      if (!document.querySelector('.app')) throw new Error('app not mounted');
    }, 'mount');
    const app = document.querySelector('#root > .app')!;
    expect(app.className).toBe('app');
    expect(app.querySelector('.editor-rail')).toBeNull();
    expect(app.querySelector(':scope > header.topbar')).not.toBeNull();
    expect(buttons(app.querySelector(':scope > header.topbar')!).map(accessibleName)).toEqual([
      'Search',
      'Settings',
      'Archive',
      'New report',
    ]);

    await click(buttonNamed(app.querySelector(':scope > header.topbar')!, 'Settings'));
    expect(document.querySelector('.settings-panel')).not.toBeNull();
    expect(document.querySelector('#root > .app')!.className).toBe('app');
    expect(document.querySelector('.editor-rail')).toBeNull();
    expect(document.querySelector('#root > .app > header.topbar')).not.toBeNull();
  });

  it('shows the Arabic rail: back, saved state, export image, print, archive, settings, new report', async () => {
    await boot('windows');
    await openEditor();
    await switchLanguageFromRail('ar');
    await settle(() => {
      if (document.documentElement.lang !== 'ar') throw new Error('interface not in Arabic yet');
    }, 'arabic interface');
    const shape = editorShape();
    expect(shape).toMatchObject({
      appClass: 'app app-editor app-editor-windows',
      rail: true,
      topbar: false,
      dir: 'rtl',
      lang: 'ar',
      orientation: 'vertical',
      patientCellDir: 'auto',
      hasSheetCanvas: true,
      hasPrintLayer: true,
    });
    expect(shape.railSaveState).toBe('تغييرات غير محفوظة');
    expect(shape.saveStateInToolbar).toBe('تغييرات غير محفوظة');
    expect(shape.railButtons).toEqual([
      'بحث',
      'الإعدادات',
      '← رجوع',
      'تصدير صورة · 3×',
      'طباعة',
      'الأرشيف',
      'تقرير جديد',
    ]);
    expect(shape.toolbarLabelsVisible).toEqual([[], ['تصدير صورة'], ['طباعة']]);
    expect(shape.toolbarButtons).toEqual(['← رجوع', 'تصدير صورة · 3×', 'طباعة']);
    // The printed sheet keeps the labels of the A4 template in both languages;
    // what turns Arabic is everything the app itself says.
    expect(shape.sheetCells).toContain('Patient name');
    expect(shape.sheetCells).toContain('LVEF');
    expect(nameFieldLabel()).toBe('Patient name');
    expect(document.body.textContent).not.toMatch(/Draft conclusion|حساب Conclusion/);
  });

  it('asks for the patient before printing, then prints and saves from the rail', async () => {
    await boot('windows');
    await openEditor();
    const rail = document.querySelector('.editor-rail')!;

    // Too early: the in-app alert explains what is missing, nothing prints.
    await click(buttonNamed(rail, 'Print'));
    const alert = document.querySelector('[role="alertdialog"]');
    expect(alert?.textContent).toContain('Enter the patient name and age first.');
    expect(window.print).not.toHaveBeenCalled();
    await click(buttonNamed(alert!, 'OK'));
    expect(document.querySelector('[role="alertdialog"]')).toBeNull();

    typeField('Patient name', 'سارة علي');
    typeField('Age', '33');
    await tick();
    expect(rail.querySelector('.save-state')?.textContent).toBe('Unsaved changes');
    const painted = paintedText(sheetCanvas()).join('\n');
    expect(painted).not.toContain('سارة علي');

    await click(buttonNamed(rail, 'Print'));
    await settle(() => {
      if (!document.body.textContent?.includes('Report saved')) throw new Error('not saved');
    }, 'saved');
    expect(window.print).toHaveBeenCalledTimes(1);
    expect(rail.querySelector('.save-state')?.textContent).toBe('Saved');

    await click(buttonNamed(rail, '← Back'));
    await settle(() => {
      if (document.querySelector('.editor-page')) throw new Error('still in the editor');
    }, 'back to archive');
    await quiet();
    const app = document.querySelector('#root > .app')!;
    expect(app.className).toBe('app');
    expect(app.querySelector('.editor-rail')).toBeNull();
    expect(app.querySelector(':scope > header.topbar')).not.toBeNull();
    expect(window.confirm).not.toHaveBeenCalled();
    expect(archivedPatientNames()).toContain('سارة علي');
  });

  it('downloads the sheet image from the rail', async () => {
    await boot('windows');
    await openEditor();
    const rail = document.querySelector('.editor-rail')!;
    typeField('Patient name', 'Ahmad Ali');
    typeField('Age', '54');
    await tick();
    await click(buttonNamed(rail, /Export image/));
    await settle(() => {
      if (!vi.mocked(URL.createObjectURL).mock.calls.length) throw new Error('no image rendered');
    }, 'export image');
    expect(vi.mocked(URL.createObjectURL).mock.calls[0]![0]).toBeInstanceOf(Blob);
    expect((vi.mocked(URL.createObjectURL).mock.calls[0]![0] as Blob).type).toBe('image/png');
    await settle(() => {
      if (!document.body.textContent?.includes('Exported to')) throw new Error('no confirmation');
    }, 'export confirmation');
    expect(rail.querySelector('.save-state')?.textContent).toBe('Saved');
    expect(clickedDownloads).toHaveLength(1);
    expect(clickedDownloads[0]!.href).toBe('blob:echo');
    expect(clickedDownloads[0]!.download).toMatch(/\.png$/);
  });

  it('opens settings, the archive search and a new report from the rail without losing the sheet', async () => {
    await boot('windows');
    await openEditor();
    const rail = document.querySelector('.editor-rail')!;
    typeField('Patient name', 'Mona');

    // Settings: the rail gives way to the plain top bar and comes back.
    await click(buttonNamed(rail, 'Settings'));
    expect(document.querySelector('.settings-panel')).not.toBeNull();
    expect(document.querySelector('.editor-rail')).toBeNull();
    expect(document.querySelector('#root > .app')!.className).toBe('app');
    const topbar = document.querySelector('#root > .app > header.topbar')!;
    expect(buttons(topbar.querySelector('nav[aria-label="primary"]')!).map(accessibleName)).toEqual([
      'Archive',
      'Resume report',
      'New report',
    ]);
    await click(buttonNamed(topbar, 'Resume report'));
    await settle(() => {
      if (!document.querySelector('.editor-rail')) throw new Error('rail not back');
    }, 'resume');
    expect(fieldValue('Patient name')).toBe('Mona');

    // Archive: the search opens in the page body, the top bar replaces the rail.
    await click(buttonNamed(document.querySelector('.editor-rail')!, 'Search'));
    await settle(() => {
      if (!document.querySelector('.searchbar input[type="search"]')) throw new Error('search not open');
    }, 'search');
    expect(document.querySelector('#root > .app')!.className).toBe('app');
    expect(document.querySelector('#root > .app > header.topbar')).not.toBeNull();
    expect(document.querySelector('.searchbar')!.closest('.editor-rail')).toBeNull();
    const search = document.querySelector<HTMLInputElement>('.searchbar input[type="search"]')!;
    typeInto(search, 'Mona');
    expect(search.value).toBe('Mona');

    await click(buttonNamed(document.querySelector('#root > .app > header.topbar')!, 'Resume report'));
    await settle(() => {
      if (!document.querySelector('.editor-rail')) throw new Error('rail not back');
    }, 'resume after search');
    expect(fieldValue('Patient name')).toBe('Mona');

    // New report: still the rail, and a new empty sheet.
    await click(buttonNamed(document.querySelector('.editor-rail')!, 'New report'));
    await tick();
    expect(editorShape().appClass).toBe('app app-editor app-editor-windows');
    expect(fieldValue('Patient name')).toBe('');
  });

  it('closes the unsaved-changes question in Arabic: staying keeps the rail, leaving shows the archive', async () => {
    await boot('windows');
    await openEditor();
    await switchLanguageFromRail('ar');
    typeField('Patient name', 'علي حسن');
    await tick();

    // The question is asked INSIDE the app: the Windows WebView can be created
    // without a script-dialog delegate, and `window.confirm` would then answer
    // «no» silently — the Back button would look dead.
    confirmAnswer = false;
    await click(buttonNamed(document.querySelector('.editor-rail')!, '← رجوع'));
    const question = document.querySelector('[role="alertdialog"]');
    expect(question?.textContent).toContain('توجد تغييرات غير محفوظة. هل تريد الخروج؟');
    expect(window.confirm).not.toHaveBeenCalled();

    // «إلغاء» keeps the clinician in the editor with everything they typed.
    await click(buttonNamed(question!, 'إلغاء'));
    expect(document.querySelector('[role="alertdialog"]')).toBeNull();
    expect(document.querySelector('.editor-rail')).not.toBeNull();
    expect(document.querySelector('#root > .app')!.className).toBe('app app-editor app-editor-windows');
    expect(fieldValue('Patient name')).toBe('علي حسن');

    // …and «موافق» really leaves.
    await click(buttonNamed(document.querySelector('.editor-rail')!, '← رجوع'));
    await click(buttonNamed(document.querySelector('[role="alertdialog"]')!, 'موافق'));
    await settle(() => {
      if (document.querySelector('.editor-page')) throw new Error('still in the editor');
    }, 'back to archive');
    await quiet();
    expect(window.confirm).not.toHaveBeenCalled();
    const app = document.querySelector('#root > .app')!;
    expect(app.className).toBe('app');
    expect(app.querySelector('.editor-rail')).toBeNull();
    expect(document.querySelector('nav[aria-label="primary"]')).not.toBeNull();
  });

  it('opens the report being written, with the rail, when the clinic app asks for it', async () => {
    // The Patient Register app hands a patient to the Echo page with an event;
    // the editor it opens has to be the Windows one too.
    await boot('windows');
    window.dispatchEvent(
      new CustomEvent('patient-register-context', {
        detail: { patientId: 'p-1', patient: { name: 'زينب كريم', age: '40', referredBy: '' } },
      }),
    );
    await settle(() => {
      if (!document.querySelector('.editor-page')) throw new Error('editor not shown');
    }, 'patient context');
    await tick();
    const shape = editorShape();
    expect(shape.appClass).toBe('app app-editor app-editor-windows');
    expect(shape.rail).toBe(true);
    expect(shape.sheetCells).toContain('Patient name');
    // With a patient handed over, the rail offers to send the conclusion to the
    // patient's file — the one entry that only exists in that case.
    expect(shape.railButtons).toEqual(PATIENT_RAIL_BUTTONS);
    expect(shape.railSaveState).toBe('Unsaved changes');
  });
});

describe('production bundle: the app starts on a machine without internet', () => {
  // Both the current sources and the unmodified upstream app behave this way.
  it('opens the editor on Android with no update dialog after the release check fails', async () => {
    await boot('android');
    await openEditor();
    // The check is fire-and-forget; give it the moment it would need to put a
    // dialog on the screen, then prove there is none.
    expect(await waitFor(() => networkAttempts.length > 0)).toBe(true);
    await tick();
    expect(document.querySelector('.update-overlay')).toBeNull();
    expect(document.querySelector('#root > .app')!.className).toBe('app app-editor');
    // It really did ask GitHub for the latest release, and really was refused.
    expect(networkAttempts.some((url) => url.includes('api.github.com'))).toBe(true);
  });

  it('opens the editor in the packaged desktop build with no update dialog either', async () => {
    await boot('electron');
    await openEditor();
    await tick();
    expect(document.querySelector('.update-overlay')).toBeNull();
    expect(document.querySelector('#root > .app')!.className).toBe('app app-editor app-editor-windows');
  });
});

describe('production bundle: Android and the browser keep the editor from before the Windows rail', () => {
  const expected = () => (FORK_RUN ? BEFORE_THE_RAIL_UPSTREAM : BEFORE_THE_RAIL);
  // The upstream app still offers to draft the conclusion; this fork does not.
  const expectedButtons = (language: 'en' | 'ar'): string[] => {
    if (language === 'ar') {
      return FORK_RUN
        ? ['← رجوع', 'حساب Conclusion', 'تصدير صورة · 3×', 'طباعة']
        : ['← رجوع', 'تصدير صورة · 3×', 'طباعة'];
    }
    return FORK_RUN
      ? ['← Back', 'Draft conclusion', 'Export image · 3×', 'Print']
      : ['← Back', 'Export image · 3×', 'Print'];
  };

  it('shows the top bar and the action bar above the sheet on Android', async () => {
    await boot('android');
    await openEditor();
    const shape = editorShape();
    expect(withoutCells(shape)).toEqual(expected());
    expect(shape.toolbarButtons).toEqual(expectedButtons('en'));
    expect(shape.sheetCells).toContain('Patient name');
    expect(nameFieldLabel()).toBe('Patient name');
  });

  it('has the action bar directly above the sheet, in the page flow, on Android', async () => {
    await boot('android');
    await openEditor();
    const app = document.querySelector('#root > .app')!;
    expect(
      Array.from(app.children).map((child) => `${child.tagName.toLowerCase()}.${child.className}`),
    ).toEqual(['header.topbar', 'main.main main-editor']);
    expect(app.querySelector('.editor-rail')).toBeNull();
    expect(app.querySelector('.action-bar')!.closest('.editor-rail')).toBeNull();
    const editor = app.querySelector('.editor')!;
    expect(editor.firstElementChild).toBe(app.querySelector('.action-bar'));
    expect(editor.children[1]?.classList.contains('editor-grid')).toBe(true);
    expect(document.querySelectorAll('[role="toolbar"]')).toHaveLength(1);
    const page = document.querySelector('.editor-page')!;
    expect(page.querySelector('.sheet canvas.sheet-canvas')).not.toBeNull();
    expect(page.querySelector('.sheet[data-page-size="a4"]')).not.toBeNull();
    expect(page.querySelectorAll('input.sheet-cell')).toHaveLength(SHEET_CELL_COUNT);
    expect(
      Array.from(page.querySelectorAll('button'))
        .map(accessibleName)
        .filter((name) => /zoom|%|fit|تكبير|تصغير/i.test(name)),
    ).toEqual([]);
    expect(document.body.textContent).not.toMatch(/\bzoom\b/i);
  });

  it('shows the same editor in a plain browser', async () => {
    await boot('browser');
    await openEditor();
    expect(withoutCells(editorShape())).toEqual(expected());
  });

  it('has no rail and no Windows class in the archive on Android', async () => {
    await boot('android');
    await settle(() => {
      if (!document.querySelector('.app')) throw new Error('app not mounted');
    }, 'mount');
    const app = document.querySelector('#root > .app')!;
    expect(app.className).toBe('app');
    expect(app.querySelector('.editor-rail')).toBeNull();
    expect(buttons(app.querySelector(':scope > header.topbar')!).map(accessibleName)).toEqual([
      'Search',
      'Settings',
      'Archive',
      'New report',
    ]);
  });

  it('keeps Android in that layout in Arabic too', async () => {
    await boot('android');
    await openEditor();
    await switchLanguageFromSettings('ar');
    await settle(() => {
      if (!document.querySelector('.editor-page')) throw new Error('editor not shown');
    }, 'arabic editor');

    const shape = editorShape();
    expect(shape).toMatchObject({
      appClass: 'app app-editor',
      topbar: true,
      rail: false,
      toolbarAboveSheet: true,
      orientation: 'horizontal',
      dir: 'rtl',
      lang: 'ar',
    });
    expect(shape.toolbarButtons).toEqual(expectedButtons('ar'));
    expect(shape.toolbarLabelsVisible).toEqual(FORK_RUN ? [[], ['حساب Conclusion'], [], []] : [[], [], []]);
    expect(shape.railButtons).toBeNull();
    expect(shape.sheetCells).toContain('Patient name');
    expect(shape.sheetCells).toContain('LVEF');
    expect(nameFieldLabel()).toBe('Patient name');
    // In the editor the top bar carries the app navigation only: the editor
    // actions themselves are in the horizontal action bar below it.
    expect(buttons(document.querySelector('#root > .app > header.topbar')!).map(accessibleName)).toEqual([
      'بحث',
      'الإعدادات',
      'الأرشيف',
      'تقرير جديد',
    ]);
  });

  it('prints from the action bar on Android and returns to the archive', async () => {
    await boot('android');
    await openEditor();
    const toolbar = document.querySelector('[role="toolbar"]')!;
    expect(toolbar.closest('.editor')!.firstElementChild).toBe(toolbar);
    expect(toolbar.closest('.editor-rail')).toBeNull();
    typeField('Patient name', 'سارة علي');
    typeField('Age', '33');
    await tick();
    await click(buttonNamed(toolbar, 'Print'));
    await settle(() => {
      if (!document.body.textContent?.includes('Report saved')) throw new Error('not saved');
    }, 'saved');
    expect(androidNative.print).toHaveBeenCalledWith({ jobName: 'Echo Report' });
    expect(window.print).not.toHaveBeenCalled();
    expect(toolbar.querySelector('.save-state')?.textContent).toBe('Saved');
    await click(buttonNamed(toolbar, '← Back'));
    await settle(() => {
      if (document.querySelector('.editor-page')) throw new Error('still in the editor');
    }, 'back to archive');
    await quiet();
    const app = document.querySelector('#root > .app')!;
    expect(app.className).toBe('app');
    expect(app.querySelector('.editor-rail')).toBeNull();
    expect(app.querySelector(':scope > header.topbar')).not.toBeNull();
    expect(archivedPatientNames()).toContain('سارة علي');
  });

  it('downloads the sheet image from the action bar on Android', async () => {
    await boot('android');
    await openEditor();
    const toolbar = document.querySelector('[role="toolbar"]')!;
    typeField('Patient name', 'Ahmad Ali');
    typeField('Age', '54');
    await tick();
    await click(buttonNamed(toolbar, /Export image/));
    await settle(() => {
      if (!androidNative.writeFile.mock.calls.length) throw new Error('no file written');
    }, 'export image');
    const written = androidNative.writeFile.mock.calls[0]![0];
    expect(written.path).toMatch(/^echo\/.+\.png$/);
    expect(written.data.length).toBeGreaterThan(0);
    await settle(() => {
      if (!document.body.textContent?.includes('Exported to')) throw new Error('no confirmation');
    }, 'export confirmation');
    expect(toolbar.querySelector('.save-state')?.textContent).toBe('Saved');
  });

  it('starts in the layout it was last used in when the page is loaded again on Android', async () => {
    await boot('android');
    await openEditor();
    await switchLanguageFromSettings('ar');
    await tick();
    // A new page: same device, same storage, the mark the interceptor writes.
    await freshDocument();
    stubBrowser();
    document.documentElement.setAttribute('data-patient-register-platform', 'android');
    await installCapacitor();
    await loadBundle();
    host.__echoStart!();
    await settle(() => {
      if (!document.querySelector('.app')) throw new Error('app not mounted');
    }, 'mount');
    await tick();
    expect(document.documentElement.lang).toBe('ar');
    expect(document.querySelector('#root > .app')!.className).toBe('app');
    expect(document.querySelector('.editor-rail')).toBeNull();
    const topbar = document.querySelector('#root > .app > header.topbar')!;
    await click(buttonNamed(topbar, 'تقرير جديد'));
    await settle(() => {
      if (!document.querySelector('.editor-page')) throw new Error('editor not shown');
    }, 'open editor');
    expect(editorShape()).toMatchObject({
      appClass: 'app app-editor',
      topbar: true,
      rail: false,
      toolbarAboveSheet: true,
      dir: 'rtl',
      lang: 'ar',
    });
  });

  it('opens the editor from the clinic app on Android in the same layout', async () => {
    await boot('android');
    window.dispatchEvent(
      new CustomEvent('patient-register-context', {
        detail: { patientId: 'p-1', patient: { name: 'زينب كريم', age: '40', referredBy: '' } },
      }),
    );
    await settle(() => {
      if (!document.querySelector('.editor-page')) throw new Error('editor not shown');
    }, 'patient context');
    await tick();
    const shape = editorShape();
    expect(shape.appClass).toBe('app app-editor');
    expect(shape.rail).toBe(false);
    expect(shape.topbar).toBe(true);
  });

  it.skipIf(FORK_RUN)(
    'never gives a Capacitor Android page the Windows rail, whatever its mark says',
    async () => {
      // Defence in depth: an Android WebView that somehow carried the Windows mark.
      await freshDocument();
      stubBrowser();
      document.documentElement.setAttribute('data-patient-register-platform', 'windows');
      await installCapacitor();
      await loadBundle();
      host.__echoStart!();
      await openEditor();
      expect(editorShape().appClass).toBe('app app-editor');
      expect(document.querySelector('.editor-rail')).toBeNull();
    },
  );

  it.skipIf(FORK_RUN)(
    'gives the Windows rail to a Capacitor runtime that does not report Android',
    async () => {
      // Only the Android platform or the Android mark keep the old layout: the
      // Capacitor global by itself decides nothing.
      await freshDocument();
      stubBrowser();
      document.documentElement.setAttribute('data-patient-register-platform', 'windows');
      page.Capacitor = {
        getPlatform: () => 'web',
        isNativePlatform: () => false,
        isPluginAvailable: () => false,
        registerPlugin: () => ({}),
      };
      await loadBundle();
      host.__echoStart!();
      await openEditor();
      expect(editorShape().appClass).toBe('app app-editor app-editor-windows');
    },
  );
});
