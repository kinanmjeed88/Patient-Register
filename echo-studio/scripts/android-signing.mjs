#!/usr/bin/env node
/**
 * Enforces official Android release signing and blocks debug/unsigned/experimental builds.
 *
 * Subcommands:
 *   check-secrets                 Verify all required release signing secrets are present.
 *   validate-keystore             Decode and validate the release keystore (non-debug, unexpired).
 *   configure                     Validate Capacitor config + keystore, patch android/app/build.gradle.
 *   verify-artifacts [--require-aab]
 *                                 Verify only officially signed release artifacts were produced.
 *   cleanup                       Securely remove temporary signing material from the workspace.
 */
import { execFileSync, spawnSync } from 'node:child_process';
import { X509Certificate, createHash } from 'node:crypto';
import {
  appendFileSync,
  chmodSync,
  existsSync,
  mkdirSync,
  readdirSync,
  readFileSync,
  rmSync,
  statSync,
  writeFileSync,
} from 'node:fs';
import { dirname, join, relative } from 'node:path';
import { pathToFileURL } from 'node:url';

export const REQUIRED_SECRET_NAMES = [
  'KEYSTORE_BASE64',
  'KEYSTORE_STORE_PASSWORD',
  'KEYSTORE_KEY_ALIAS',
  'KEYSTORE_KEY_PASSWORD',
];

export const APP_ID = 'iq.drhassan.echoreport';
export const KEYSTORE_FILENAME = 'echo-release.keystore';
export const DEFAULT_KEYSTORE_PATH = join('android', 'app', KEYSTORE_FILENAME);
export const DEFAULT_FINGERPRINT_PATH = join('android', 'app', '.expected-signing-sha256');
export const DEFAULT_GRADLE_PATH = join('android', 'app', 'build.gradle');
export const DEFAULT_CAPACITOR_TS_PATH = 'capacitor.config.ts';
export const DEFAULT_CAPACITOR_JSON_PATH = join(
  'android',
  'app',
  'src',
  'main',
  'assets',
  'capacitor.config.json',
);
export const TEMP_VALIDATE_DIR = '.android-signing';
export const EXPECTED_APK_RELATIVE_PATH = 'release/app-release.apk';
export const EXPECTED_AAB_RELATIVE_PATH = 'release/app-release.aab';
export const GRADLE_GUARD_MARKER = '// ECHO_OFFICIAL_RELEASE_GUARD';

const DEBUG_DN_PATTERN = /\bCN\s*=\s*Android Debug\b/i;
const SHA256_HEX_PATTERN = /^[0-9A-F]{64}$/;
const SIGNING_CONFIG_BLOCK = `
    signingConfigs {
        release {
            storeFile file('${KEYSTORE_FILENAME}')
            storePassword System.getenv('KEYSTORE_STORE_PASSWORD')
            keyAlias System.getenv('KEYSTORE_KEY_ALIAS')
            keyPassword System.getenv('KEYSTORE_KEY_PASSWORD')
        }
    }
`;

const GRADLE_GUARD_BLOCK = `
${GRADLE_GUARD_MARKER}
def echoRequestedTasks = gradle.startParameter.taskNames.collect { it.toLowerCase() }
def echoForbiddenRequested = echoRequestedTasks.findAll { it.contains('debug') || it.contains('unsigned') }
if (!echoForbiddenRequested.isEmpty()) {
    throw new GradleException("Debug/experimental Android builds are forbidden: " + echoForbiddenRequested.join(', ') + ". Only officially signed release builds are allowed.")
}
gradle.taskGraph.whenReady { taskGraph ->
    def forbiddenTasks = taskGraph.allTasks.findAll { task ->
        def taskName = task.name.toLowerCase()
        (taskName.contains('debug') || taskName.contains('unsigned')) &&
            (taskName.startsWith('assemble') || taskName.startsWith('bundle') || taskName.startsWith('install') || taskName.startsWith('package'))
    }
    if (!forbiddenTasks.isEmpty()) {
        throw new GradleException("Debug/experimental Android builds are forbidden: " + forbiddenTasks.collect { it.name }.join(', '))
    }
    def releaseType = android.buildTypes.getByName('release')
    if (releaseType.debuggable) {
        throw new GradleException("Release build must not be debuggable.")
    }
    def releaseSigning = releaseType.signingConfig
    if (releaseSigning == null || releaseSigning.name != 'release' || releaseSigning.storeFile == null || !releaseSigning.storeFile.exists() || !releaseSigning.storePassword || !releaseSigning.keyAlias || !releaseSigning.keyPassword || releaseSigning.keyAlias.equalsIgnoreCase('androiddebugkey')) {
        throw new GradleException("Official release signing configuration is missing or invalid.")
    }
}
`;

