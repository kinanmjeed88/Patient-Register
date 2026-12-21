import { useLayoutEffect, useRef } from 'react';

/**
 * Keep Android keyboards and browser autofill from rewriting clinician-entered
 * values. This is shared by every editable patient/name field, not only the
 * name field that also needs visual fitting.
 */
export const TEXT_INPUT_GUARD = {
  autoComplete: 'off',
  autoCorrect: 'off',
  autoCapitalize: 'off',
  spellCheck: false,
} as const;

/** Fit the displayed name, never its stored value. Leave IME geometry alone
 * while the user edits, especially while an Android keyboard composes Arabic. */
export function usePatientName(name: string) {
  const ref = useRef<HTMLInputElement>(null);
  const composing = useRef(false);
  const fitCurrent = useRef<() => void>(() => undefined);

  // Install listeners once. The name itself changes on every keystroke, so
  // putting it in this effect would tear down the IME tracking during a
  // composition update and could resize the input while Gboard commits text.
  useLayoutEffect(() => {
    const field = ref.current;
    if (!field) return;

    const reset = (): void => {
      field.style.removeProperty('font-size');
    };
    const fit = (): void => {
      if (composing.current || document.activeElement === field) return;
      reset();
      const width = field.clientWidth;
      if (!width || field.scrollWidth <= width) return;
      const style = getComputedStyle(field);
      const padding = parseFloat(style.paddingLeft) + parseFloat(style.paddingRight);
      const available = width - padding;
      if (available > 0) {
        field.style.fontSize = `${Math.max(
          10,
          Math.floor((parseFloat(style.fontSize) * available) / (field.scrollWidth - padding)),
        )}px`;
      }
    };
    const onCompositionStart = (): void => {
      composing.current = true;
    };
    const onCompositionEnd = (): void => {
      composing.current = false;
      fit();
    };
    const onBlur = (): void => {
      // Some keyboards do not deliver compositionend when the editor is
      // dismissed; blur ends the composition before fitting the display.
      composing.current = false;
      fit();
    };

    fitCurrent.current = fit;
    fit();
    const observer = typeof ResizeObserver === 'undefined' ? null : new ResizeObserver(fit);
    observer?.observe(field, { box: 'border-box' });
    field.addEventListener('focus', reset);
    field.addEventListener('blur', onBlur);
    field.addEventListener('compositionstart', onCompositionStart);
    field.addEventListener('compositionend', onCompositionEnd);
    return () => {
      observer?.disconnect();
      field.removeEventListener('focus', reset);
      field.removeEventListener('blur', onBlur);
      field.removeEventListener('compositionstart', onCompositionStart);
      field.removeEventListener('compositionend', onCompositionEnd);
      composing.current = false;
      fitCurrent.current = () => undefined;
    };
  }, []);

  // Values may update during composition. The fit function is safe to call on
  // each render: it does nothing while the field is active or composing.
  useLayoutEffect(() => {
    fitCurrent.current();
  }, [name]);

  return {
    ref,
    ...TEXT_INPUT_GUARD,
    title: name,
  };
}
