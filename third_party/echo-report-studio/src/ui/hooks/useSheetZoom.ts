import { useLayoutEffect, type RefObject } from 'react';

/** Only claim two-finger gestures. Single touches remain native for selection and scrolling. */
export function useSheetZoom(frameRef: RefObject<HTMLDivElement>, reportId: string) {
  useLayoutEffect(() => {
    const frame = frameRef.current;
    const viewport = frame?.parentElement;
    if (!frame || !viewport) return;
    let zoom = 1;
    let pinch: { distance: number; start: number; x: number; y: number } | undefined;
    const points = (touches: TouchList) => {
      const [a, b] = touches;
      if (!a || !b || touches.length !== 2) return;
      const bounds = viewport.getBoundingClientRect();
      return {
        distance: Math.hypot(a.clientX - b.clientX, a.clientY - b.clientY),
        x: (a.clientX + b.clientX) / 2 - bounds.left,
        y: (a.clientY + b.clientY) / 2 - bounds.top,
      };
    };
    const start = (event: TouchEvent) => {
      const p = points(event.touches);
      pinch = undefined;
      if (!p?.distance) return;
      if (event.cancelable) event.preventDefault();
      pinch = {
        distance: p.distance,
        start: zoom,
        x: (viewport.scrollLeft + p.x) / zoom,
        y: (viewport.scrollTop + p.y) / zoom,
      };
    };
    const move = (event: TouchEvent) => {
      const p = points(event.touches);
      if (!pinch || !p) return;
      if (event.cancelable) event.preventDefault();
      zoom = Math.min(4, Math.max(1, (pinch.start * p.distance) / pinch.distance));
      frame.style.width = `${zoom * 100}%`;
      viewport.scrollLeft = zoom === 1 ? 0 : pinch.x * zoom - p.x;
      viewport.scrollTop = zoom === 1 ? 0 : pinch.y * zoom - p.y;
    };
    const stop = () => {
      pinch = undefined;
    };
    viewport.addEventListener('touchstart', start, { passive: false });
    viewport.addEventListener('touchmove', move, { passive: false });
    viewport.addEventListener('touchend', stop);
    viewport.addEventListener('touchcancel', stop);
    return () => {
      viewport.removeEventListener('touchstart', start);
      viewport.removeEventListener('touchmove', move);
      viewport.removeEventListener('touchend', stop);
      viewport.removeEventListener('touchcancel', stop);
      frame.style.removeProperty('width');
    };
  }, [frameRef, reportId]);
}