function fail(message) {
  throw new Error(message);
}

export function normalizeSha256(value) {
  return String(value ?? '')
    .replace(/[:\s]/g, '')
    .toUpperCase();
}

export function requireSigningSecrets(env = process.env) {
  for (const name of REQUIRED_SECRET_NAMES) {
    const value = env[name];
    if (typeof value !== 'string' || value.trim().length === 0) {
      fail(
        `Missing required official release signing secret: ${name}. Debug, unsigned, and experimental APK builds are forbidden.`,
      );
    }
  }
  if (env.KEYSTORE_KEY_ALIAS.trim().toLowerCase() === 'androiddebugkey') {
    fail(
      'KEYSTORE_KEY_ALIAS must not be "androiddebugkey". Official release signing is required; debug builds are forbidden.',
    );
  }
  return {
    keystoreBase64: env.KEYSTORE_BASE64,
    storePassword: env.KEYSTORE_STORE_PASSWORD,
    keyAlias: env.KEYSTORE_KEY_ALIAS,
    keyPassword: env.KEYSTORE_KEY_PASSWORD,
  };
}

export function decodeKeystoreBase64(rawBase64) {
  if (typeof rawBase64 !== 'string') {
    fail('KEYSTORE_BASE64 must be a base64-encoded keystore string.');
  }
  const compact = rawBase64.replace(/\s+/g, '');
  if (compact.length === 0 || compact.length % 4 !== 0 || !/^[A-Za-z0-9+/]+={0,2}$/.test(compact)) {
    fail('KEYSTORE_BASE64 is not valid base64 data.');
  }
  const decoded = Buffer.from(compact, 'base64');
  if (decoded.length === 0) {
    fail('Decoded release keystore is empty.');
  }
  return decoded;
}

export function assertCertificateIsOfficial(certificateBytesOrPem, nowMs = Date.now()) {
  let cert;
  try {
    cert = new X509Certificate(certificateBytesOrPem);
  } catch (error) {
    fail(
      `Could not parse signing certificate as X.509: ${error instanceof Error ? error.message : String(error)}`,
    );
  }
  if (DEBUG_DN_PATTERN.test(cert.subject) || DEBUG_DN_PATTERN.test(cert.issuer)) {
    fail(
      `Debug certificate rejected (subject: ${cert.subject}). Official release signing is required; debug/experimental builds are forbidden.`,
    );
  }
  const validFromMs = Date.parse(cert.validFrom);
  const validToMs = Date.parse(cert.validTo);
  if (!Number.isFinite(validFromMs) || !Number.isFinite(validToMs)) {
    fail('Signing certificate has invalid validity dates.');
  }
  if (nowMs < validFromMs) {
    fail(`Signing certificate is not yet valid (valid from ${cert.validFrom}).`);
  }
  if (nowMs > validToMs) {
    fail(`Signing certificate has expired (expired on ${cert.validTo}).`);
  }
  const sha256 = createHash('sha256').update(cert.raw).digest('hex').toUpperCase();
  return {
    subject: cert.subject,
    issuer: cert.issuer,
    validFrom: cert.validFrom,
    validTo: cert.validTo,
    sha256,
  };
}

