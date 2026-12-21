import { useCallback, useEffect, useRef, useState } from 'react';
import {
  checkAndroidUpdate,
  downloadAndInstallAndroidUpdate,
  type AndroidUpdate,
} from '@/platform/androidUpdater';
import {
  checkDesktopUpdate,
  downloadAndInstallDesktopUpdate,
  type DesktopUpdate,
} from '@/platform/desktopUpdater';
import { APP_VERSION } from '@/ui/hooks/useStudio';
import type { Language } from '@/ui/i18n';

/** A release newer than the one installed on this device. */
export interface PendingUpdate {
  readonly kind: 'android' | 'desktop';
  readonly version: string;
  readonly android?: AndroidUpdate;
  readonly desktop?: DesktopUpdate;
}

export interface AppUpdateState {
  readonly update: PendingUpdate | null;
  readonly checking: boolean;
  readonly installing: boolean;
  /** Download progress 0–100; `null` while the size is unknown. */
  readonly progress: number | null;
  readonly error: string | null;
  /** Status line for the settings panel ("up to date", "check failed"). */
  readonly message: string | null;
  readonly canCheck: boolean;
  readonly check: () => Promise<void>;
  readonly install: () => Promise<void>;
  readonly dismiss: () => void;
}

interface Options {
  readonly platformKind: 'browser' | 'android' | 'desktop';
  readonly currentVersion?: string;
  readonly language: Language;
}

const UPDATABLE: readonly Options['platformKind'][] = ['android', 'desktop'];

/**
 * One update workflow for both shells.
 *
 * Android ships a signed APK that Android's installer confirms; Windows ships an
 * NSIS installer that the Electron main process downloads and launches. The UI
 * is identical, so the Windows build has exactly the same "check for updates"
 * behaviour as the Android app instead of being a second-class citizen.
 */
export function useAppUpdate({
  platformKind,
  currentVersion = APP_VERSION,
  language,
}: Options): AppUpdateState {
  const [update, setUpdate] = useState<PendingUpdate | null>(null);
  const [checking, setChecking] = useState(false);
  const [installing, setInstalling] = useState(false);
  const [progress, setProgress] = useState<number | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [message, setMessage] = useState<string | null>(null);
  const busy = useRef(false);
  const canCheck = UPDATABLE.includes(platformKind);

  const check = useCallback(async () => {
    if (!canCheck || busy.current) return;
    busy.current = true;
    setChecking(true);
    setMessage(null);
    try {
      if (platformKind === 'android') {
        const found = await checkAndroidUpdate(currentVersion);
        setUpdate(found ? { kind: 'android', version: found.version, android: found } : null);
        if (!found) setMessage(language === 'ar' ? 'التطبيق محدّث إلى أحدث إصدار.' : 'The app is up to date.');
      } else {
        const found = await checkDesktopUpdate(currentVersion);
        setUpdate(found ? { kind: 'desktop', version: found.version, desktop: found } : null);
        if (!found) setMessage(language === 'ar' ? 'التطبيق محدّث إلى أحدث إصدار.' : 'The app is up to date.');
      }
    } catch {
      setMessage(
        language === 'ar'
          ? 'تعذر التحقق من التحديث. تحقق من اتصال الإنترنت وحاول مجدداً.'
          : 'Could not check for updates. Check your connection and try again.',
      );
    } finally {
      busy.current = false;
      setChecking(false);
    }
  }, [canCheck, currentVersion, language, platformKind]);

  const install = useCallback(async () => {
    if (!update || installing) return;
    setInstalling(true);
    setProgress(0);
    setError(null);
    try {
      if (update.kind === 'android' && update.android) {
        await downloadAndInstallAndroidUpdate(update.android, setProgress);
      } else if (update.desktop) {
        await downloadAndInstallDesktopUpdate(update.desktop, setProgress);
      }
      setUpdate(null);
    } catch (failure) {
      setError(describeFailure(failure, language));
    } finally {
      setInstalling(false);
    }
  }, [installing, language, update]);

  // Quiet startup check: it must never block the clinic's first report.
  useEffect(() => {
    if (!canCheck) return;
    let active = true;
    void (async () => {
      try {
        if (platformKind === 'android') {
          const found = await checkAndroidUpdate(currentVersion);
          if (active && found) setUpdate({ kind: 'android', version: found.version, android: found });
        } else {
          const found = await checkDesktopUpdate(currentVersion);
          if (active && found) setUpdate({ kind: 'desktop', version: found.version, desktop: found });
        }
      } catch {
        // Offline start-up: the clinician can retry from Settings.
      }
    })();
    return () => {
      active = false;
    };
  }, [canCheck, currentVersion, platformKind]);

  return {
    update,
    checking,
    installing,
    progress,
    error,
    message,
    canCheck,
    check,
    install,
    dismiss: () => {
      setUpdate(null);
      setError(null);
    },
  };
}

/** Turns a platform failure into a sentence the clinician can act on. */
function describeFailure(failure: unknown, language: Language): string {
  const reason = failure instanceof Error ? failure.message : String(failure);
  const arabic = language === 'ar';
  if (reason.includes('native-installer-unavailable')) {
    return arabic
      ? 'هذا الإصدار يحتاج تثبيت APK مرة واحدة لتفعيل التثبيت الداخلي. بعد ذلك ستتم التنزيلات من داخل التطبيق.'
      : 'This installed version needs a one-time APK installation to enable in-app installation. Future updates can then be installed from here.';
  }
  if (reason.includes('install-permission-denied')) {
    return arabic
      ? 'لم يُسمح بالتثبيت. فعّل السماح بالتثبيت لهذا التطبيق من إعدادات Android ثم أعد المحاولة.'
      : 'Installation was not allowed. Enable installs for this app in Android settings and try again.';
  }
  if (reason.includes('untrusted-release-asset') || reason.includes('invalid-update-package')) {
    return arabic
      ? 'ملف التحديث غير موثوق ولم يُنزّل. لم يتغيّر أي شيء على جهازك.'
      : 'The update package is not trusted and was not downloaded. Nothing on your device changed.';
  }
  if (reason.includes('desktop-update-unavailable')) {
    return arabic
      ? 'تحديثات التطبيق داخل التطبيق متاحة في نسخة الوندوز المثبّتة فقط.'
      : 'In-app updates are available in the installed Windows build only.';
  }
  return arabic
    ? 'تعذر تنزيل التحديث أو تشغيل المثبّت. تحقق من الاتصال وحاول مجدداً.'
    : 'Could not download the update or start its installer. Check your connection and try again.';
}
