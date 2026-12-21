# Echo Report Studio — Dr. Hassan Ali Ajeel

تطبيق تقارير تخطيط صدى القلب (Echocardiography) للدكتور **حسن علي عجيل**، يعمل على **أندرويد (APK)** و**ويندوز (برنامج مكتبي)** من قاعدة شيفرة واحدة، ويُبنى بالكامل عبر **GitHub Actions**.

An offline-first echocardiography reporting studio shared by an **Android app** and a **Windows desktop program**. One TypeScript core, two native shells, zero runtime network calls.

> **قاعدة ثابتة / Standing rule:** every change — feature, fix, print or update behaviour — ships to the **Android APK and the Windows build in the same commit**, at the same quality. The full instructions for any agent working on this repository live in [`AGENTS.md`](AGENTS.md) and are enforced by `tests/parityPolicy.test.ts` and `tests/desktopParity.test.ts`.

---

## Features / الميزات

| Requirement                                      | Implementation                                                                                                                                                                                                                                                                                                                                                     |
| ------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| **Filter-driven worksheet** (المطلوب: نظام فلتر) | Six clinical presets (`adult-general`, `heart-failure`, `valvular`, `pediatric`, `post-op`, `constrained`). A filter selects the parameters, their reference ranges, the severity grading and the summary box of the printed report. Measurements survive filter switching.                                                                                        |
| **System printing / تصدير الصورة**               | The printer button saves the report automatically and opens the operating system's own print dialog: the native Windows dialog on desktop, **Android's print service (PrintManager — printers + "Save as PDF")** in the APK, and `window.print()` on web. Exporting a page image (PNG/JPEG, 1×–4×) also saves the report first — there is no separate save button. |
| **Very high-resolution image**                   | The report is laid out once (`computeReportLayout`) and painted to canvas at 1×–4× (96–384 dpi; 3× ≈ 288 dpi A4). PNG (lossless) or JPEG. Same layout object drives the on-screen preview, so preview == export.                                                                                                                                                   |
| **Store everything + backup**                    | Every report, finding and setting is persisted in IndexedDB. One-click **backup** produces a `.zip` containing `manifest.json` + one JSON file per report under `Patient/Year/Month/`, plus all settings. Restore validates the archive and refuses corrupt or future-format files.                                                                                |
| **Patient files, by date, with search**          | The archive files reports into patient folders (diacritic/hamza-insensitive grouping), then by study month with the newest first. Search runs across name, referrer, file number, date, conclusion and notes with AND semantics.                                                                                                                                   |
| **Built through GitHub**                         | Four workflows: `ci.yml` (verify), `android.yml` (officially signed release APK), `release-android.yml` (versioned signed APK/AAB release), `desktop.yml` (NSIS installer + portable exe). Artefacts are uploaded to every run.                                                                                                                                    |
| **App updates (both shells)**                    | One GitHub release contract drives Android and Windows. Android downloads the signed APK and Android's own installer confirms it; the Windows build downloads the NSIS installer through the Electron main process, launches it and quits so the upgrade can replace the binary. All reports and settings survive either path.                                     |

Additional: bilingual UI (English / العربية with RTL), write directly on the printed page with a draggable formatting bar and learned word suggestions from the first typed letter (most-repeated first), privacy switch to omit the patient name from file names, one-click backup/restore.

### Editing model / نموذج التحرير

Editing happens in exactly one way — **"الكتابة على الصفحة" (write on the page)**: the printed
sheet itself is the editor. The patient grid, measurements and both narrative boxes are typed
directly onto the page; the classic form workspace is gone. Two floating single-row toolbars
serve the narrative boxes (formatting + clipboard, learned word suggestions) — both can be
dragged anywhere on screen, and the suggestions are offered most-repeated word first.

Printing and exporting are the only save triggers the clinician needs: pressing either writes
the report record automatically (no Save button), and printing opens the system print dialog.
Neither button is ever greyed out — pressing one before the patient's name and age are written
explains exactly what is missing.

Every entry on the printed sheet is written **from the right**, matching the Arabic document: the patient grid values, the day-first study date and every measurement in `Parameter Values`. Empty measurement cells print nothing at all — the reference's ruled "write-on" line is gone.

### Clinic identity (ترويسة التقرير)

The doctor block printed on every page is editable in **Settings → Clinic identity**: the "الدكتور" line, the name, the specialty, the board/degree line and the report title. An optional **logo / icon** (PNG or JPG, up to 1.4 MB) can be added, replaced or removed; it is printed centred above the identity block, fitted to the header band with its aspect ratio preserved. The same profile drives the canvas sheet, the PNG/JPEG export and the print layer, and it is persisted with the settings and included in backups. Leaving a line empty restores the signed wording for that line.

The defaults are exactly the signed reference sheet: **الدكتور حسن علي عجيل — اختصاص دقيق بأمراض القلب وقسطرة الشرايين — F.I.B.M.S.(Cardiol.) - CABM(Med.) - M.B.Ch.B. — Echocardiography Report**.

---

