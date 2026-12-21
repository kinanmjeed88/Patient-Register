/** `2026-03-14` → `14 Mar 2026`; invalid input is returned unchanged. */
export function formatStudyDate(isoDate: string, language: 'en' | 'ar' = 'en'): string {
  const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(isoDate);
  if (!match) return isoDate;
  const date = new Date(Date.UTC(Number(match[1]), Number(match[2]) - 1, Number(match[3])));
  if (Number.isNaN(date.getTime())) return isoDate;
  return new Intl.DateTimeFormat(language === 'ar' ? 'ar-IQ' : 'en-GB', {
    day: '2-digit',
    month: 'short',
    year: 'numeric',
    timeZone: 'UTC',
  }).format(date);
}

/** `2026-03-14T08:12:00.000Z` → `14 Mar 2026, 11:12` in the local timezone. */
export function formatTimestamp(isoTimestamp: string, language: 'en' | 'ar' = 'en'): string {
  const date = new Date(isoTimestamp);
  if (Number.isNaN(date.getTime())) return isoTimestamp;
  return new Intl.DateTimeFormat(language === 'ar' ? 'ar-IQ' : 'en-GB', {
    dateStyle: 'medium',
    timeStyle: 'short',
  }).format(date);
}
