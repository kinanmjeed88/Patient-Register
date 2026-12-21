import type { FieldDefinition } from './types';

/**
 * Formats a measurement for display/export.
 * `—` (em dash) marks "not measured" so blank and zero stay distinguishable.
 */
export function formatValue(field: FieldDefinition, rawValue: string): string {
  if (rawValue === '') return '—';
  const parsed = Number(rawValue);
  if (!Number.isFinite(parsed)) return rawValue;
  const digits = field.precision ?? 1;
  // Integers never show a trailing ".0" — it looks like a typo on a printout.
  if (Number.isInteger(parsed) && digits > 0) return String(parsed);
  return parsed.toFixed(digits);
}

export function valueWithUnit(field: FieldDefinition, rawValue: string): string {
  const formatted = formatValue(field, rawValue);
  if (formatted === '—') return formatted;
  return formatted.trimEnd().endsWith(field.unit) ? formatted : `${formatted} ${field.unit}`;
}
