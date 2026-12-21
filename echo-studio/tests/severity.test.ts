import { describe, expect, it } from 'vitest';
import { assessSeverity, normaliseValue, parseMeasurement, severityRank } from '@/core/severity';
import { fieldById } from '@/data/fields';
import type { FieldDefinition } from '@/core/types';

const field = (id: string): FieldDefinition => {
  const found = fieldById(id);
  if (!found) throw new Error(`missing field ${id}`);
  return found;
};

describe('parseMeasurement', () => {
  it('accepts plain, comma and Arabic-Indic decimals', () => {
    expect(parseMeasurement('52')).toBe(52);
    expect(parseMeasurement(' 5,2 ')).toBe(5.2);
    expect(parseMeasurement('٥٫٢')).toBe(5.2);
    expect(parseMeasurement('.5')).toBe(0.5);
    expect(parseMeasurement(-3)).toBe(-3);
  });

  it('rejects junk instead of silently coercing it', () => {
    expect(parseMeasurement('12abc')).toBeNaN();
    expect(parseMeasurement('')).toBeNaN();
    expect(parseMeasurement('   ')).toBeNaN();
    expect(parseMeasurement(null)).toBeNaN();
    expect(parseMeasurement(undefined)).toBeNaN();
    expect(parseMeasurement('1.2.3')).toBeNaN();
    expect(parseMeasurement(Number.POSITIVE_INFINITY)).toBeNaN();
  });

  it('normaliseValue round-trips valid input and blanks invalid input', () => {
    expect(normaliseValue(' ٥٥ ')).toBe('55');
    expect(normaliseValue('abc')).toBe('');
  });
});

describe('assessSeverity — higher is worse', () => {
  it('grades LVEDD through every band', () => {
    const lvedd = field('lvedd');
    expect(assessSeverity(lvedd, '50')?.severity).toBe('normal');
    expect(assessSeverity(lvedd, '52')?.severity).toBe('normal');
    expect(assessSeverity(lvedd, '55')?.severity).toBe('mild');
    expect(assessSeverity(lvedd, '60')?.severity).toBe('moderate');
    expect(assessSeverity(lvedd, '65')?.severity).toBe('severe');
    expect(assessSeverity(lvedd, '120')?.severity).toBe('critical');
  });

  it('returns null when nothing was measured', () => {
    expect(assessSeverity(field('lvedd'), '')).toBeNull();
    expect(assessSeverity(field('lvedd'), '—')).toBeNull();
  });

  it('keeps the abnormal ratio inside 0..1', () => {
    const reading = assessSeverity(field('pasp'), '35');
    expect(reading?.ratio).toBeGreaterThan(0);
    expect(reading?.ratio).toBeLessThanOrEqual(1);
  });

  it('treats PASP per ASE pulmonary-pressure bands', () => {
    const pasp = field('pasp');
    expect(assessSeverity(pasp, '25')?.severity).toBe('normal');
    expect(assessSeverity(pasp, '35')?.severity).toBe('mild');
    expect(assessSeverity(pasp, '50')?.severity).toBe('moderate');
    expect(assessSeverity(pasp, '70')?.severity).toBe('severe');
  });
});

describe('assessSeverity — lower is worse', () => {
  it('grades LVEF as reduced below the normal floor', () => {
    const lvef = field('lvef');
    expect(assessSeverity(lvef, '60')?.severity).toBe('normal');
    expect(assessSeverity(lvef, '52')?.severity).toBe('normal');
    expect(assessSeverity(lvef, '51')?.severity).toBe('low');
    expect(assessSeverity(lvef, '40')?.severity).toBe('moderate');
    expect(assessSeverity(lvef, '20')?.severity).toBe('severe');
  });

  it('grades TAPSE and aortic valve area downwards', () => {
    expect(assessSeverity(field('tapse'), '20')?.severity).toBe('normal');
    expect(assessSeverity(field('tapse'), '12')?.severity).toBe('severe');
    expect(assessSeverity(field('aortic-valve-area'), '3.4')?.severity).toBe('normal');
    expect(assessSeverity(field('aortic-valve-area'), '0.7')?.severity).toBe('severe');
  });
});

describe('severityRank', () => {
  it('orders severities monotonically', () => {
    expect(severityRank('normal')).toBeLessThan(severityRank('mild'));
    expect(severityRank('mild')).toBeLessThan(severityRank('moderate'));
    expect(severityRank('moderate')).toBeLessThan(severityRank('severe'));
    expect(severityRank('severe')).toBeLessThan(severityRank('critical'));
  });
});
