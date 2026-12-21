import { templateHotspots } from '@/core/template/hotspots';

/** Convenience wrapper so geometry assertions read clearly. */
export function describeHotspots(boxHeights?: { report?: number; conclusion?: number }) {
  return templateHotspots({ boxHeights }).cells;
}
