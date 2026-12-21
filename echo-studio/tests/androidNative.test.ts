import { execFileSync } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { afterAll, describe, expect, it } from 'vitest';

const ROOT = process.cwd();
const SCRIPT = join(ROOT, 'scripts', 'android-native.mjs');
const NATIVE_SOURCES = join(
  ROOT,
  'native',
  'android',
  'app',
  'src',
  'main',
  'java',
  'iq',
  'drhassan',
  'echoreport',
);

const targets: string[] = [];
afterAll(() => {
  for (const target of targets) rmSync(target, { recursive: true, force: true });
});

function run(args: string[]): { status: number; stdout: string; stderr: string } {
  try {
    const stdout = execFileSync(process.execPath, [SCRIPT, ...args], { encoding: 'utf8' });
    return { status: 0, stdout, stderr: '' };
  } catch (error) {
    const failure = error as { status?: number; stdout?: string; stderr?: string };
    return { status: failure.status ?? 1, stdout: failure.stdout ?? '', stderr: failure.stderr ?? '' };
  }
}

describe('android native sources', () => {
  it('wires the WebView to Android’s print service (PrintManager)', () => {
    const plugin = readFileSync(join(NATIVE_SOURCES, 'EchoPrintPlugin.java'), 'utf8');
    // The print dialog must come from the platform print service, not window.print().
    expect(plugin).toContain('@CapacitorPlugin(name = "EchoPrint")');
    expect(plugin).toContain('Context.PRINT_SERVICE');
    expect(plugin).toContain('createPrintDocumentAdapter');
    // The report sheet is exactly A4 with its own margins.
    expect(plugin).toContain('PrintAttributes.MediaSize.ISO_A4');
  });

  it('registers the print plugin from MainActivity', () => {
    const activity = readFileSync(join(NATIVE_SOURCES, 'MainActivity.java'), 'utf8');
    expect(activity).toContain('package iq.drhassan.echoreport;');
    expect(activity).toContain('registerPlugin(EchoPrintPlugin.class)');
  });

  it('shows no native title bar, so the studio title is never duplicated', () => {
    // The only header is the in-page studio top bar. A native action bar
    // above the WebView repeats the same title on a second line.
    const activity = readFileSync(join(NATIVE_SOURCES, 'MainActivity.java'), 'utf8');
    expect(activity).toContain('getActionBar()');
    expect(activity).toContain('.hide()');
    const styles = readFileSync(join(ROOT, 'native/android/app/src/main/res/values/styles.xml'), 'utf8');
    expect(styles).toContain('name="AppTheme"');
    expect(styles).toContain('android:windowActionBar');
    expect(styles).toContain('false');
    expect(styles).toContain('android:windowNoTitle');
    // The generated manifest references the launch theme as well; both
    // styles must exist or AAPT resource linking fails.
    expect(styles).toContain('AppTheme.NoActionBarLaunch');
  });

  it('installs the first-party sources into the generated project', () => {
    const target = mkdtempSync(join(tmpdir(), 'echo-android-'));
    targets.push(target);
    // Simulates the CI step that follows `npx cap add android`.
    const install = run(['--target', target]);
    expect(install.status).toBe(0);
    expect(existsSync(join(target, 'app/src/main/java/iq/drhassan/echoreport/EchoPrintPlugin.java'))).toBe(
      true,
    );
    expect(existsSync(join(target, 'app/src/main/java/iq/drhassan/echoreport/MainActivity.java'))).toBe(true);
    // The no-action-bar AppTheme is installed too, not just the Java sources.
    expect(existsSync(join(target, 'app/src/main/res/values/styles.xml'))).toBe(true);
    // --check agrees the tree is complete.
    expect(run(['--check', '--target', target]).status).toBe(0);
  });

  it('fails --check when the generated project is missing the sources', () => {
    const target = mkdtempSync(join(tmpdir(), 'echo-android-'));
    targets.push(target);
    mkdirSync(join(target, 'app/src/main/java/iq/drhassan/echoreport'), { recursive: true });
    // A MainActivity without the registration must not pass silently.
    writeFileSync(
      join(target, 'app/src/main/java/iq/drhassan/echoreport/MainActivity.java'),
      'public class MainActivity {}\n',
    );
    expect(run(['--check', '--target', target]).status).toBe(1);
  });
});
