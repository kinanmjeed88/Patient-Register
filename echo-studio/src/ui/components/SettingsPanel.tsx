import { useState } from 'react';
import {
  CLINIC_LOGO_MAX_CHARS,
  DEFAULT_CLINIC_PROFILE,
  clinicLogoDataUrl,
  decodeBase64,
  normaliseLogo,
  readImageSize,
  type ClinicLogo,
  type ClinicProfile,
} from '@/core/clinic';
import { IMAGE_SCALE_MAX, IMAGE_SCALE_MIN, type AppSettings } from '@/core/settings';
import { t, type Language } from '@/ui/i18n';
import { TEXT_INPUT_GUARD } from '@/ui/hooks/usePatientName';
import { AppMark } from '@/ui/components/AppMark';

export interface SettingsPanelProps {
  readonly settings: AppSettings;
  readonly language: Language;
  readonly platformKind: 'browser' | 'android' | 'desktop';
  /** Version reported by the installed app shell (falls back to the bundle). */
  readonly appVersion: string;
  readonly reportCount: number;
  readonly busy: boolean;
  readonly onChange: (patch: Partial<AppSettings>) => void;
  readonly onCreateBackup: () => void;
  readonly onRestoreBackup: () => void;
  readonly onCheckForUpdates?: () => void;
}

/** Largest logo accepted, in bytes (base64 grows ~4/3, kept well under 2 MB). */
const MAX_LOGO_BYTES = 1_400_000;

export function SettingsPanel(props: SettingsPanelProps): JSX.Element {
  const { settings, language, platformKind } = props;
  const updatable = platformKind === 'android' || platformKind === 'desktop';
  const scale = settings.imageScale;
  const dpi = Math.round(scale * 96);

  return (
    <div className="settings-panel">
      <section className="settings-group app-about-group">
        <h2>{language === 'ar' ? 'التطبيق والتحديثات' : 'App & updates'}</h2>
        <div className="app-about-heading">
          <div className="app-about-brand">
            <span className="app-about-mark">
              <AppMark />
            </span>
            <div>
              <strong>{language === 'ar' ? 'استوديو تقارير الإيكو' : 'Echo Report Studio'}</strong>
              <p className="hint">
                {language === 'ar' ? 'الإصدار' : 'Version'} {props.appVersion} ·{' '}
                {language === 'ar' ? 'رقم البناء' : 'Build'} {import.meta.env.VITE_BUILD_NUMBER ?? '1'}
              </p>
            </div>
          </div>
          <span className="stable-badge">{language === 'ar' ? 'نسخة مستقرة' : 'Stable release'}</span>
        </div>
        <p className="hint">
          {platformKind === 'android'
            ? language === 'ar'
              ? 'يتحقق التطبيق تلقائياً عند التشغيل، ويمكنك البحث عن تحديث يدوياً. يُنزّل ملف APK داخل التطبيق، ثم يعرض Android شاشة التثبيت الآمنة لتأكيد التحديث.'
              : 'Updates are checked at startup, or manually here. The APK downloads inside the app; Android then shows its secure installer for confirmation.'
            : platformKind === 'desktop'
              ? language === 'ar'
                ? 'يتحقق برنامج الوندوز تلقائياً عند التشغيل، ويمكنك البحث عن تحديث يدوياً. يُنزّل مثبّت ويندوز ثم يُشغّل ويُغلق البرنامج لإكمال التحديث، وتبقى كل التقارير والإعدادات محفوظة.'
                : 'The Windows app checks at startup, or manually here. It downloads the Windows installer, runs it and closes itself to finish; every report and setting is preserved.'
              : language === 'ar'
                ? 'تحديثات التطبيق داخل التطبيق متاحة في نسختي Android والوندوز المثبّتتين.'
                : 'In-app updates are available in the installed Android and Windows builds.'}
        </p>
        {updatable ? (
          <div className="update-settings-action">
            <button type="button" className="button" onClick={props.onCheckForUpdates}>
              {language === 'ar' ? 'التحقق من التحديثات الآن' : 'Check for updates now'}
            </button>
          </div>
        ) : null}
      </section>

      <section className="settings-group app-developer-group">
        <h2>{language === 'ar' ? 'البيانات الشخصية للمطور' : 'Developer'}</h2>
        <p className="hint">
          {language === 'ar'
            ? 'من يقف خلف التطبيق، وكيف تصل إليه.'
            : 'Who is behind the app, and how to reach them.'}
        </p>
        <div className="developer-card">
          <div className="developer-copy">
            <strong>كنان الصائغ</strong>
            <span>Kinan Al-Sayegh</span>
            <span className="hint">
              {language === 'ar' ? 'للتواصل لتقديم أي ملاحظة' : 'Contact me with feedback or suggestions'}
            </span>
          </div>
          <a
            className="telegram-link"
            href="https://t.me/kinanmjeed"
            target="_blank"
            rel="noreferrer"
            aria-label="Telegram: Kinan Al-Sayegh"
          >
            <svg viewBox="0 0 24 24" aria-hidden="true">
              <path d="M21.7 4.4 18.5 20c-.24 1.1-.88 1.37-1.78.85l-4.92-3.63-2.38 2.29c-.26.27-.48.49-.98.49l.35-5 9.1-8.22c.4-.35-.09-.55-.62-.2L6.02 13.7l-4.82-1.5c-1.05-.33-1.07-1.05.22-1.56L20.3 3.3c.88-.32 1.65.22 1.4 1.1Z" />
            </svg>
            <span>Telegram</span>
          </a>
        </div>
      </section>

      <ClinicIdentitySection settings={settings} language={language} onChange={props.onChange} />

      <section className="settings-group">
        <h2>{t('language', language)}</h2>
        <div className="segmented" role="radiogroup" aria-label={t('language', language)}>
          {(['en', 'ar'] as const).map((option) => (
            <button
              key={option}
              type="button"
              role="radio"
              aria-checked={settings.language === option}
              className={settings.language === option ? 'is-selected' : ''}
              onClick={() => props.onChange({ language: option })}
            >
              {option === 'en' ? 'English' : 'العربية'}
            </button>
          ))}
        </div>
      </section>

      <section className="settings-group">
        <h2>{t('imageQuality', language)}</h2>
        <label className="range-field">
          <input
            type="range"
            min={IMAGE_SCALE_MIN}
            max={IMAGE_SCALE_MAX}
            step={0.5}
            value={scale}
            onChange={(event) => props.onChange({ imageScale: Number(event.target.value) })}
          />
          <span className="range-value">
            {scale}× · {dpi} dpi
          </span>
        </label>
        <div className="segmented" role="radiogroup" aria-label="format">
          {(['png', 'jpg'] as const).map((format) => (
            <button
              key={format}
              type="button"
              role="radio"
              aria-checked={settings.imageFormat === format}
              className={settings.imageFormat === format ? 'is-selected' : ''}
              onClick={() => props.onChange({ imageFormat: format })}
            >
              {format.toUpperCase()}
            </button>
          ))}
        </div>
        <p className="hint">
          {language === 'ar'
            ? 'الدقة العالية تناسب الطباعة والأرشفة. PNG بلا فقدان للجودة.'
            : 'Higher scale suits print and archiving. PNG is lossless.'}
        </p>
      </section>

      <section className="settings-group">
        <h2>{t('settings', language)}</h2>
        <label className="checkbox-field">
          <input
            type="checkbox"
            checked={settings.includePatientNameInFileName}
            onChange={(event) => props.onChange({ includePatientNameInFileName: event.target.checked })}
          />
          <span>
            {language === 'ar' ? 'إظهار اسم المريض في اسم الملف' : 'Include patient name in file name'}
          </span>
        </label>
        <p className="hint">{t('settingsHint', language)}</p>
      </section>

      <section className="settings-group">
        <h2>{t('backup', language)}</h2>
        <p className="hint">
          {language === 'ar'
            ? `${props.reportCount} تقرير محفوظ على هذا الجهاز. النسخة الاحتياطية تشمل جميع التقارير والإعدادات.`
            : `${props.reportCount} reports stored on this device. Backups include every report and all settings.`}
        </p>
        <div className="button-row">
          <button
            type="button"
            className="button primary"
            onClick={props.onCreateBackup}
            disabled={props.busy}
          >
            {t('createBackup', language)}
          </button>
          <button type="button" className="button" onClick={props.onRestoreBackup} disabled={props.busy}>
            {t('restoreBackup', language)}
          </button>
        </div>
      </section>
    </div>
  );
}