export function assertNoWebContentsDebugging(tsContent, jsonContent) {
  if (typeof tsContent === 'string' && /\bwebContentsDebuggingEnabled\s*:\s*true\b/.test(tsContent)) {
    fail(
      'capacitor.config.ts enables webContentsDebuggingEnabled: true. Debugging must remain disabled for official release builds.',
    );
  }
  if (typeof jsonContent === 'string') {
    let parsed;
    try {
      parsed = JSON.parse(jsonContent);
    } catch (error) {
      fail(
        `Could not parse capacitor.config.json: ${error instanceof Error ? error.message : String(error)}`,
      );
    }
    if (parsed?.android?.webContentsDebuggingEnabled === true) {
      fail(
        'capacitor.config.json enables android.webContentsDebuggingEnabled: true. Debugging must remain disabled for official release builds.',
      );
    }
  }
}

function findMatchingBrace(source, openBraceIndex) {
  let depth = 0;
  let i = openBraceIndex;
  while (i < source.length) {
    const ch = source[i];
    const next = source[i + 1];
    if (ch === '/' && next === '/') {
      const newline = source.indexOf('\n', i + 2);
      i = newline === -1 ? source.length : newline + 1;
      continue;
    }
    if (ch === '/' && next === '*') {
      const end = source.indexOf('*/', i + 2);
      if (end === -1) fail('Unterminated block comment in build.gradle.');
      i = end + 2;
      continue;
    }
    if (ch === "'" || ch === '"') {
      i += 1;
      while (i < source.length) {
        if (source[i] === '\\') {
          i += 2;
          continue;
        }
        if (source[i] === ch) {
          i += 1;
          break;
        }
        i += 1;
      }
      continue;
    }
    if (ch === '{') depth += 1;
    if (ch === '}') {
      depth -= 1;
      if (depth === 0) return i;
    }
    i += 1;
  }
  fail('Unbalanced braces in build.gradle.');
}

function findNamedBlock(source, blockName, startOffset = 0, endOffset = source.length) {
  const slice = source.slice(startOffset, endOffset);
  const pattern = new RegExp(`(^|\\s)${blockName}\\s*\\{`, 'gm');
  const matches = [...slice.matchAll(pattern)];
  if (matches.length === 0) return null;
  if (matches.length > 1) {
    fail(`Found multiple "${blockName} {" blocks in build.gradle.`);
  }
  const match = matches[0];
  const openBrace = startOffset + match.index + match[0].length - 1;
  const closeBrace = findMatchingBrace(source, openBrace);
  if (closeBrace >= endOffset) {
    fail(`Block "${blockName}" extends past expected scope in build.gradle.`);
  }
  return {
    start: startOffset + match.index,
    openBrace,
    closeBrace,
    bodyStart: openBrace + 1,
    bodyEnd: closeBrace,
  };
}

