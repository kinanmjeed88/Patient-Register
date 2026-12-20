import { describe, expect, it } from 'vitest';
import {
  RELEASE_DOWNLOAD_PREFIX,
  RELEASES_API,
  compareVersions,
  isTrustedReleaseAssetUrl,
  parseRelease,
  parseReleaseVersion,
  parseSemver,
  pickApkAsset,
  pickWindowsInstaller,
} from '@/core/releases';

const BASE = 'https://github.com/kinanmjeed88/D.hassan/releases/download';

function asset(name: string, version = 'v1.0.14+27'): { name: string; browser_download_url: string } {
  return { name, browser_download_url: `${BASE}/${version}/${name}` };
}

function payload(overrides: Record<string, unknown> = {}) {
  return {
    tag_name: 'v1.0.14+27',
    body: 'Fix the printed table',
    assets: [
      asset('app-release.apk'),
      asset('Echo Report Studio Setup 1.0.14.exe'),
      asset('Echo Report Studio 1.0.14.exe'),
    ],
    ...overrides,
  };
}

describe('release contract', () => {
  it('points both shells at the same published latest release', () => {
    expect(RELEASES_API).toBe('https://api.github.com/repos/kinanmjeed88/D.hassan/releases/latest');
    // The Electron main process mirrors these constants, so the shape matters.
    expect(RELEASE_DOWNLOAD_PREFIX).toBe('/kinanmjeed88/D.hassan/releases/download/');
  });

  it('normalises the tag, the notes and the assets', () => {
    const release = parseRelease(payload());
    expect(release).not.toBeNull();
    expect(release!.version).toBe('1.0.14+27');
    expect(release!.notes).toBe('Fix the printed table');
    expect(release!.assets.map((entry) => entry.name)).toEqual([
      'app-release.apk',
      'Echo Report Studio Setup 1.0.14.exe',
      'Echo Report Studio 1.0.14.exe',
    ]);
  });

  it('rejects a payload without a usable version', () => {
    expect(parseRelease(null)).toBeNull();
    expect(parseRelease('1.0.14')).toBeNull();
    expect(parseRelease({})).toBeNull();
    expect(parseRelease({ tag_name: 'latest' })).toBeNull();
    expect(parseRelease({ tag_name: 14 })).toBeNull();
  });

  it('tolerates missing notes and malformed assets instead of throwing', () => {
    const release = parseRelease({
      tag_name: '1.0.14',
      assets: [
        null,
        3,
        {},
        { name: 'app-release.apk' },
        { browser_download_url: 'x' },
        asset('app-release.apk'),
      ],
    });
    expect(release).not.toBeNull();
    expect(release!.notes).toBe('');
    expect(release!.assets).toEqual([
      { name: 'app-release.apk', url: `${BASE}/v1.0.14+27/app-release.apk`, size: 0 },
    ]);
  });

  it('selects the signed APK for Android', () => {
    const release = parseRelease(payload())!;
    expect(pickApkAsset(release)?.name).toBe('app-release.apk');
    expect(pickApkAsset({ ...release, assets: [] })).toBeNull();
  });

  it('prefers the NSIS installer over the portable exe on Windows', () => {
    const release = parseRelease(payload())!;
    expect(pickWindowsInstaller(release)?.name).toBe('Echo Report Studio Setup 1.0.14.exe');

    const portableOnly = parseRelease(payload({ assets: [asset('Echo Report Studio 1.0.14.exe')] }))!;
    // A release with only a portable build still updates the app.
    expect(pickWindowsInstaller(portableOnly)?.name).toBe('Echo Report Studio 1.0.14.exe');

    const other = parseRelease(payload({ assets: [asset('app-release.apk'), asset('notes.txt')] }))!;
    expect(pickWindowsInstaller(other)).toBeNull();
  });

  it('reads the version out of the tag, with or without the v prefix', () => {
    expect(parseReleaseVersion('v1.0.14+27')).toBe('1.0.14+27');
    expect(parseReleaseVersion('1.0.14')).toBe('1.0.14');
    expect(parseReleaseVersion(' V2.3.4-rc.1 ')).toBe('2.3.4-rc.1');
    expect(parseReleaseVersion('release-1.0.14')).toBeNull();
    expect(parseReleaseVersion('')).toBeNull();
    expect(parseReleaseVersion(undefined)).toBeNull();
  });
});

