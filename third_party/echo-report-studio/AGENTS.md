# تعليمات الوكلاء — Echo Report Studio

هذا الملف تعليمات ثابتة لأي وكيل أو مطوّر يعمل على هذا المستودع. اقرأه قبل أي تعديل،
ولا تحذفه ولا تُضعفه.

---

## القاعدة الثابتة: الأندرويد والوندوز نسخة واحدة

**كل تعديل مستقبلي — ميزة جديدة، إصلاح خلل، تغيير في الواجهة أو التصدير أو التحديثات أو
الإعدادات — يُطبَّق في نفس التغيير على نسختي الأندرويد (APK) والوندوز (البرنامج المكتبي)،
وبالجودة نفسها.** لا يُقبل تغيير يخصّ إحدى النسختين ويترك الأخرى خلفها، ولا يُقبل «سيُنفَّذ
لاحقاً» أو «خاص بالأندرويد فقط» إلا إذا طلب مالك التطبيق ذلك صراحةً ووُثّق السبب في الكود.

## How this rule is applied

1. **Shared logic first.** Put behaviour in `src/core` or `src/data`, never inside a single
   platform adapter. If a feature needs a platform capability, extend the contract in
   `src/platform/types.ts` and implement it in **every** adapter
   (`web`, `androidAdapter`, `electronAdapter`).
2. **One UI for both shells.** Components live in `src/ui` and are used unchanged by both
   builds. Branch on `platform.kind` only to expose a capability that genuinely differs
   (for example in-app updates), never to fork a screen.
3. **Identical print output.** Anything that changes the printed sheet (canvas preview,
   PNG/JPEG export, the print layer) must go through `src/core/template`, so both
   platforms produce the same page. Never write platform-specific typography.
4. **One update contract.** `src/core/releases.ts` is the only place that knows about
   GitHub releases. Any change there lands in `src/platform/androidUpdater.ts` **and**
   `src/platform/desktopUpdater.ts` + `electron/main.cjs` in the same commit.
5. **Packaging stays buildable on both.** A new dependency or asset must work inside the
   Capacitor (Android) bundle and the Electron (Windows 10/11 x64) bundle: no browser API
   that the Android WebView lacks, no Node module in the renderer.
6. **Tests cover both.** Every feature ships with a test that exercises the shared code and,
   where the shells differ, an explicit contract/parity assertion. Then run
   `npm run verify` (typecheck, lint, format, tests, production build).

## Automatic guards (do not remove or weaken)

- `tests/desktopParity.test.ts` — preload ↔ main IPC channels, every `EchoBridge` member,
  renderer isolation, the trusted-release rules and the Windows 10/11 packaging.
- `tests/parityPolicy.test.ts` — asserts that this file exists and still states the rule.
- `.github/workflows/ci.yml` (verify + web build) and `.github/workflows/desktop.yml`
  (NSIS + portable Windows build). Android packaging: `android.yml` / `release-android.yml`.

## Quality rules

- **No patching.** Fix the cause in the source, never bend a test or a fixture to hide it.
- **No silent regressions.** If a layout or geometry number changes, re-render the sheet
  (`npm run sheet:render`) and look at the page.
- **The printed sheet is the doctor's paper.** Changes to the template must keep it a single
  A4 page, inside the print-safe margins, with nothing clipped.
- Commit messages describe the behaviour change, not the file list.