## Architecture

```
src/
  core/          platform-free domain logic (100% unit tested)
    types.ts          field & filter contracts
    severity.ts       parsing + ASE-based severity grading
    report.ts         report model, validation, defensive parsing
    archive.ts        patient folders, month grouping, search
    backup.ts         zip backup writer / validating reader
    paths.ts          safe cross-platform file names
    clinic.ts         identity block + logo model (defaults, validation, PNG/JPEG size probe)
    settings.ts       clamped settings model (includes the clinic identity)
    render/           resolution-independent layout + canvas painter
  data/          clinical catalogue: 30 parameters, 6 filters
  services/      IndexedDB repositories, high-DPI image export, offline logo decoder
  platform/      adapter boundary → browser / Capacitor(Android) / Electron(Windows)
  ui/            React components, i18n, state hook
electron/        Windows shell (contextIsolation, no nodeIntegration)
tests/           227 unit / integration / whole-app tests
```

The rule that keeps this maintainable: **`src/core` never imports a platform API.** The UI, the canvas painter and both shells only speak to `core`; binary generation and persistence are injected, which is why the whole flow is testable without Electron, Android or a real canvas.

### Security posture

- Electron: `contextIsolation: true`, `nodeIntegration: false`, `sandbox: true`, preload exposes a fixed method bridge, external navigation and `window.open` blocked, file writes path-traversal guarded.
- Renderer CSP: no remote scripts, no external fonts, no analytics — nothing leaves the device.
- Android: files are written to app-private `Documents/EchoReportStudio` (no broad storage permission) and handed to the OS share sheet.

---

## Local development

```bash
npm ci                 # install
npm run dev            # vite dev server on 0.0.0.0:5173
npm run verify         # typecheck + lint + format + tests + build
npm test               # 227 tests
```

> `npm ci` needs `ELECTRON_SKIP_BINARY_DOWNLOAD=1` in a network-restricted sandbox; CI downloads Electron normally.

### Windows program

```bash
npm run desktop:start  # build + launch the Electron shell
npm run desktop:dist   # build NSIS installer + portable exe into release/
```

### Android APK

Android builds require official release signing (`KEYSTORE_BASE64`, `KEYSTORE_STORE_PASSWORD`, `KEYSTORE_KEY_ALIAS`, `KEYSTORE_KEY_PASSWORD`). Debug, unsigned, and experimental APK builds are blocked by `scripts/android-signing.mjs` and the Gradle release guard:

```bash
npm run build
npx cap add android
npx cap sync android
npm run android:assets
node scripts/android-signing.mjs configure
cd android && ./gradlew assembleRelease   # → app/build/outputs/apk/release/app-release.apk
cd .. && node scripts/android-signing.mjs verify-artifacts
```

Requires JDK 21, the Android SDK (`apksigner` / `aapt2`), and the official release keystore. CI enforces this exact sequence in both `Android APK` and `Android signed release`.

---

## Clinical reference data

Reference ranges follow ASE/EACVI adult chamber quantification (2015) and the 2017 diastolic-function update: LVEF ≥52 %, LVEDD ≤52 mm (women)/≤58 mm (men), IVSd 6–10 mm, LA ≤40 mm, PASP ≤30 mmHg, TAPSE ≥17 mm, aortic-valve area >1.5 cm² (mild) / 1.0–1.5 cm² (moderate) / <1.0 cm² (severe). All values are editable in `src/data/fields.ts` — that file is the single source of truth for labels, units, ranges and hints.

**This is a documentation aid.** Every printed report must be reviewed and signed by the treating physician; the app never auto-generates a diagnosis.

---

## CI/CD

| Workflow                 | Trigger                                | Output                                                                                                                                            |
| ------------------------ | -------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------- |
| `CI`                     | push / PR                              | typecheck, lint, format check, tests, production build + artefact checks                                                                          |
| `Android APK`            | push / PR / manual                     | officially signed release APK (`app-release.apk`), signature-verified with `apksigner` and `aapt2`; debug/unsigned builds are blocked             |
| `Android signed release` | merge to `searchidf` / manual dispatch | versioned, officially signed `app-release.apk` + `app-release.aab` + web update bundle; artifacts are verified before publishing a GitHub Release |
| `Windows Desktop`        | push / PR                              | NSIS installer + portable exe, size-verified                                                                                                      |

Android builds (`Android APK` and `Android signed release`) **must** be officially signed using the repository keystore secrets (`KEYSTORE_BASE64`, `KEYSTORE_STORE_PASSWORD`, `KEYSTORE_KEY_ALIAS`, `KEYSTORE_KEY_PASSWORD`); debug, unsigned, or experimental builds fail immediately. Windows desktop builds remain **unsigned** because no Windows code-signing certificate is provisioned for this repository, so Windows SmartScreen will warn on first run.

---

## Data & privacy

All data stays on the device (IndexedDB). Backups are plain `.zip` of `.json` files — no encryption is applied, so store them on controlled media. Deleting the app's data or uninstalling removes the local archive; **take a backup first**.
