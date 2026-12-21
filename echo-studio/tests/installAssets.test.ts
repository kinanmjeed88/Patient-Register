import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { describe, expect, it } from 'vitest';

interface ManifestIcon {
  readonly src: string;
  readonly sizes: string;
  readonly type: string;
  readonly purpose: string;
}

const manifest = JSON.parse(readFileSync(resolve(process.cwd(), 'public/manifest.webmanifest'), 'utf8')) as {
  display: string;
  icons: readonly ManifestIcon[];
};
const indexHtml = readFileSync(resolve(process.cwd(), 'index.html'), 'utf8');

describe('installable app assets', () => {
  it('links the manifest and platform icons from the web shell', () => {
    expect(indexHtml).toContain('rel="manifest" href="./manifest.webmanifest"');
    expect(indexHtml).toContain('rel="icon" type="image/svg+xml" href="./favicon.svg"');
    expect(indexHtml).toContain('rel="apple-touch-icon" href="./apple-touch-icon.png"');
    expect(manifest.display).toBe('standalone');
  });

  it('ships valid 192px, 512px, and maskable PNG icons', () => {
    expect(manifest.icons.map((icon) => icon.sizes)).toEqual(['192x192', '512x512', '512x512']);
    expect(manifest.icons[2]?.purpose).toBe('maskable');

    for (const icon of manifest.icons) {
      expect(icon.type).toBe('image/png');
      const image = readFileSync(resolve(process.cwd(), 'public', icon.src.replace(/^\.\//u, '')));
      expect(image.toString('hex', 0, 8)).toBe('89504e470d0a1a0a');
      expect(image.readUInt32BE(16)).toBe(Number(icon.sizes.split('x')[0]));
      expect(image.readUInt32BE(20)).toBe(Number(icon.sizes.split('x')[1]));
    }
  });

  it('allows only the updater API through the otherwise local-only connection policy', () => {
    expect(indexHtml).toContain("connect-src 'self' https://api.github.com");
  });
});
