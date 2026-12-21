import { execFileSync, spawnSync } from 'node:child_process';
import { mkdtempSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { afterAll, describe, expect, it } from 'vitest';

const REPO_ROOT = resolve(process.cwd());
const SCRIPT_PATH = resolve(REPO_ROOT, 'scripts/android-signing.mjs');
const SCRIPT_URL = pathToFileURL(SCRIPT_PATH).href;

const ANDROID_WORKFLOW = readFileSync(resolve(REPO_ROOT, '.github/workflows/android.yml'), 'utf8');
const RELEASE_WORKFLOW = readFileSync(resolve(REPO_ROOT, '.github/workflows/release-android.yml'), 'utf8');
const CAPACITOR_CONFIG = readFileSync(resolve(REPO_ROOT, 'capacitor.config.ts'), 'utf8');

const CAPACITOR_TEMPLATE_GRADLE = `apply plugin: 'com.android.application'

android {
    namespace "iq.drhassan.echoreport"
    compileSdk rootProject.ext.compileSdkVersion
    defaultConfig {
        applicationId "iq.drhassan.echoreport"
        minSdkVersion rootProject.ext.minSdkVersion
        targetSdkVersion rootProject.ext.targetSdkVersion
        versionCode 1
        versionName "1.0"
    }
    buildTypes {
        release {
            minifyEnabled false
            proguardFiles getDefaultProguardFile('proguard-android.txt'), 'proguard-rules.pro'
        }
    }
}
`;

const REQUIRED_SECRETS = [
  'KEYSTORE_BASE64',
  'KEYSTORE_STORE_PASSWORD',
  'KEYSTORE_KEY_ALIAS',
  'KEYSTORE_KEY_PASSWORD',
];

const HAS_OPENSSL = spawnSync('openssl', ['version'], { stdio: 'ignore' }).status === 0;
const tempDirs: string[] = [];

function createTempDir(): string {
  const dir = mkdtempSync(join(tmpdir(), 'echo-android-signing-'));
  tempDirs.push(dir);
  return dir;
}

function callSigningHelper<T = unknown>(fnName: string, args: unknown[] = []): T {
  const code = `
    import * as mod from ${JSON.stringify(SCRIPT_URL)};
    const args = JSON.parse(process.argv[1]);
    const result = mod[${JSON.stringify(fnName)}](...args);
    process.stdout.write(JSON.stringify(Buffer.isBuffer(result) ? { __buf: result.toString('base64') } : result ?? null));
  `;
  const stdout = execFileSync(process.execPath, ['--input-type=module', '-e', code, JSON.stringify(args)], {
    encoding: 'utf8',
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  return JSON.parse(stdout) as T;
}

function expectHelperToThrow(fnName: string, args: unknown[], expectedMessage: RegExp): void {
  const code = `
    import * as mod from ${JSON.stringify(SCRIPT_URL)};
    const args = JSON.parse(process.argv[1]);
    try {
      mod[${JSON.stringify(fnName)}](...args);
      process.exit(0);
    } catch (error) {
      process.stderr.write(error instanceof Error ? error.message : String(error));
      process.exit(42);
    }
  `;
  const result = spawnSync(process.execPath, ['--input-type=module', '-e', code, JSON.stringify(args)], {
    encoding: 'utf8',
  });
  expect(result.status).toBe(42);
  expect(result.stderr).toMatch(expectedMessage);
}

function generateSelfSignedCert(subject: string, days: number): string {
  const dir = createTempDir();
  const keyPath = join(dir, 'key.pem');
  const certPath = join(dir, 'cert.pem');
  execFileSync(
    'openssl',
    [
      'req',
      '-x509',
      '-newkey',
      'rsa:2048',
      '-keyout',
      keyPath,
      '-out',
      certPath,
      '-days',
      String(days),
      '-nodes',
      '-subj',
      subject,
    ],
    { stdio: 'ignore' },
  );
  return readFileSync(certPath, 'utf8');
}

afterAll(() => {
  for (const dir of tempDirs) {
    rmSync(dir, { recursive: true, force: true });
  }
});

describe('Android workflow official signing enforcement', () => {
  it('runs Android signed release after default-branch pushes and supports manual dispatch', () => {
    expect(RELEASE_WORKFLOW).toMatch(/on:\s+[\s\S]*?push:\s+[\s\S]*?branches:\s*\[searchidf\]/);
    expect(RELEASE_WORKFLOW).toContain('workflow_dispatch:');
    // The release workflow commits only package.json; ignoring that bot commit
    // prevents it from recursively starting another release.
    expect(RELEASE_WORKFLOW).toContain("- 'package.json'");
  });

  it('removes all debug/unsigned build commands from both Android workflows', () => {
    for (const workflow of [ANDROID_WORKFLOW, RELEASE_WORKFLOW]) {
      expect(workflow).not.toMatch(/assembleDebug/i);
      expect(workflow).not.toMatch(/bundleDebug/i);
      expect(workflow).not.toMatch(/installDebug/i);
      expect(workflow).not.toMatch(/app-debug\.apk/i);
      expect(workflow).not.toMatch(/app-release-unsigned/i);
      expect(workflow).not.toMatch(/Build debug APK/i);
    }
  });

  it('requires all four official keystore secrets and runs the full signing pipeline in both workflows', () => {
    for (const workflow of [ANDROID_WORKFLOW, RELEASE_WORKFLOW]) {
      for (const secret of REQUIRED_SECRETS) {
        expect(workflow).toContain(`secrets.${secret}`);
      }
      expect(workflow).toContain('node scripts/android-signing.mjs check-secrets');
      expect(workflow).toContain('node scripts/android-signing.mjs validate-keystore');
      expect(workflow).toContain('node scripts/android-signing.mjs configure');
      expect(workflow).toContain('node scripts/android-signing.mjs cleanup');
      expect(workflow).toContain('if: always()');
      expect(workflow).toContain('if: success()');
    }

    expect(ANDROID_WORKFLOW).toContain('./gradlew assembleRelease');
    expect(ANDROID_WORKFLOW).toContain('node scripts/android-signing.mjs verify-artifacts');
    expect(ANDROID_WORKFLOW).toContain('name: echo-report-android-apk');

    expect(RELEASE_WORKFLOW).toContain('./gradlew assembleRelease bundleRelease');
    expect(RELEASE_WORKFLOW).toContain('build-tools;35.0.0');
    expect(RELEASE_WORKFLOW).toContain('echo "sdk.dir=$ANDROID_HOME" > android/local.properties');
    expect(RELEASE_WORKFLOW).toContain('node scripts/android-signing.mjs verify-artifacts --require-aab');
  });

  it('keeps WebView debugging disabled in capacitor.config.ts', () => {
    expect(CAPACITOR_CONFIG).toContain('webContentsDebuggingEnabled: false');
    expectHelperToThrow(
      'assertNoWebContentsDebugging',
      ['android: { webContentsDebuggingEnabled: true }', null],
      /webContentsDebuggingEnabled/i,
    );
    expectHelperToThrow(
      'assertNoWebContentsDebugging',
      [null, JSON.stringify({ android: { webContentsDebuggingEnabled: true } })],
      /webContentsDebuggingEnabled/i,
    );
    expect(
      callSigningHelper('assertNoWebContentsDebugging', [
        CAPACITOR_CONFIG,
        JSON.stringify({ android: { webContentsDebuggingEnabled: false } }),
      ]),
    ).toBeNull();
  });
});

describe('android-signing CLI and helpers', () => {
  it('fails check-secrets when any signing secret is missing or uses androiddebugkey', () => {
    const missingResult = spawnSync(process.execPath, [SCRIPT_PATH, 'check-secrets'], {
      encoding: 'utf8',
      env: { ...process.env, KEYSTORE_BASE64: '' },
    });
    expect(missingResult.status).toBe(1);
    expect(missingResult.stderr).toMatch(/KEYSTORE_BASE64/);

    expectHelperToThrow(
      'requireSigningSecrets',
      [
        {
          KEYSTORE_BASE64: 'YWJjZA==',
          KEYSTORE_STORE_PASSWORD: 'store',
          KEYSTORE_KEY_ALIAS: 'AndroidDebugKey',
          KEYSTORE_KEY_PASSWORD: 'key',
        },
      ],
      /androiddebugkey/i,
    );
  });

  it('decodes valid base64 keystores and rejects invalid payloads', () => {
    const decoded = callSigningHelper<{ __buf: string }>('decodeKeystoreBase64', ['  YWJj\nZA==  ']);
    expect(Buffer.from(decoded.__buf, 'base64').toString('utf8')).toBe('abcd');
    expectHelperToThrow('decodeKeystoreBase64', ['not-valid-base64!!!'], /not valid base64/i);
    expectHelperToThrow('decodeKeystoreBase64', ['   '], /not valid base64/i);
  });

  it('patches Capacitor build.gradle with release signing, debuggable false, version fields, and Gradle guard', () => {
    const patched = callSigningHelper<string>('patchBuildGradle', [
      CAPACITOR_TEMPLATE_GRADLE,
      { versionCode: '12', versionName: '1.0.7+12' },
    ]);
    expect(patched).toContain('versionCode 12');
    expect(patched).toContain("versionName '1.0.7+12'");
    expect(patched).toContain("storeFile file('echo-release.keystore')");
    expect(patched).toContain("storePassword System.getenv('KEYSTORE_STORE_PASSWORD')");
    expect(patched).toContain("keyAlias System.getenv('KEYSTORE_KEY_ALIAS')");
    expect(patched).toContain("keyPassword System.getenv('KEYSTORE_KEY_PASSWORD')");
    expect(patched).toContain('debuggable false');
    expect(patched).toContain('signingConfig signingConfigs.release');
    expect(patched).toContain('// ECHO_OFFICIAL_RELEASE_GUARD');

    // Patching again must remain idempotent.
    const patchedTwice = callSigningHelper<string>('patchBuildGradle', [
      patched,
      { versionCode: '12', versionName: '1.0.7+12' },
    ]);
    expect(patchedTwice).toBe(patched);
  });

  it('rejects insecure or malformed build.gradle configurations', () => {
    expectHelperToThrow(
      'patchBuildGradle',
      [
        CAPACITOR_TEMPLATE_GRADLE.replace(
          'minifyEnabled false',
          'debuggable true\n            minifyEnabled false',
        ),
      ],
      /debuggable true/i,
    );
    expectHelperToThrow(
      'patchBuildGradle',
      [
        CAPACITOR_TEMPLATE_GRADLE.replace(
          'minifyEnabled false',
          'signingConfig signingConfigs.debug\n            minifyEnabled false',
        ),
      ],
      /signingConfigs\.debug/i,
    );
    expectHelperToThrow(
      'patchBuildGradle',
      [
        CAPACITOR_TEMPLATE_GRADLE.replace(
          'android {',
          'android {\n    signingConfigs {\n        debug {}\n    }',
        ),
      ],
      /without a release signing configuration/i,
    );
    expectHelperToThrow(
      'patchBuildGradle',
      [CAPACITOR_TEMPLATE_GRADLE, { versionCode: '0' }],
      /Invalid VERSION_CODE/i,
    );
    expectHelperToThrow(
      'patchBuildGradle',
      [CAPACITOR_TEMPLATE_GRADLE, { versionName: "1.0';drop" }],
      /Invalid VITE_APP_VERSION/i,
    );
  });

  it('rejects debug, unsigned, missing, or unexpected APK/AAB output artifacts', () => {
    const dir = createTempDir();
    mkdirSync(join(dir, 'release'), { recursive: true });
    writeFileSync(join(dir, 'release', 'app-release.apk'), 'signed-apk');
    expect(
      callSigningHelper<string>('assertNoDebugOrUnsignedFiles', [dir, 'apk', 'release/app-release.apk']),
    ).toBe(join(dir, 'release', 'app-release.apk'));

    const debugDir = createTempDir();
    mkdirSync(join(debugDir, 'debug'), { recursive: true });
    mkdirSync(join(debugDir, 'release'), { recursive: true });
    writeFileSync(join(debugDir, 'release', 'app-release.apk'), 'signed-apk');
    writeFileSync(join(debugDir, 'debug', 'app-debug.apk'), 'debug-apk');
    expectHelperToThrow(
      'assertNoDebugOrUnsignedFiles',
      [debugDir, 'apk', 'release/app-release.apk'],
      /Forbidden debug\/unsigned APK/i,
    );

    const unsignedDir = createTempDir();
    mkdirSync(join(unsignedDir, 'release'), { recursive: true });
    writeFileSync(join(unsignedDir, 'release', 'app-release-unsigned.apk'), 'unsigned-apk');
    expectHelperToThrow(
      'assertNoDebugOrUnsignedFiles',
      [unsignedDir, 'apk', 'release/app-release.apk'],
      /Forbidden debug\/unsigned APK/i,
    );

    const extraDir = createTempDir();
    mkdirSync(join(extraDir, 'release'), { recursive: true });
    writeFileSync(join(extraDir, 'release', 'app-release.apk'), 'signed-apk');
    writeFileSync(join(extraDir, 'release', 'extra.apk'), 'extra-apk');
    expectHelperToThrow(
      'assertNoDebugOrUnsignedFiles',
      [extraDir, 'apk', 'release/app-release.apk'],
      /Unexpected extra APK/i,
    );
  });

  it('validates apksigner and aapt2 badging outputs strictly', () => {
    const expectedSha = 'A'.repeat(64);
    const validApksigner = `Verifies
Verified using v1 scheme (JAR signing): true
Verified using v2 scheme (APK Signature Scheme v2): true
Verified using v3 scheme (APK Signature Scheme v3): false
Number of signers: 1
Signer #1 certificate DN: CN=Dr. Hassan Clinic, O=Echo Report, C=IQ
Signer #1 certificate SHA-256 digest: ${'a'.repeat(64)}
`;
    expect(callSigningHelper('assertApksignerOutput', [validApksigner, expectedSha])).toBeNull();
    // X.509 permits an empty subject DN; the pinned certificate digest still
    // identifies the official signer and must be checked in this case.
    expect(
      callSigningHelper('assertApksignerOutput', [
        validApksigner.replace('CN=Dr. Hassan Clinic, O=Echo Report, C=IQ', ''),
        expectedSha,
      ]),
    ).toBeNull();
    // Some Build Tools output variants omit the DN entirely; SHA-256 pinning
    // remains mandatory and sufficient to identify the official certificate.
    expect(
      callSigningHelper('assertApksignerOutput', [
        validApksigner.replace(/^Signer #1 certificate DN:[^\n]*\n/m, ''),
        expectedSha,
      ]),
    ).toBeNull();

    expectHelperToThrow(
      'assertApksignerOutput',
      [validApksigner.replace('a'.repeat(64), 'b'.repeat(64)), expectedSha],
      /does not match official release keystore/i,
    );
    expectHelperToThrow(
      'assertApksignerOutput',
      [validApksigner.replace(`Signer #1 certificate SHA-256 digest: ${'a'.repeat(64)}\n`, ''), expectedSha],
      /did not report any signer SHA-256 digest/i,
    );
    expectHelperToThrow(
      'assertApksignerOutput',
      [
        validApksigner.replace(
          'CN=Dr. Hassan Clinic, O=Echo Report, C=IQ',
          'CN=Android Debug, O=Android, C=US',
        ),
        expectedSha,
      ],
      /debug certificate/i,
    );
    expectHelperToThrow(
      'assertApksignerOutput',
      [
        validApksigner.replace(
          'v2 scheme (APK Signature Scheme v2): true',
          'v2 scheme (APK Signature Scheme v2): false',
        ),
        expectedSha,
      ],
      /v2\/v3 signature/i,
    );

    const validBadging = `package: name='iq.drhassan.echoreport' versionCode='12' versionName='1.0.7+12'\n`;
    expect(callSigningHelper('assertAaptBadging', [validBadging])).toBeNull();
    expectHelperToThrow('assertAaptBadging', [`${validBadging}application-debuggable\n`], /debuggable/i);
    expectHelperToThrow('assertAaptBadging', ["package: name='com.example.other'\n"], /applicationId/i);
  });

  it.skipIf(!HAS_OPENSSL)(
    'accepts a valid official X.509 certificate and rejects debug or expired certs',
    () => {
      const officialPem = generateSelfSignedCert('/CN=Dr. Hassan Clinic/O=Echo Report/C=IQ', 365);
      const info = callSigningHelper<{ sha256: string; subject: string }>('assertCertificateIsOfficial', [
        officialPem,
      ]);
      expect(info.sha256).toMatch(/^[0-9A-F]{64}$/);
      expect(callSigningHelper('assertCertsMatchExpected', [officialPem, info.sha256])).toBeNull();
      expectHelperToThrow('assertCertsMatchExpected', [officialPem, '0'.repeat(64)], /does not match/i);

      const debugPem = generateSelfSignedCert('/CN=Android Debug/O=Android/C=US', 365);
      expectHelperToThrow('assertCertificateIsOfficial', [debugPem], /Debug certificate rejected/i);

      const pastMs = Date.now() - 365 * 24 * 60 * 60 * 1000;
      const futureMs = Date.now() + 400 * 24 * 60 * 60 * 1000;
      expectHelperToThrow('assertCertificateIsOfficial', [officialPem, pastMs], /not yet valid/i);
      expectHelperToThrow('assertCertificateIsOfficial', [officialPem, futureMs], /expired/i);
    },
  );
});
