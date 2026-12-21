import { templateLayout } from '@/core/template/layout';
import { clampScale, paintTemplate } from '@/core/template/paint';
import { TEMPLATE_WIDTH } from '@/core/template/geometry';
import type { PaintImages } from '@/core/template/paint';
import { clinicImageCache, ensureClinicLogo } from '@/services/clinicImage';
import type { ClinicProfile } from '@/core/clinic';
import type { EchoReport } from '@/core/report';

export interface ExportImageOptions {
  /** 1–4 multiplier of the 167.6 dpi sheet: 1 ≈ 168 dpi, 2 ≈ 335 dpi, 3 ≈ 503 dpi. */
  readonly scale?: number;
  readonly format?: 'png' | 'jpg';
  readonly quality?: number;
  readonly boxHeights?: { readonly report?: number; readonly conclusion?: number };
  /** Doctor / clinic identity (§ Settings → Clinic identity). */
  readonly clinic?: ClinicProfile;
  /** Decoded logo cache; defaults to the shared DOM-backed cache. */
  readonly images?: PaintImages;
}

export interface RenderedImage {
  readonly blob: Blob;
  readonly width: number;
  readonly height: number;
  readonly dpi: number;
}

/**
 * Rasterises the report sheet.
 *
 * The sheet is already laid out in A4 proportion (1387 px ≈ 210 mm), so the
 * export is simply the same layout painted at a higher pixel ratio. At the
 * default 2× a full page is ~2774 px wide (≈335 dpi) — comfortably print grade —
 * while 3× reaches ≈503 dpi for poster-quality archiving.
 */
export async function renderReportImage(
  report: EchoReport,
  options: ExportImageOptions = {},
): Promise<RenderedImage> {
  const scale = clampScale(options.scale ?? 2);
  const format = options.format ?? 'png';
  const layout = templateLayout(report, { boxHeights: options.boxHeights, clinic: options.clinic });
  if (layout.narrativeOverflow) throw new Error('image-text-overflow');
  // The export must contain the logo, so wait for the decode instead of the
  // preview's best-effort synchronous lookup.
  if (layout.blocks.some((block) => block.kind === 'image') && options.clinic?.logo) {
    await ensureClinicLogo(options.clinic.logo);
  }
  const images = options.images ?? clinicImageCache();

  const canvas = document.createElement('canvas');
  canvas.width = Math.round(layout.width * scale);
  canvas.height = Math.round(layout.height * scale);

  const context = canvas.getContext('2d');
  if (!context) throw new Error('canvas-unavailable');
  paintTemplate(context as never, layout, { scale, images });

  const dataUrl = canvas.toDataURL(format === 'jpg' ? 'image/jpeg' : 'image/png', options.quality ?? 0.96);
  const blob = await dataUrlToBlob(dataUrl);
  return {
    blob,
    width: canvas.width,
    height: canvas.height,
    dpi: Math.round((TEMPLATE_WIDTH / 210) * 25.4 * scale),
  };
}

export async function dataUrlToBlob(dataUrl: string): Promise<Blob> {
  const [header, payload] = dataUrl.split(',');
  if (!header || payload === undefined) throw new Error('invalid-data-url');
  const mime = /data:([^;]+)/.exec(header)?.[1] ?? 'application/octet-stream';
  const binary = atob(payload);
  const bytes = new Uint8Array(binary.length);
  for (let index = 0; index < binary.length; index += 1) bytes[index] = binary.charCodeAt(index);
  return new Blob([bytes], { type: mime });
}

export function blobToUint8(blob: Blob): Promise<Uint8Array> {
  if (typeof blob.arrayBuffer === 'function')
    return blob.arrayBuffer().then((buffer) => new Uint8Array(buffer));
  return new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.onload = () => resolve(new Uint8Array(reader.result as ArrayBuffer));
    reader.onerror = () => reject(reader.error);
    reader.readAsArrayBuffer(blob);
  });
}
