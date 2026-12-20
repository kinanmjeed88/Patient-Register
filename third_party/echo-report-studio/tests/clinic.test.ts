import { describe, expect, it } from 'vitest';
import {
  CLINIC_LOGO_MAX_CHARS,
  DEFAULT_CLINIC_PROFILE,
  clinicLogoBytes,
  clinicLogoDataUrl,
  decodeBase64,
  isDefaultClinicProfile,
  normaliseClinicProfile,
  normaliseLogo,
  readImageSize,
} from '@/core/clinic';
import { templateLayout } from '@/core/template/layout';
import { paintTemplate, type Canvas2D } from '@/core/template/paint';
import { createEmptyReport } from '@/core/report';
import { logoFromDataUrl } from '@/ui/components/SettingsPanel';

/** 1 × 1 PNG, base64 (`base64-decode`d below into real bytes). */
const PNG_1x1 =
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';

function pngHeader(width: number, height: number): Uint8Array {
  const bytes = decodeBase64(PNG_1x1);
  // Rewrite IHDR width/height (big endian, offsets 16 and 20).
  const write = (offset: number, value: number): void => {
    bytes[offset] = (value >>> 24) & 0xff;
    bytes[offset + 1] = (value >>> 16) & 0xff;
    bytes[offset + 2] = (value >>> 8) & 0xff;
    bytes[offset + 3] = value & 0xff;
  };
  write(16, width);
  write(20, height);
  return bytes;
}

function toBase64(bytes: Uint8Array): string {
  let binary = '';
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary);
}

/** Minimal 3-component JPEG header: SOI + SOF0 with the given size. */
function jpegHeader(width: number, height: number): Uint8Array {
  return new Uint8Array([
    0xff,
    0xd8, // SOI
    0xff,
    0xc0,
    0x00,
    0x11,
    0x08, // SOF0, length 17, precision 8
    (height >> 8) & 0xff,
    height & 0xff,
    (width >> 8) & 0xff,
    width & 0xff,
    0x03,
    0x01,
    0x22,
    0x00,
    0x02,
    0x11,
    0x01,
    0x03,
    0x11,
    0x01,
    0xff,
    0xd9, // EOI
  ]);
}

describe('image size probe', () => {
  it('reads PNG dimensions from the IHDR header', () => {
    expect(readImageSize(pngHeader(120, 60))).toEqual({ width: 120, height: 60 });
  });

  it('reads JPEG dimensions from the start-of-frame marker', () => {
    expect(readImageSize(jpegHeader(300, 150))).toEqual({ width: 300, height: 150 });
  });

  it('rejects payloads that are not PNG/JPEG', () => {
    expect(readImageSize(new Uint8Array([1, 2, 3, 4, 5]))).toBeNull();
    expect(readImageSize(new Uint8Array(0))).toBeNull();
    // PNG signature but a zero dimension is unusable.
    expect(readImageSize(pngHeader(0, 40))).toBeNull();
  });
});

describe('logo normalisation', () => {
  const png = toBase64(pngHeader(200, 100));

  it('accepts a PNG payload with a real header', () => {
    expect(logoFromDataUrl(`data:image/png;base64,${png}`, 'image/png')).toEqual({
      mimeType: 'image/png',
      data: png,
      width: 200,
      height: 100,
    });
  });

  it('rejects a data URL whose bytes have no readable header', () => {
    expect(logoFromDataUrl('data:image/png;base64,AAAA', 'image/png')).toBeNull();
    expect(logoFromDataUrl('not-a-data-url', 'image/png')).toBeNull();
  });

  it('rejects oversized payloads before decoding', () => {
    const huge = 'A'.repeat(CLINIC_LOGO_MAX_CHARS + 4);
    expect(logoFromDataUrl(`data:image/png;base64,${huge}`, 'image/png')).toBeNull();
    expect(normaliseLogo({ mimeType: 'image/png', data: huge, width: 10, height: 10 })).toBeNull();
  });

  it('round-trips through the data URL helper', () => {
    const logo = { mimeType: 'image/png' as const, data: png, width: 200, height: 100 };
    expect(clinicLogoDataUrl(logo)).toBe(`data:image/png;base64,${png}`);
    expect([...clinicLogoBytes(logo)].slice(0, 4)).toEqual([0x89, 0x50, 0x4e, 0x47]);
  });
});