export function patchBuildGradle(gradleText, { versionCode, versionName } = {}) {
  let text = gradleText;

  if (versionCode !== undefined && versionCode !== '') {
    const codeStr = String(versionCode);
    if (!/^[1-9]\d*$/.test(codeStr) || Number(codeStr) > 2_100_000_000) {
      fail(`Invalid VERSION_CODE "${codeStr}". Expected a positive integer <= 2100000000.`);
    }
    const matches = [...text.matchAll(/\bversionCode\s+\d+/g)];
    if (matches.length !== 1) {
      fail(`Expected exactly one versionCode entry in build.gradle, found ${matches.length}.`);
    }
    text = text.replace(/\bversionCode\s+\d+/, `versionCode ${codeStr}`);
  }

  if (versionName !== undefined && versionName !== '') {
    const nameStr = String(versionName);
    if (!/^[0-9A-Za-z.+-]+$/.test(nameStr)) {
      fail(`Invalid VITE_APP_VERSION "${nameStr}" for Android versionName.`);
    }
    const matches = [...text.matchAll(/\bversionName\s+['"][^'"]+['"]/g)];
    if (matches.length !== 1) {
      fail(`Expected exactly one versionName entry in build.gradle, found ${matches.length}.`);
    }
    text = text.replace(/\bversionName\s+['"][^'"]+['"]/, `versionName '${nameStr}'`);
  }

  const androidBlock = findNamedBlock(text, 'android');
  if (!androidBlock) {
    fail('Could not find "android {" block in build.gradle.');
  }

  const buildTypesBlock = findNamedBlock(text, 'buildTypes', androidBlock.bodyStart, androidBlock.bodyEnd);
  if (!buildTypesBlock) {
    fail('Could not find "buildTypes {" block in build.gradle.');
  }

  const releaseBlock = findNamedBlock(text, 'release', buildTypesBlock.bodyStart, buildTypesBlock.bodyEnd);
  if (!releaseBlock) {
    fail('Could not find "release {" block inside buildTypes in build.gradle.');
  }

  const releaseBody = text.slice(releaseBlock.bodyStart, releaseBlock.bodyEnd);
  if (/\bdebuggable\s+true\b/.test(releaseBody)) {
    fail('build.gradle sets debuggable true in the release buildType. Debuggable builds are forbidden.');
  }
  if (/\bsigningConfig\s+signingConfigs\.debug\b/.test(releaseBody)) {
    fail('build.gradle assigns signingConfigs.debug to release. Official release signing is required.');
  }
  const otherSigning = /\bsigningConfig\s+(?!signingConfigs\.release\b)(\S+)/.exec(releaseBody);
  if (otherSigning) {
    fail(`build.gradle assigns non-official signingConfig "${otherSigning[1]}" to release.`);
  }

  const signingConfigsBlock = findNamedBlock(
    text,
    'signingConfigs',
    androidBlock.bodyStart,
    androidBlock.bodyEnd,
  );
  if (signingConfigsBlock) {
    const signingReleaseBlock = findNamedBlock(
      text,
      'release',
      signingConfigsBlock.bodyStart,
      signingConfigsBlock.bodyEnd,
    );
    if (!signingReleaseBlock) {
      fail('build.gradle already has a signingConfigs block without a release signing configuration.');
    }
    const signingReleaseBody = text.slice(signingReleaseBlock.bodyStart, signingReleaseBlock.bodyEnd);
    const requiredSnippets = [
      KEYSTORE_FILENAME,
      'KEYSTORE_STORE_PASSWORD',
      'KEYSTORE_KEY_ALIAS',
      'KEYSTORE_KEY_PASSWORD',
    ];
    for (const snippet of requiredSnippets) {
      if (!signingReleaseBody.includes(snippet)) {
        fail(`Existing signingConfigs.release block is missing expected reference: ${snippet}`);
      }
    }
  }

  // Insert into release block first (higher index in the file than android {).
  const additions = [];
  if (!/\bdebuggable\s+false\b/.test(releaseBody)) {
    additions.push('            debuggable false');
  }
  if (!/\bsigningConfig\s+signingConfigs\.release\b/.test(releaseBody)) {
    additions.push('            signingConfig signingConfigs.release');
  }
  if (additions.length > 0) {
    text =
      text.slice(0, releaseBlock.bodyStart) +
      '\n' +
      additions.join('\n') +
      text.slice(releaseBlock.bodyStart);
  }

  if (!signingConfigsBlock) {
    const refreshedAndroid = findNamedBlock(text, 'android');
    text =
      text.slice(0, refreshedAndroid.bodyStart) +
      SIGNING_CONFIG_BLOCK +
      text.slice(refreshedAndroid.bodyStart);
  }

  if (!text.includes(GRADLE_GUARD_MARKER)) {
    text = `${text.trimEnd()}\n${GRADLE_GUARD_BLOCK}`;
  }

  return text;
}

function listFilesRecursively(dir) {
  if (!existsSync(dir)) return [];
  const results = [];
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    const fullPath = join(dir, entry.name);
    if (entry.isDirectory()) {
      results.push(...listFilesRecursively(fullPath));
    } else if (entry.isFile()) {
      results.push(fullPath);
    }
  }
  return results;
}

