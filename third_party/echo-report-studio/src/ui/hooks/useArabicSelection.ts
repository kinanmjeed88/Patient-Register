import { useEffect } from 'react';

/** Work in logical UTF-16 offsets, even for backward selections in mixed RTL text. */
export function useArabicSelection() {
  useEffect(() => {
    const remove = (event: InputEvent) => {
      const field = event.target;
      if (
        !event.cancelable ||
        event.isComposing ||
        !['deleteContentBackward', 'deleteContentForward'].includes(event.inputType)
      )
        return;
      if (
        !(field instanceof HTMLInputElement || field instanceof HTMLTextAreaElement) ||
        field.readOnly ||
        field.disabled ||
        !field.closest('.app')
      )
        return;
      const start = field.selectionStart;
      let end = field.selectionEnd;
      if (
        start === null ||
        end === null ||
        start === end ||
        !/[\u0600-\u06ff]/u.test(field.value.slice(start, end))
      )
        return;
      // A selection can stop just before the vowel marks on the last letter.
      while (end < field.value.length && /\p{Mark}/u.test(field.value[end]!)) end++;
      event.preventDefault();
      field.setRangeText('', start, end, 'start');
      field.dispatchEvent(new InputEvent('input', { bubbles: true, inputType: event.inputType }));
    };
    document.addEventListener('beforeinput', remove);
    return () => document.removeEventListener('beforeinput', remove);
  }, []);
}