describe('clinic profile', () => {
  it('detects the untouched signed template', () => {
    expect(isDefaultClinicProfile(normaliseClinicProfile(null))).toBe(true);
    expect(isDefaultClinicProfile(normaliseClinicProfile({ doctorName: 'Other' }))).toBe(false);
  });

  it('completes the signed name when a stored profile still holds the short form', () => {
    // "حسن علي عجيل" predates the surname: it must migrate to the signed name.
    const migrated = normaliseClinicProfile({ doctorName: 'حسن علي عجيل' });
    expect(migrated.doctorName).toBe(DEFAULT_CLINIC_PROFILE.doctorName);
    expect(migrated.doctorName).toBe('حسن علي عجيل الجبوري');
    // A customised name is never touched.
    expect(normaliseClinicProfile({ doctorName: 'Dr. Custom' }).doctorName).toBe('Dr. Custom');
  });

  it('keeps the logo out of the equality check', () => {
    const withLogo = normaliseClinicProfile({
      logo: { mimeType: 'image/png', data: 'AAAA', width: 64, height: 64 },
    });
    expect(isDefaultClinicProfile(withLogo)).toBe(true);
    expect(withLogo.logo).not.toBeNull();
    expect(DEFAULT_CLINIC_PROFILE.logo).toBeNull();
  });
});

describe('painting a logo', () => {
  const logo = { mimeType: 'image/png' as const, data: 'AAAA', width: 200, height: 100 };

  function recorder(): { context: Canvas2D; drawn: [number, number, number, number][]; loaded: string[] } {
    const drawn: [number, number, number, number][] = [];
    const loaded: string[] = [];
    const context = {
      fillStyle: '#000',
      strokeStyle: '#000',
      lineWidth: 1,
      font: '',
      textAlign: 'left' as CanvasTextAlign,
      textBaseline: 'alphabetic' as CanvasTextBaseline,
      direction: 'ltr' as CanvasDirection,
      fillRect: () => undefined,
      strokeRect: () => undefined,
      beginPath: () => undefined,
      moveTo: () => undefined,
      lineTo: () => undefined,
      stroke: () => undefined,
      fillText: () => undefined,
      measureText: () => ({ width: 10 }),
      save: () => undefined,
      restore: () => undefined,
      setTransform: () => undefined,
      drawImage: (_image: CanvasImageSource, x: number, y: number, w: number, h: number) => {
        drawn.push([x, y, w, h]);
      },
    } as Canvas2D;
    return { context, drawn, loaded };
  }

  it('draws the image into the fitted box supplied by the layout', () => {
    const layout = templateLayout(createEmptyReport(), {
      clinic: { ...DEFAULT_CLINIC_PROFILE, logo },
    });
    const image = layout.blocks.find((block) => block.kind === 'image');
    if (image?.kind !== 'image') throw new Error('missing image block');

    const { context, drawn } = recorder();
    paintTemplate(context, layout, {
      images: { load: () => ({ width: 200, height: 100 }) as unknown as CanvasImageSource },
    });
    expect(drawn).toHaveLength(1);
    expect(drawn[0]).toEqual([image.x, image.y, image.width, image.height]);
  });

  it('still paints the page when the logo cannot be decoded', () => {
    const layout = templateLayout(createEmptyReport(), {
      clinic: { ...DEFAULT_CLINIC_PROFILE, logo },
    });
    const { context, drawn } = recorder();
    // No decoder supplied at all (e.g. a surface without image support).
    paintTemplate(context, layout);
    expect(drawn).toHaveLength(0);

    // A decoder that fails also leaves the text header intact.
    const failing = recorder();
    paintTemplate(failing.context, layout, { images: { load: () => null } });
    expect(failing.drawn).toHaveLength(0);
  });
});