export function assertNoDebugOrUnsignedFiles(outputDir, extension, expectedRelativePath) {
  const files = listFilesRecursively(outputDir)
    .filter((filePath) => filePath.toLowerCase().endsWith(`.${extension.toLowerCase()}`))
    .map((filePath) => ({
      fullPath: filePath,
      relPath: relative(outputDir, filePath).replaceAll('\\', '/'),
    }));

  const forbidden = files.filter(({ relPath }) => /(debug|unsigned)/i.test(relPath));
  if (forbidden.length > 0) {
    fail(
      `Forbidden debug/unsigned ${extension.toUpperCase()} artifact(s) detected: ${forbidden
        .map((f) => f.relPath)
        .join(', ')}`,
    );
  }

  const expected = files.find(({ relPath }) => relPath === expectedRelativePath);
  if (!expected) {
    fail(`Expected signed release artifact not found: ${join(outputDir, expectedRelativePath)}`);
  }
  if (statSync(expected.fullPath).size <= 0) {
    fail(`Signed release artifact is empty: ${expected.fullPath}`);
  }

  const unexpected = files.filter(({ relPath }) => relPath !== expectedRelativePath);
  if (unexpected.length > 0) {
    fail(
      `Unexpected extra ${extension.toUpperCase()} artifact(s) found: ${unexpected
        .map((f) => f.relPath)
        .join(', ')}`,
    );
  }

  return expected.fullPath;
}

