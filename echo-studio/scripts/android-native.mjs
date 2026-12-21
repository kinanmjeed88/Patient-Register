#!/usr/bin/env node
/**
 * Installs the first-party Android sources into the Capacitor project.
 *
 * `npx cap add android` generates `android/` from Capacitor's own template on
 * every build, so the repo keeps its native sources (the print plugin, the
 * MainActivity that registers it, and the AppTheme) in `native/android/` and
 * this script copies them over the generated tree. Run it right after
 * `cap add android`, or at any point on an existing project — the files are
 * full sources, not patches. The AppTheme matters: it declares no native
 * action bar, so Android never draws its own title line above the WebView
 * next to the studio's in-page top bar (which contains the title already).
 *
 * Usage:
 *   node scripts/android-native.mjs                # install into ./android
 *   node scripts/android-native.mjs --check        # verify the files are present
 *   node scripts/android-native.mjs --target DIR   # install into DIR
 */
import { cpSync, existsSync, mkdirSync, readFileSync, rmSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, join, resolve } from 'node:path';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const SOURCE = join(ROOT, 'native', 'android');

const REQUIRED_FILES = [
  'app/src/main/java/iq/drhassan/echoreport/EchoPrintPlugin.java',
  'app/src/main/java/iq/drhassan/echoreport/MainActivity.java',
  'app/src/main/res/values/styles.xml',
];

function parseArgs(argv) {
  const args = { check: false, target: join(ROOT, 'android') };
  for (let i = 0; i < argv.length; i += 1) {
    if (argv[i] === '--check') args.check = true;
    else if (argv[i] === '--target') {
      i += 1;
      args.target = resolve(process.cwd(), argv[i] ?? '');
    } else {
      throw new Error(`unknown argument: ${argv[i]}`);
    }
  }
  return args;
}

function verify(target) {
  const problems = [];
  for (const relative of REQUIRED_FILES) {
    const path = join(target, relative);
    if (!existsSync(path)) {
      problems.push(`missing: ${relative}`);
      continue;
    }
    const text = readFileSync(path, 'utf8');
    if (relative.endsWith('EchoPrintPlugin.java') && !text.includes('createPrintDocumentAdapter')) {
      problems.push(`no print adapter in ${relative}`);
    }
    if (relative.endsWith('MainActivity.java') && !text.includes('registerPlugin(EchoPrintPlugin.class)')) {
      problems.push(`plugin not registered in ${relative}`);
    }
    if (relative.endsWith('MainActivity.java') && !text.includes('getActionBar()')) {
      // Without this, a template action bar reappears above the WebView and
      // the studio title is shown twice (native bar + in-page top bar).
      problems.push(`native action bar not hidden in ${relative}`);
    }
    if (relative.endsWith('styles.xml') && !text.includes('android:windowActionBar')) {
      problems.push(`AppTheme does not disable the native action bar in ${relative}`);
    }
    if (relative.endsWith('styles.xml') && !text.includes('AppTheme.NoActionBarLaunch')) {
      // The generated manifest references the launch theme too; without it
      // AAPT linking fails before any code compiles.
      problems.push(`launch theme missing in ${relative}`);
    }
  }
  return problems;
}

function main() {
  const { check, target } = parseArgs(process.argv.slice(2));

  if (check) {
    const problems = verify(target);
    if (problems.length > 0) {
      console.error(`android native sources NOT installed in ${target}`);
      for (const problem of problems) console.error(`  · ${problem}`);
      process.exit(1);
    }
    console.log(`android native sources verified in ${target}`);
    return;
  }

  if (!existsSync(SOURCE)) {
    console.error(`source directory missing: ${SOURCE}`);
    process.exit(1);
  }
  for (const relative of REQUIRED_FILES) {
    const path = join(target, relative);
    mkdirSync(dirname(path), { recursive: true });
    rmSync(path, { force: true });
    cpSync(join(SOURCE, relative), path);
  }
  const problems = verify(target);
  if (problems.length > 0) {
    console.error('install completed but verification failed:');
    for (const problem of problems) console.error(`  · ${problem}`);
    process.exit(1);
  }
  console.log(`android native sources installed in ${target}`);
}

main();