describe('version ordering', () => {
  it('orders by major, minor and patch', () => {
    expect(compareVersions('1.0.14', '1.0.13')).toBe(1);
    expect(compareVersions('1.0.13', '1.0.14')).toBe(-1);
    expect(compareVersions('1.0.14', '1.0.14')).toBe(0);
    expect(compareVersions('1.1.0', '1.0.99')).toBe(1);
    expect(compareVersions('2.0.0', '1.99.99')).toBe(1);
    expect(compareVersions('1.0.9', '1.0.10')).toBe(-1);
  });

  it('orders prereleases below the matching release', () => {
    expect(compareVersions('1.0.0-rc.1', '1.0.0')).toBe(-1);
    expect(compareVersions('1.0.0', '1.0.0-rc.1')).toBe(1);
    expect(compareVersions('1.0.0-rc.2', '1.0.0-rc.1')).toBe(1);
    expect(compareVersions('1.0.0-beta', '1.0.0-rc.1')).toBe(-1);
  });

  it('uses the build number as a tie-breaker between identical versions', () => {
    // The app ships 1.0.3 in package.json but tags the run as 1.0.3+57, so the
    // installed build must still see the published artefact as newer.
    expect(compareVersions('1.0.3+57', '1.0.3')).toBe(1);
    expect(compareVersions('1.0.3', '1.0.3+57')).toBe(-1);
    expect(compareVersions('1.0.3+58', '1.0.3+57')).toBe(1);
    expect(compareVersions('1.0.3+9', '1.0.3+57')).toBe(-1);
    expect(compareVersions('1.0.3+57', '1.0.3+57')).toBe(0);
  });

  it('treats unparseable versions as equal rather than crashing the app', () => {
    expect(compareVersions('nonsense', '1.0.0')).toBe(0);
    expect(compareVersions('1.0.0', '')).toBe(0);
    expect(parseSemver('1.0.14+27')).toEqual({
      major: 1,
      minor: 0,
      patch: 14,
      prerelease: [],
      buildMetadata: ['27'],
    });
    expect(parseSemver('1.2')).toBeNull();
    // The `v` of a release tag is stripped by `parseReleaseVersion`, not here.
    expect(parseSemver('v1.0.14')).toBeNull();
  });
});

describe('asset url trust', () => {
  it('accepts release assets of this repository over https', () => {
    expect(isTrustedReleaseAssetUrl(`${BASE}/v1.0.14+27/app-release.apk`)).toBe(true);
    expect(isTrustedReleaseAssetUrl(`${BASE}/v1.0.14%2B27/Echo%20Report%20Studio%20Setup%201.0.14.exe`)).toBe(
      true,
    );
  });

  it('rejects every other source', () => {
    expect(
      isTrustedReleaseAssetUrl('http://github.com' + RELEASE_DOWNLOAD_PREFIX + 'v1/app-release.apk'),
    ).toBe(false);
    expect(
      isTrustedReleaseAssetUrl(
        'https://evil.example/kinanmjeed88/D.hassan/releases/download/v1/app-release.apk',
      ),
    ).toBe(false);
    expect(
      isTrustedReleaseAssetUrl('https://github.com/other/repo/releases/download/v1/app-release.apk'),
    ).toBe(false);
    expect(
      isTrustedReleaseAssetUrl('https://github.com/kinanmjeed88/D.hassan/archive/refs/heads/main.zip'),
    ).toBe(false);
    expect(
      isTrustedReleaseAssetUrl(
        'https://user:pass@github.com' + RELEASE_DOWNLOAD_PREFIX + 'v1/app-release.apk',
      ),
    ).toBe(false);
    expect(isTrustedReleaseAssetUrl('not a url')).toBe(false);
    expect(isTrustedReleaseAssetUrl('')).toBe(false);
  });
});