// -------------------------------------------------------------- identity
const IDENTITY_FIELDS = [
  { key: 'doctorTitle', labelEn: '“Doctor” line', labelAr: 'سطر «الدكتور»', size: 'narrow' },
  { key: 'doctorName', labelEn: "Doctor's name", labelAr: 'اسم الطبيب', size: 'wide' },
  { key: 'specialty', labelEn: 'Specialty', labelAr: 'الاختصاص', size: 'wide' },
  { key: 'boardLine', labelEn: 'Board / degrees', labelAr: 'الشهادات والدرجات', size: 'wide' },
  { key: 'reportTitle', labelEn: 'Report title', labelAr: 'عنوان التقرير', size: 'wide' },
] as const;

interface ClinicIdentitySectionProps {
  readonly settings: AppSettings;
  readonly language: Language;
  readonly onChange: (patch: Partial<AppSettings>) => void;
}

/**
 * The doctor / clinic block printed on every page, editable in one place.
 *
 * Every field falls back to the signed template's wording when left empty, and
 * both the PNG/Word exports and the on-screen sheet read the same profile, so a
 * change here is what the next report prints.
 */
function ClinicIdentitySection({ settings, language, onChange }: ClinicIdentitySectionProps): JSX.Element {
  const clinic = settings.clinic;
  const [editing, setEditing] = useState<{ key: string; value: string } | null>(null);
  const [logoError, setLogoError] = useState<string | null>(null);

  const patchClinic = (patch: Partial<ClinicProfile>): void => {
    onChange({ clinic: { ...clinic, ...patch } });
  };

  const applyLogo = (logo: ClinicLogo | null): void => {
    patchClinic({ logo });
  };

  const onPickLogo = (file: File | undefined): void => {
    // Reading and decoding are both asynchronous; the guard below keeps the
    // stored logo valid even if the user closes the panel immediately.
    if (!file) return;
    setLogoError(null);
    if (file.type !== 'image/png' && file.type !== 'image/jpeg') {
      setLogoError(language === 'ar' ? 'اختر صورة PNG أو JPG فقط.' : 'Choose a PNG or JPG image only.');
      return;
    }
    if (file.size > MAX_LOGO_BYTES) {
      setLogoError(
        language === 'ar' ? 'حجم الصورة كبير جداً (الحد 1.4 ميغابايت).' : 'Image is too large (1.4 MB limit).',
      );
      return;
    }
    const reader = new FileReader();
    reader.onerror = () =>
      setLogoError(language === 'ar' ? 'تعذر قراءة الملف.' : 'The file could not be read.');
    reader.onload = () => {
      const dataUrl = typeof reader.result === 'string' ? reader.result : '';
      const logo = logoFromDataUrl(dataUrl, file.type);
      if (!logo) {
        setLogoError(
          language === 'ar'
            ? 'تعذر تحميل الصورة. جرّب صورة أخرى.'
            : 'That image could not be loaded. Try another file.',
        );
        return;
      }
      applyLogo(logo);
    };
    reader.readAsDataURL(file);
  };

  return (
    <section className="settings-group clinic-group">
      <div className="card-title-row">
        <h2>{t('clinicIdentity', language)}</h2>
        <span className="muted">{t('clinicIdentityHint', language)}</span>
      </div>

      <div className="clinic-fields">
        {IDENTITY_FIELDS.map((field) => (
          <label className={`form-field${field.size === 'narrow' ? ' is-narrow' : ''}`} key={field.key}>
            <span>{language === 'ar' ? field.labelAr : field.labelEn}</span>
            <input
              type="text"
              dir="auto"
              {...TEXT_INPUT_GUARD}
              value={editing?.key === field.key ? editing.value : clinic[field.key]}
              onBlur={() => setEditing(null)}
              placeholder={DEFAULT_CLINIC_PROFILE[field.key]}
              onChange={(event) => {
                setEditing({ key: field.key, value: event.target.value });
                patchClinic({ [field.key]: event.target.value } as Partial<ClinicProfile>);
              }}
            />
          </label>
        ))}
      </div>

      <div className="clinic-logo">
        <div className="clinic-logo-preview">
          {clinic.logo ? (
            <img src={clinicLogoDataUrl(clinic.logo)} alt="" />
          ) : (
            <span className="muted">
              {language === 'ar' ? 'لا توجد صورة — ترويسة نصية' : 'No image — text header'}
            </span>
          )}
        </div>
        <div className="clinic-logo-actions">
          {/*
            The file input is rendered inside its own label so a click/keyboard
            activation reaches it without a scripted `.click()` on a hidden node.
          */}
          <label className="button small clinic-logo-pick">
            <input
              type="file"
              accept="image/png,image/jpeg"
              className="sr-only"
              aria-label={t('chooseLogo', language)}
              onChange={(event) => {
                onPickLogo(event.target.files?.[0]);
                // Allows picking the same file again after removing it.
                event.target.value = '';
              }}
            />
            <span>{clinic.logo ? t('replaceLogo', language) : t('chooseLogo', language)}</span>
          </label>
          {clinic.logo ? (
            <button type="button" className="button ghost small" onClick={() => applyLogo(null)}>
              {t('removeLogo', language)}
            </button>
          ) : null}
          <p className="hint">{t('logoHint', language)}</p>
        </div>
      </div>

      {logoError ? (
        <p className="field-error" role="alert">
          {logoError}
        </p>
      ) : null}

      <div className="button-row">
        <button
          type="button"
          className="button ghost small"
          onClick={() => onChange({ clinic: signedTemplate() })}
        >
          {t('restoreIdentityDefaults', language)}
        </button>
      </div>
    </section>
  );
}

/** The signed template's identity block: text lines only, no logo. */
function signedTemplate(): ClinicProfile {
  return { ...DEFAULT_CLINIC_PROFILE, logo: null };
}

/**
 * Validates a picked image and derives its intrinsic size from the file header.
 *
 * Reading the PNG/JPEG header keeps the whole path synchronous and deterministic
 * (and testable without a decoder); `normaliseLogo` then rejects anything that
 * must not be stored, so the caller can show a message instead of printing a
 * blank box.
 */
export function logoFromDataUrl(dataUrl: string, mimeType: string): ClinicLogo | null {
  const match = /^data:([^;]+);base64,([A-Za-z0-9+/=]+)$/.exec(dataUrl);
  if (!match) return null;
  const payload = match[2] ?? '';
  if (payload.length > CLINIC_LOGO_MAX_CHARS) return null;
  const size = readImageSize(decodeBase64(payload));
  if (!size) return null;
  return normaliseLogo({ mimeType, data: payload, width: size.width, height: size.height });
}
