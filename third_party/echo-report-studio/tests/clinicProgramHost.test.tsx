/**
 * The Echo module as the PATIENT REGISTER program really hosts it.
 *
 * Both hosts of the clinic program — `EchoStudioAssetInterceptor` on Android
 * and `EchoStudioLocalServer` on Windows — serve a page whose only native
 * global is `window.flutter_inappwebview`. The clinic program is a Flutter
 * app: it has no `window.Capacitor`, no `window.androidBridge` and no Electron
 * bridge. (That is the difference from `bundleLayout.test.tsx`, which has to
 * install a Capacitor runtime to imitate the SEPARATE Echo Studio APK.)
 *
 * This file therefore evaluates the production bundle on a page with NO
 * Capacitor global at all — the one thing a single-evaluation-per-file test
 * runner can only do in its own file — and records every request the app makes.
 * The claim under test is the one the owner asked about on 2026-12-24: the Echo
 * module inside the clinic program never goes to the network, so the separate
 * Echo Studio's own updater can never offer to install another APK inside it.
 */
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { createRecorderContext } from './setup';
import { PRODUCTION_BUNDLE_DIR } from './helpers/productionBundle';

interface HarnessWindow {
  __echoHarness?: { unmount(): void };
  __echoStart?: () => void;
  __echoReset?: () => Promise<void>;
  flutter_inappwebview?: { callHandler: () => Promise<unknown> };
}
const host = window as unknown as HarnessWindow;
const page = window as unknown as {
  Capacitor?: unknown;
  androidBridge?: unknown;
  echoBridge?: unknown;
  flutter_inappwebview?: { callHandler: () => Promise<unknown> };
};

/** Every URL the app asked the network for. */
let networkAttempts: string[] = [];

/** Clicks the control whose accessible name matches, the way a clinician does. */
function press(scope: ParentNode, name: RegExp): void {
  const button = Array.from(scope.querySelectorAll('button')).find((candidate) =>
    name.test(candidate.getAttribute('aria-label') ?? candidate.textContent ?? ''),
  );
  if (!button) throw new Error(`no button matching ${String(name)}`);
  button.click();
}

const sleep = (ms: number): Promise<void> => new Promise((resolve) => setTimeout(resolve, ms));

async function bootClinicProgram(platform: 'android' | 'windows'): Promise<void> {
  document.head.innerHTML = '';
  document.body.innerHTML = '<div id="root"></div>';
  document.documentElement.lang = 'ar';
  document.documentElement.dir = 'rtl';
  document.documentElement.setAttribute('data-patient-register-platform', platform);
  // The one native global the clinic program's WebView has.
  page.flutter_inappwebview = { callHandler: async () => ({ ok: true }) };

  networkAttempts = [];
  vi.stubGlobal('fetch', (input: unknown) => {
    networkAttempts.push(String(input));
    return Promise.reject(new TypeError('Failed to fetch'));
  });
  HTMLCanvasElement.prototype.getContext = function getContext() {
    return createRecorderContext() as unknown as CanvasRenderingContext2D;
  } as unknown as typeof HTMLCanvasElement.prototype.getContext;
  window.confirm = vi.fn(() => true);
  window.print = vi.fn(() => undefined);

  await import(/* @vite-ignore */ `${PRODUCTION_BUNDLE_DIR}/index.js`);
  const deadline = Date.now() + 5000;
  while (!host.__echoStart && Date.now() < deadline) await sleep(10);
  if (!host.__echoStart) throw new Error('production bundle did not register its entry');
  host.__echoStart!();
  const until = Date.now() + 5000;
  while (!document.querySelector('.app') && Date.now() < until) await sleep(10);
  await sleep(60);
  press(document.querySelector('nav[aria-label="primary"]')!, /New report|تقرير جديد/);
  const editor = Date.now() + 5000;
  while (!document.querySelector('.editor-page') && Date.now() < editor) await sleep(10);
  await sleep(60);
}

beforeEach(() => {
  localStorage.clear();
});

describe('production bundle inside the Patient Register program (no Capacitor on the page)', () => {
  it('leaves Capacitor reporting the web platform, never Android', async () => {
    // `@capacitor/core` creates its own global when the page has none, and
    // resolves the platform from it: with no native bridge injected by the
    // clinic program, that platform is `web` and nothing is native. The Echo
    // Studio updater starts with `if (!Capacitor.isNativePlatform() ||
    // Capacitor.getPlatform() !== 'android') return null;` — so it stops on its
    // first line inside the clinic program.
    await bootClinicProgram('android');
    const capacitor = page.Capacitor as { getPlatform: () => string; isNativePlatform: () => boolean };
    expect(capacitor.getPlatform()).toBe('web');
    expect(capacitor.isNativePlatform()).toBe(false);
    expect(page.androidBridge).toBeUndefined();
    expect(page.echoBridge).toBeUndefined();
  });

  it('never asks the network for anything in the Android program', async () => {
    await bootClinicProgram('android');
    await sleep(200);
    expect(networkAttempts).toEqual([]);
    expect(document.querySelector('.update-overlay')).toBeNull();
    expect(document.querySelector('#root > .app')!.className).toBe('app app-editor');
    expect(document.querySelector('.editor-rail')).toBeNull();
  });

  it('WOULD reach the network if that same page were a native Android one', async () => {
    // Proves the two scenarios above are not vacuous: the recorder really does
    // see the updater's request, and the reason it stays empty in the clinic
    // program is the platform the page reports, not a broken stub. Nothing here
    // changes the shipped app — the page is simply turned into the SEPARATE
    // Echo Studio APK's page, which is where that updater belongs.
    await bootClinicProgram('android');
    const capacitor = page.Capacitor as unknown as {
      getPlatform: () => string;
      isNativePlatform: () => boolean;
    };
    const realGetPlatform = capacitor.getPlatform;
    const realIsNativePlatform = capacitor.isNativePlatform;
    capacitor.getPlatform = () => 'android';
    capacitor.isNativePlatform = () => true;
    try {
      networkAttempts = [];
      await host.__echoReset!();
      await sleep(30);
      host.__echoStart!();
      const until = Date.now() + 5000;
      while (!document.querySelector('.app') && Date.now() < until) await sleep(10);
      await sleep(200);
      expect(networkAttempts.some((url) => url.includes('api.github.com'))).toBe(true);
    } finally {
      // Put the page back the way the clinic program serves it.
      capacitor.getPlatform = realGetPlatform;
      capacitor.isNativePlatform = realIsNativePlatform;
      await host.__echoReset!();
      await sleep(30);
    }
  });

  it('never asks the network for anything in the Windows program', async () => {
    await bootClinicProgram('windows');
    await sleep(200);
    expect(networkAttempts).toEqual([]);
    expect(document.querySelector('.update-overlay')).toBeNull();
    expect(document.querySelector('#root > .app')!.className).toBe('app app-editor app-editor-windows');
  });
});
