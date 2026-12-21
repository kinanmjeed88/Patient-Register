import { useCallback, useEffect, useMemo, useRef } from 'react';
import { suggestWords, type LexiconEntry, type WordSuggestion } from '@/core/lexicon';
import { LexiconRepository } from '@/services/database';

/**
 * Word assistance offered to the narrative editors.
 *
 * `record` receives only *newly used* words (the editor computes the delta);
 * `suggest` ranks the learned vocabulary by frequency. Both are safe to call
 * during typing: `suggest` is synchronous over an in-memory map and `record`
 * batches its persistence writes behind a short debounce.
 */
export interface WordAssist {
  suggest(prefix: string): WordSuggestion[];
  record(words: readonly string[]): void;
}

const FLUSH_DELAY_MS = 1200;

/**
 * Owns the learned vocabulary of this device.
 *
 * The lexicon is loaded once at start-up and kept in memory for instant
 * suggestions; usage counts are flushed to IndexedDB in batches so typing a
 * report never waits on storage.
 */
export function useLexicon(repository?: LexiconRepository): WordAssist {
  const repo = useMemo(() => repository ?? new LexiconRepository(), [repository]);
  const entries = useRef(new Map<string, LexiconEntry>());
  const pending = useRef<string[]>([]);
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null);

  useEffect(() => {
    let cancelled = false;
    void (async () => {
      try {
        const stored = await repo.list();
        if (cancelled) return;
        for (const entry of stored) entries.current.set(entry.word, entry);
      } catch {
        // A missing/unreadable lexicon only costs suggestions, never reports.
      }
    })();
    return () => {
      cancelled = true;
    };
  }, [repo]);

  const flush = useCallback(async () => {
    const words = pending.current;
    pending.current = [];
    if (words.length === 0) return;
    try {
      await repo.record(words);
    } catch {
      // Learning is best-effort: storage trouble must never surface in the UI.
    }
  }, [repo]);

  const record = useCallback(
    (words: readonly string[]): void => {
      if (words.length === 0) return;
      const now = Date.now();
      for (const word of words) {
        const current = entries.current.get(word);
        entries.current.set(word, {
          word,
          count: (current?.count ?? 0) + 1,
          lastUsed: now,
        });
      }
      pending.current.push(...words);
      if (timer.current !== null) clearTimeout(timer.current);
      timer.current = setTimeout(() => {
        timer.current = null;
        void flush();
      }, FLUSH_DELAY_MS);
    },
    [flush],
  );

  // Flush whatever was learned when the editor closes.
  useEffect(
    () => () => {
      if (timer.current !== null) clearTimeout(timer.current);
      void flush();
    },
    [flush],
  );

  const suggest = useCallback(
    (prefix: string): WordSuggestion[] => suggestWords(entries.current.values(), prefix),
    [],
  );

  return useMemo(() => ({ suggest, record }), [suggest, record]);
}
