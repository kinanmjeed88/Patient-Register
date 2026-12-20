import { useEffect, useState } from 'react';
import { APP_VERSION } from '@/ui/hooks/useStudio';
import type { PlatformAdapter } from '@/platform/types';

/**
 * Version actually installed on this device.
 *
 * The bundled `VITE_APP_VERSION` is the fallback; the desktop shell reports the
 * packaged app version, which is what the release server is compared against, so
 * a portable copy and an NSIS install both detect an update correctly.
 */
export function useRuntimeVersion(platform: PlatformAdapter): string {
  const [version, setVersion] = useState(APP_VERSION);

  useEffect(() => {
    let active = true;
    const read = platform.appVersion?.();
    if (!read) return;
    void read
      .then((value) => {
        if (active && typeof value === 'string' && value.trim() !== '') setVersion(value.trim());
      })
      .catch(() => undefined);
    return () => {
      active = false;
    };
  }, [platform]);

  return version;
}