export function assertApksignerOutput(output, expectedSha256) {
  const normalizedExpected = normalizeSha256(expectedSha256);
  if (!SHA256_HEX_PATTERN.test(normalizedExpected)) {
    fail('Expected signing certificate SHA-256 fingerprint is missing or invalid.');
  }
  if (!/Verified using v[23] scheme [^:\n]*:\s*true/i.test(output)) {
    fail('APK signature is missing a verified APK Signature Scheme v2/v3 signature.');
  }

  // DN output is informational and may be empty or omitted by some Android
  // Build Tools versions. The pinned SHA-256 digest below is authoritative;
  // reject a debug DN when the tool does provide one.
  const dnMatches = [...output.matchAll(/Signer #\d+ certificate DN:[ \t]*([^\r\n]*)/gi)];
  for (const match of dnMatches) {
    const signerDn = match[1].trim();
    if (DEBUG_DN_PATTERN.test(signerDn)) {
      fail(`APK is signed with a debug certificate (${signerDn}). Official release signing is required.`);
    }
  }

  const digestMatches = [...output.matchAll(/Signer #\d+ certificate SHA-256 digest:\s*([0-9a-fA-F:\s]+)/gi)];
  if (digestMatches.length === 0) {
    fail('apksigner output did not report any signer SHA-256 digest.');
  }
  for (const match of digestMatches) {
    const actual = normalizeSha256(match[1]);
    if (actual !== normalizedExpected) {
      fail(
        `APK signer SHA-256 (${actual}) does not match official release keystore (${normalizedExpected}).`,
      );
    }
  }
}

export function assertAaptBadging(output, expectedAppId = APP_ID) {
  if (/^\s*application-debuggable\b/m.test(output)) {
    fail('APK manifest marks application-debuggable. Debuggable builds are forbidden.');
  }
  const escapedId = expectedAppId.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  if (!new RegExp(`package:\\s+name=['"]${escapedId}['"]`).test(output)) {
    fail(`APK package name does not match expected applicationId "${expectedAppId}".`);
  }
}

export function assertCertsMatchExpected(pemBundle, expectedSha256, nowMs = Date.now()) {
  const normalizedExpected = normalizeSha256(expectedSha256);
  if (!SHA256_HEX_PATTERN.test(normalizedExpected)) {
    fail('Expected signing certificate SHA-256 fingerprint is missing or invalid.');
  }
  const blocks = pemBundle.match(/-----BEGIN CERTIFICATE-----[\s\S]*?-----END CERTIFICATE-----/g) ?? [];
  if (blocks.length === 0) {
    fail('Bundle does not contain any signing certificate.');
  }
  for (const block of blocks) {
    const cert = assertCertificateIsOfficial(block, nowMs);
    if (cert.sha256 !== normalizedExpected) {
      fail(
        `Bundle signer SHA-256 (${cert.sha256}) does not match official release keystore (${normalizedExpected}).`,
      );
    }
  }
}

function validateKeystoreFile(keystorePath, { keyAlias, storePassword }) {
  const env = { ...process.env, KEYSTORE_STORE_PASSWORD: storePassword };
  let listOutput;
  try {
    listOutput = execFileSync(
      'keytool',
      [
        '-J-Duser.language=en',
        '-J-Duser.country=US',
        '-list',
        '-keystore',
        keystorePath,
        '-alias',
        keyAlias,
        '-storepass:env',
        'KEYSTORE_STORE_PASSWORD',
      ],
      { env, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] },
    );
  } catch {
    fail('Failed to open release keystore or locate KEYSTORE_KEY_ALIAS. Verify keystore secrets.');
  }
  if (!/PrivateKeyEntry/i.test(listOutput)) {
    fail('KEYSTORE_KEY_ALIAS does not reference a PrivateKeyEntry in the release keystore.');
  }

  let derCert;
  try {
    derCert = execFileSync(
      'keytool',
      [
        '-J-Duser.language=en',
        '-J-Duser.country=US',
        '-exportcert',
        '-keystore',
        keystorePath,
        '-alias',
        keyAlias,
        '-storepass:env',
        'KEYSTORE_STORE_PASSWORD',
      ],
      { env, stdio: ['ignore', 'pipe', 'pipe'] },
    );
  } catch {
    fail('Failed to export certificate from release keystore for KEYSTORE_KEY_ALIAS.');
  }
  if (!derCert || derCert.length === 0) {
    fail('Exported release certificate is empty.');
  }
  return assertCertificateIsOfficial(derCert);
}

function compareVersionDirs(a, b) {
  const partsA = a.split(/[.-]/).map((part) => (/^\d+$/.test(part) ? Number(part) : part));
  const partsB = b.split(/[.-]/).map((part) => (/^\d+$/.test(part) ? Number(part) : part));
  for (let i = 0; i < Math.max(partsA.length, partsB.length); i += 1) {
    const left = partsA[i];
    const right = partsB[i];
    if (left === undefined || right === undefined) return left === undefined ? -1 : 1;
    if (left === right) continue;
    if (typeof left === 'number' && typeof right === 'number') return left - right;
    return String(left).localeCompare(String(right));
  }
  return 0;
}

function findBuildTool(toolName) {
  const sdkRoots = [
    process.env.ANDROID_HOME,
    process.env.ANDROID_SDK_ROOT,
    '/usr/local/lib/android/sdk',
    join(process.cwd(), '.android-sdk'),
  ].filter((root) => typeof root === 'string' && root.length > 0);

  for (const sdkRoot of sdkRoots) {
    const buildToolsDir = join(sdkRoot, 'build-tools');
    if (!existsSync(buildToolsDir)) continue;
    const versions = readdirSync(buildToolsDir).sort(compareVersionDirs).reverse();
    for (const version of versions) {
      const candidate = join(buildToolsDir, version, toolName);
      if (existsSync(candidate)) return candidate;
    }
  }

  for (const dir of (process.env.PATH ?? '').split(':')) {
    if (!dir) continue;
    const candidate = join(dir, toolName);
    if (existsSync(candidate)) return candidate;
  }

  fail(`Required Android SDK tool "${toolName}" was not found.`);
}

function writeFileSecure(filePath, content) {
  mkdirSync(dirname(filePath), { recursive: true });
  writeFileSync(filePath, content, { mode: 0o600 });
  chmodSync(filePath, 0o600);
}

function secureDelete(filePath) {
  if (!existsSync(filePath)) return;
  const stats = statSync(filePath);
  if (stats.isFile() && stats.size > 0) {
    writeFileSync(filePath, Buffer.alloc(stats.size, 0));
  }
  rmSync(filePath, { force: true, recursive: true });
}

function appendGithubFile(envVarName, line) {
  const target = process.env[envVarName];
  if (target) {
    appendFileSync(target, `${line}\n`, 'utf8');
  }
}

function readExpectedSha256() {
  const fromEnv = normalizeSha256(process.env.EXPECTED_SIGNING_SHA256);
  if (SHA256_HEX_PATTERN.test(fromEnv)) return fromEnv;
  if (existsSync(DEFAULT_FINGERPRINT_PATH)) {
    const fromFile = normalizeSha256(readFileSync(DEFAULT_FINGERPRINT_PATH, 'utf8'));
    if (SHA256_HEX_PATTERN.test(fromFile)) return fromFile;
  }
  fail(
    'Expected official release signing SHA-256 fingerprint is missing. Run configure before verify-artifacts.',
  );
}

function runCheckSecrets() {
  requireSigningSecrets(process.env);
  console.log('Official release signing secrets are present and non-debug.');
}

function runValidateKeystore() {
  const secrets = requireSigningSecrets(process.env);
  const keystoreBytes = decodeKeystoreBase64(secrets.keystoreBase64);
  const tempKeystorePath = join(TEMP_VALIDATE_DIR, KEYSTORE_FILENAME);
  try {
    writeFileSecure(tempKeystorePath, keystoreBytes);
    const cert = validateKeystoreFile(tempKeystorePath, secrets);
    console.log(`Validated official release certificate: ${cert.subject}`);
    console.log(`Certificate valid until: ${cert.validTo}`);
    console.log(`Certificate SHA-256: ${cert.sha256}`);
  } finally {
    secureDelete(tempKeystorePath);
    rmSync(TEMP_VALIDATE_DIR, { force: true, recursive: true });
  }
}

function runConfigure() {
  const secrets = requireSigningSecrets(process.env);
  const tsConfig = existsSync(DEFAULT_CAPACITOR_TS_PATH)
    ? readFileSync(DEFAULT_CAPACITOR_TS_PATH, 'utf8')
    : null;
  const jsonConfig = existsSync(DEFAULT_CAPACITOR_JSON_PATH)
    ? readFileSync(DEFAULT_CAPACITOR_JSON_PATH, 'utf8')
    : null;
  assertNoWebContentsDebugging(tsConfig, jsonConfig);

  const keystoreBytes = decodeKeystoreBase64(secrets.keystoreBase64);
  writeFileSecure(DEFAULT_KEYSTORE_PATH, keystoreBytes);
  const cert = validateKeystoreFile(DEFAULT_KEYSTORE_PATH, secrets);

  if (!existsSync(DEFAULT_GRADLE_PATH)) {
    fail(`Generated Android Gradle file not found: ${DEFAULT_GRADLE_PATH}`);
  }
  const currentGradle = readFileSync(DEFAULT_GRADLE_PATH, 'utf8');
  const patchedGradle = patchBuildGradle(currentGradle, {
    versionCode: process.env.VERSION_CODE,
    versionName: process.env.VITE_APP_VERSION,
  });
  writeFileSync(DEFAULT_GRADLE_PATH, patchedGradle, 'utf8');
  writeFileSecure(DEFAULT_FINGERPRINT_PATH, `${cert.sha256}\n`);
  appendGithubFile('GITHUB_ENV', `EXPECTED_SIGNING_SHA256=${cert.sha256}`);

  console.log(`Configured official release signing (SHA-256: ${cert.sha256}).`);
  console.log('Gradle release guard installed: debug and unsigned builds are forbidden.');
}

function runVerifyArtifacts(requireAab) {
  const expectedSha256 = readExpectedSha256();
  const apkPath = assertNoDebugOrUnsignedFiles(
    join('android', 'app', 'build', 'outputs', 'apk'),
    'apk',
    EXPECTED_APK_RELATIVE_PATH,
  );

  const apksigner = findBuildTool('apksigner');
  const apksignerResult = spawnSync(apksigner, ['verify', '--verbose', '--print-certs', apkPath], {
    encoding: 'utf8',
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  if (apksignerResult.error || apksignerResult.status !== 0) {
    const detail = apksignerResult.error?.message ?? apksignerResult.stderr ?? 'unknown apksigner error';
    fail(`APK signature verification failed: ${detail}`);
  }
  // apksigner versions vary: verification details and certificate summaries
  // may be written to either stdout or stderr. Validate both streams together.
  const apksignerOutput = `${apksignerResult.stdout ?? ''}\n${apksignerResult.stderr ?? ''}`;
  assertApksignerOutput(apksignerOutput, expectedSha256);

  let badgingTool;
  try {
    badgingTool = findBuildTool('aapt2');
  } catch {
    badgingTool = findBuildTool('aapt');
  }
  const badgingOutput = execFileSync(badgingTool, ['dump', 'badging', apkPath], {
    encoding: 'utf8',
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  assertAaptBadging(badgingOutput, APP_ID);

  const apkEntries = execFileSync('unzip', ['-Z1', apkPath], {
    encoding: 'utf8',
    stdio: ['ignore', 'pipe', 'pipe'],
  })
    .split(/\r?\n/)
    .filter(Boolean);
  for (const requiredEntry of [
    'AndroidManifest.xml',
    'assets/public/index.html',
    'assets/public/clinic-header.png',
    'assets/capacitor.config.json',
  ]) {
    if (!apkEntries.includes(requiredEntry)) {
      fail(`APK is missing required entry: ${requiredEntry}`);
    }
  }
  const packagedCapConfig = execFileSync('unzip', ['-p', apkPath, 'assets/capacitor.config.json'], {
    encoding: 'utf8',
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  assertNoWebContentsDebugging(null, packagedCapConfig);

  appendGithubFile('GITHUB_OUTPUT', `path=${apkPath.replaceAll('\\', '/')}`);
  console.log(`Verified officially signed release APK: ${apkPath} (SHA-256: ${expectedSha256})`);

  if (requireAab) {
    const aabPath = assertNoDebugOrUnsignedFiles(
      join('android', 'app', 'build', 'outputs', 'bundle'),
      'aab',
      EXPECTED_AAB_RELATIVE_PATH,
    );
    const aabEntries = execFileSync('unzip', ['-Z1', aabPath], {
      encoding: 'utf8',
      stdio: ['ignore', 'pipe', 'pipe'],
    })
      .split(/\r?\n/)
      .filter(Boolean);
    const hasSf = aabEntries.some((entry) => /^META-INF\/[^/]+\.SF$/i.test(entry));
    const hasSigBlock = aabEntries.some((entry) => /^META-INF\/[^/]+\.(RSA|DSA|EC)$/i.test(entry));
    if (!hasSf || !hasSigBlock) {
      fail('Release AAB is missing META-INF signature entries.');
    }

    const jarsignerOutput = execFileSync(
      'jarsigner',
      ['-J-Duser.language=en', '-J-Duser.country=US', '-verify', aabPath],
      { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] },
    );
    if (!/jar verified\./i.test(jarsignerOutput)) {
      fail('Release AAB failed jarsigner verification.');
    }

    const printcertOutput = execFileSync(
      'keytool',
      ['-J-Duser.language=en', '-J-Duser.country=US', '-printcert', '-jarfile', aabPath, '-rfc'],
      { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] },
    );
    assertCertsMatchExpected(printcertOutput, expectedSha256);
    appendGithubFile('GITHUB_OUTPUT', `aab_path=${aabPath.replaceAll('\\', '/')}`);
    console.log(`Verified officially signed release AAB: ${aabPath} (SHA-256: ${expectedSha256})`);
  }
}

function runCleanup() {
  secureDelete(DEFAULT_KEYSTORE_PATH);
  secureDelete(DEFAULT_FINGERPRINT_PATH);
  rmSync(TEMP_VALIDATE_DIR, { force: true, recursive: true });
  console.log('Removed temporary Android signing material.');
}

function main() {
  const [command, ...args] = process.argv.slice(2);
  switch (command) {
    case 'check-secrets':
      runCheckSecrets();
      break;
    case 'validate-keystore':
      runValidateKeystore();
      break;
    case 'configure':
      runConfigure();
      break;
    case 'verify-artifacts':
      runVerifyArtifacts(args.includes('--require-aab'));
      break;
    case 'cleanup':
      runCleanup();
      break;
    default:
      fail(
        `Unknown command "${command ?? ''}". Expected: check-secrets | validate-keystore | configure | verify-artifacts [--require-aab] | cleanup`,
      );
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try {
    main();
  } catch (error) {
    const message = error instanceof Error ? error.message : String(error);
    if (process.env.GITHUB_ACTIONS === 'true') {
      const escaped = message.replace(/%/g, '%25').replace(/\r/g, '%0D').replace(/\n/g, '%0A');
      console.error(`::error title=Official Android signing required::${escaped}`);
    } else {
      console.error(message);
    }
    process.exitCode = 1;
  }
}
