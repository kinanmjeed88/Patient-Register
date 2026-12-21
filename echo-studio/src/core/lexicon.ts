/**
 * Learning word list for the narrative editors.
 *
 * The clinician types the same clinical phrases hundreds of times. The lexicon
 * learns which words are actually used and how often, so the editor can offer
 * the familiar word as soon as three letters of it are typed. Everything here
 * is pure: the editor computes deltas, the repository persists them, and the
 * suggestion ranking can never disagree with what was stored.
 */

/** One learned word with its usage statistics. */
export interface LexiconEntry {
  readonly word: string;
  readonly count: number;
  readonly lastUsed: number;
}

/** A ranked suggestion shown in the suggestion bar. */
export interface WordSuggestion {
  readonly word: string;
  readonly count: number;
}

/** Minimum prefix typed before suggestions appear (one letter is enough). */
export const SUGGESTION_MIN_PREFIX = 1;

/** Most suggestions offered at once. */
export const SUGGESTION_LIMIT = 6;

/** Shortest word worth remembering ("LA", "LV", "RV" are clinical staples). */
export const MIN_LEARNED_WORD_LENGTH = 2;

/**
 * A word is letters/digits (with combining marks, Arabic or Latin) possibly
 * joined by inner apostrophes or hyphens ("non-obstructive", "mild-moderate").
 */
const WORD_PATTERN = /[\p{L}\p{N}][\p{L}\p{M}\p{N}'’-]*/gu;

/** Case-folded form used for matching and storage (a no-op for Arabic). */
export function normaliseWord(word: string): string {
  return word.trim().toLowerCase();
}

/** Every word-like token of `text`, in order, as typed (not case-folded). */
export function wordsOf(text: string): string[] {
  return text.match(WORD_PATTERN) ?? [];
}

/**
 * Words that are fully typed: every token that is followed by a separator.
 *
 * The token under the caret is still being written and must not be counted
 * yet, so learning only ever sees completed words.
 */
export function committedWords(text: string): string[] {
  const words: string[] = [];
  for (const match of text.matchAll(WORD_PATTERN)) {
    const end = match.index + match[0].length;
    if (end < text.length) words.push(normaliseWord(match[0]));
  }
  return words.filter((word) => word.length >= MIN_LEARNED_WORD_LENGTH);
}

/**
 * Occurrences present in `next` but not yet in `previous`.
 *
 * Both lists are the committed words of one editor, so every edit yields the
 * exact set of words that were *used* since the last snapshot — retyping a
 * deleted word counts again, which is correct (it was used again).
 */
export function countDelta(previous: readonly string[], next: readonly string[]): string[] {
  const seen = new Map<string, number>();
  for (const word of previous) seen.set(word, (seen.get(word) ?? 0) + 1);
  const delta: string[] = [];
  for (const word of next) {
    const remaining = seen.get(word) ?? 0;
    if (remaining > 0) seen.set(word, remaining - 1);
    else delta.push(word);
  }
  return delta;
}

/**
 * The word fragment immediately left of `caret`, together with its range.
 *
 * Returns an empty fragment when the caret does not sit inside a word, which
 * is the signal to hide the suggestion bar.
 */
export function partialWordBefore(text: string, caret: number): { start: number; end: number; word: string } {
  const limit = Math.max(0, Math.min(text.length, Math.trunc(caret)));
  const isWordChar = (char: string | undefined): boolean => !!char && /[\p{L}\p{M}\p{N}'’-]/u.test(char);
  let start = limit;
  while (start > 0 && isWordChar(text[start - 1])) start -= 1;
  return { start, end: limit, word: text.slice(start, limit) };
}

/**
 * Frequent previously-used words that start with `prefix`.
 *
 * One typed letter is enough to open the bar. Ranked most-repeated first
 * (usage count), then by most recent use, then alphabetically for determinism,
 * and limited to {@link SUGGESTION_LIMIT}. The exact prefix itself is never
 * suggested.
 */
export function suggestWords(
  entries: Iterable<LexiconEntry>,
  prefix: string,
  limit: number = SUGGESTION_LIMIT,
): WordSuggestion[] {
  const needle = normaliseWord(prefix);
  if (needle.length < SUGGESTION_MIN_PREFIX) return [];
  const matches: LexiconEntry[] = [];
  for (const entry of entries) {
    if (entry.word.length > needle.length && entry.word.startsWith(needle)) {
      matches.push(entry);
    }
  }
  matches.sort(
    (left, right) =>
      right.count - left.count || right.lastUsed - left.lastUsed || (left.word < right.word ? -1 : 1),
  );
  return matches.map(({ word, count }) => ({ word, count })).slice(0, limit);
}
