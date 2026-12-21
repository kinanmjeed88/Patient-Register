import { afterEach, describe, expect, it, vi } from 'vitest';
import { printPage } from '@/platform/browserAdapter';

describe('printPage', () => {
  afterEach(() => {
    vi.restoreAllMocks();
  });

  it('prints in place when the dialog opens', () => {
    const print = vi.spyOn(window, 'print').mockImplementation(() => {
      // A real dialog fires beforeprint before blocking on the user.
      window.dispatchEvent(new Event('beforeprint'));
    });
    expect(() => printPage()).not.toThrow();
    expect(print).toHaveBeenCalledOnce();
  });

  it('falls back to a print window when the frame suppresses window.print', () => {
    // A sandboxed frame ignores window.print() silently and fires no event.
    vi.spyOn(window, 'print').mockImplementation(() => undefined);
    const fakeDocument = { open: vi.fn(), write: vi.fn(), close: vi.fn() };
    const fakeWindow = {
      document: fakeDocument,
      focus: vi.fn(),
      print: vi.fn(),
      close: vi.fn(),
    };
    vi.spyOn(window, 'open').mockReturnValue(fakeWindow as unknown as Window);

    expect(() => printPage()).not.toThrow();
    // The copy of the document is printed from the new window instead.
    expect(fakeDocument.write).toHaveBeenCalledOnce();
    expect(fakeWindow.print).toHaveBeenCalledOnce();
  });

  it('raises a platform error when nothing can print', () => {
    vi.spyOn(window, 'print').mockImplementation(() => undefined);
    vi.spyOn(window, 'open').mockReturnValue(null);
    expect(() => printPage()).toThrow(/blocked/);
  });
});
