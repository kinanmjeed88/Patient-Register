#!/usr/bin/env node
/**
 * Generates every launcher/installer icon from a single SVG source.
 *
 * Outputs
 *   build/icon.ico                     → Windows installer & executable
 *   resources/icon.png                 → 1024² master for Electron + Capacitor
 *   public/favicon.*                  → browser tab
 *   public/pwa-icon-*.png             → PWA install icons
 *   public/apple-touch-icon.png        → iOS home-screen icon
 *   Android launcher resources         → via `capacitor-assets generate`,
 *                                        after `cap add android` in CI
 *
 * Usage: node scripts/generate-icons.mjs
 */
import { mkdir, readFile, writeFile } from 'node:fs/promises';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { Resvg } from '@resvg/resvg-js';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');

/**
 * Master artwork lives in `assets/icon.svg` so the same file drives the web
 * favicon, the Electron installer icon, and native launcher icons.
 */
const SVG_PATH = join(root, 'assets', 'icon.svg');
const SVG = await readFile(SVG_PATH, 'utf8');

/** ICO container embedding PNG frames (supported by Windows Vista and later). */
function buildIco(pngs) {
  const header = Buffer.alloc(6);
  header.writeUInt16LE(0, 0); // reserved
  header.writeUInt16LE(1, 2); // type: icon
  header.writeUInt16LE(pngs.length, 4);

  const entries = Buffer.alloc(16 * pngs.length);
  let offset = 6 + entries.length;
  pngs.forEach(({ size, data }, index) => {
    const entry = index * 16;
    entries.writeUInt8(size >= 256 ? 0 : size, entry + 0);
    entries.writeUInt8(size >= 256 ? 0 : size, entry + 1);
    entries.writeUInt8(0, entry + 2); // palette
    entries.writeUInt8(0, entry + 3); // reserved
    entries.writeUInt16LE(1, entry + 4); // color planes
    entries.writeUInt16LE(32, entry + 6); // bits per pixel
    entries.writeUInt32LE(data.length, entry + 8);
    entries.writeUInt32LE(offset, entry + 12);
    offset += data.length;
  });

  return Buffer.concat([header, entries, ...pngs.map((png) => png.data)]);
}

function renderPng(size, background = 'rgba(0,0,0,0)') {
  const resvg = new Resvg(SVG, {
    fitTo: { mode: 'width', value: size },
    background,
  });
  return resvg.render().asPng();
}

async function main() {
  const sizes = [16, 24, 32, 48, 64, 128, 256];
  const frames = sizes.map((size) => ({ size, data: renderPng(size) }));

  await mkdir(join(root, 'build'), { recursive: true });
  await mkdir(join(root, 'resources'), { recursive: true });
  await mkdir(join(root, 'public'), { recursive: true });

  await writeFile(join(root, 'build', 'icon.ico'), buildIco(frames));
  await writeFile(join(root, 'resources', 'icon.png'), renderPng(1024));
  await writeFile(join(root, 'public', 'favicon.png'), renderPng(64));
  await writeFile(join(root, 'public', 'favicon.svg'), SVG);
  await writeFile(join(root, 'public', 'pwa-icon-192.png'), renderPng(192));
  await writeFile(join(root, 'public', 'pwa-icon-512.png'), renderPng(512));
  // Keep a solid fill behind the rounded artwork so a launcher mask never
  // exposes transparent corners. The heart and ECG remain within the mask-safe
  // center of the 512px image.
  await writeFile(join(root, 'public', 'pwa-maskable-512.png'), renderPng(512, '#0f766e'));
  await writeFile(join(root, 'public', 'apple-touch-icon.png'), renderPng(180, '#0f766e'));

  console.log(
    `icons written: build/icon.ico (${sizes.join(', ')}) · resources/icon.png 1024² · PWA 192/512²`,
  );
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
