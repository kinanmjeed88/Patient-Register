/**
 * GitHub release contract shared by the Android and Windows updaters.
 *
 * Both shells update from the same place — the latest release of this
 * repository — so the tag/version rules, the semantic ordering and the asset
 * validation live here once. Anything that downloads from the network must go
 * through {@link isTrustedReleaseAssetUrl}: only this repository's release
 * assets on `github.com` over HTTPS are ever accepted.
 */

export const RELEASES_API = 'https://api.github.com/repos/kinanmjeed88/D.hassan/releases/latest';
export const RELEASE_DOWNLOAD_PREFIX = '/kinanmjeed88/D.hassan/releases/download/';

export interface ReleaseAsset {
  readonly name: string;
  readonly url: string;
  readonly size: number;
}

export interface ReleaseInfo {
  readonly version: string;
  readonly notes: string;
  readonly assets: readonly ReleaseAsset[];
}

interface GithubRelease {
  tag_name?: unknown;
  body?: unknown;
  assets?: unknown;
}

/** Validates and normalises the GitHub API payload. */
export function parseRelease(payload: unknown): ReleaseInfo | null {
  if (!payload || typeof payload !== 'object') return null;
  const release = payload as GithubRelease;
  const version = parseReleaseVersion(release.tag_name);
  if (!version) return null;

  const assets: ReleaseAsset[] = [];
  for (const entry of Array.isArray(release.assets) ? release.assets : []) {
    if (!entry || typeof entry !== 'object') continue;
    const asset = entry as Record<string, unknown>;
    const name = typeof asset['name'] === 'string' ? asset['name'] : '';
    const url = typeof asset['browser_download_url'] === 'string' ? asset['browser_download_url'] : '';
    if (name === '' || url === '') continue;
    const size = Number(asset['size']);
    assets.push({ name, url, size: Number.isFinite(size) ? size : 0 });
  }

  return {
    version,
    notes: typeof release.body === 'string' ? release.body : '',
    assets,
  };
}

/** The signed APK published by the Android workflow. */
export function pickApkAsset(release: ReleaseInfo): ReleaseAsset | null {
  return release.assets.find((asset) => asset.name === 'app-release.apk') ?? null;
}

/**
 * The Windows installer published by the desktop workflow.
 *
 * The NSIS setup is preferred over the portable exe because it upgrades the
 * installed copy in place; the portable build is accepted only when it is the
 * single artefact of the release.
 */
export function pickWindowsInstaller(release: ReleaseInfo): ReleaseAsset | null {
  const exes = release.assets.filter((asset) => /\.exe$/i.test(asset.name));
  const setup = exes.find((asset) => !/portable/i.test(asset.name));
  return setup ?? exes[0] ?? null;
}

export function parseReleaseVersion(value: unknown): string | null {
  if (typeof value !== 'string') return null;
  const version = value.trim().replace(/^v/i, '');
  return parseSemver(version) ? version : null;
}

export interface SemanticVersion {
  readonly major: number;
  readonly minor: number;
  readonly patch: number;
  readonly prerelease: readonly (string | number)[];
  readonly buildMetadata: readonly string[];
}

export function parseSemver(value: string): SemanticVersion | null {
  const match =
    /^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(?:-([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?(?:\+([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?$/.exec(
      value,
    );
  if (!match) return null;
  const prereleaseParts = match[4]?.split('.') ?? [];
  if (prereleaseParts.some((part) => /^\d+$/.test(part) && part.length > 1 && part.startsWith('0'))) {
    return null;
  }
  return {
    major: Number(match[1]),
    minor: Number(match[2]),
    patch: Number(match[3]),
    prerelease: prereleaseParts.map((part) => (/^\d+$/.test(part) ? Number(part) : part)),
    buildMetadata: match[5]?.split('.') ?? [],
  };
}

/** Semantic ordering with a build-number tie-breaker for this app's release tags. */
export function compareVersions(left: string, right: string): number {
  const a = parseSemver(left);
  const b = parseSemver(right);
  if (!a || !b) return 0;

  for (const key of ['major', 'minor', 'patch'] as const) {
    if (a[key] !== b[key]) return a[key] < b[key] ? -1 : 1;
  }
  if (a.prerelease.length === 0 && b.prerelease.length > 0) return 1;
  if (a.prerelease.length > 0 && b.prerelease.length === 0) return -1;
  for (let index = 0; index < Math.max(a.prerelease.length, b.prerelease.length); index += 1) {
    const leftPart = a.prerelease[index];
    const rightPart = b.prerelease[index];
    if (leftPart === undefined || rightPart === undefined) return leftPart === undefined ? -1 : 1;
    if (leftPart === rightPart) continue;
    if (typeof leftPart === 'number' && typeof rightPart === 'number') {
      return leftPart < rightPart ? -1 : 1;
    }
    if (typeof leftPart === 'number') return -1;
    if (typeof rightPart === 'number') return 1;
    return leftPart < rightPart ? -1 : 1;
  }

  // Our release tags append the GitHub Actions run number as SemVer build
  // metadata (for example, 1.0.3+7). SemVer normally ignores this field, but
  // treating it as a tie-breaker lets a build published from package.json
  // (1.0.3) discover the corresponding published artefact and supports
  // build-only releases.
  return compareIdentifiers(a.buildMetadata, b.buildMetadata);
}

function compareIdentifiers(left: readonly string[], right: readonly string[]): number {
  for (let index = 0; index < Math.max(left.length, right.length); index += 1) {
    const a = left[index];
    const b = right[index];
    if (a === undefined || b === undefined) return a === undefined ? -1 : 1;
    if (a === b) continue;
    const aNumeric = /^\d+$/.test(a);
    const bNumeric = /^\d+$/.test(b);
    if (aNumeric && bNumeric) return BigInt(a) < BigInt(b) ? -1 : 1;
    if (aNumeric !== bNumeric) return aNumeric ? -1 : 1;
    return a < b ? -1 : 1;
  }
  return 0;
}

/** Only this repository's release assets over HTTPS are trusted. */
export function isTrustedReleaseAssetUrl(value: string): boolean {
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
