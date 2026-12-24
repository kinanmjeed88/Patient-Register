## Echo editor: single side rail for every control; sheet gets the full screen (decided)

- In the editor the horizontal top bar and action bar are replaced by
  ONE side rail (`.editor-rail`, inline-start edge: right in Arabic,
  left in English) holding every control: brand mark, search/settings,
  back, save-state chip, draft conclusion, save-to-patient, export
  image and print (now labelled buttons, not icon-only), archive and
  new report. `ActionBar` renders inside the rail; the sheet column
  contains only the sheet. The rail scrolls vertically on very short
  windows so no control is ever hidden.
- `.app-editor` is a row with no width cap (`.main-editor` drops the
  1640px cap/margin): the sheet area gets all remaining width/height
  and the existing fit-to-both-dimensions sizing (PR #38) applies to
  that larger area. Archive/settings keep the horizontal top bar.
- `assets/echo_studio` regenerated with
  `tool/build_echo_studio_assets.sh`; upstream tests guard the rail
  layout (all controls inside `.editor-rail`, no bar above the sheet).

## Echo editor: whole sheet fitted in a fixed workspace; no pinch zoom (decided)

- The editor is now a fixed-height workspace (`.app-editor` /
  `.main-editor`): the top bar and the single action bar are solid
  in-flow rows and the sheet viewport below them clips instead of
  scrolling, so the sheet can never slide under a translucent sticky
  bar or appear to float over it.
- `EditableSheet` fits the entire A4 sheet into its viewport by BOTH
  dimensions (`min(viewportWidth, viewportHeight * 1387/1962)`),
  observed on the viewport element so sizing has no feedback loop.
  `useSheetZoom` (the two-finger 1x-4x sheet zoom) is removed: the
  sheet always sits at its fit size and needs no manual zooming.
  Keyboard behaviour is unchanged (layout viewport overlays the
  keyboard, so the fit size is stable while typing).
- `assets/echo_studio` regenerated with
  `tool/build_echo_studio_assets.sh`; upstream tests updated
  (fit-by-both-dimensions, no-pinch-zoom, fixed editor layout) and
  the full upstream verify passes (384 tests).

## Echo editor: single action bar; paper fills the available width (decided)

- The editor rendered the same ActionBar twice (top and bottom) so
  the buttons stayed reachable after scrolling. The user asked to
  drop the bottom copy (back / print / export-image are all in the
  top sticky bar, along with the save-state chip, draft-conclusion
  and save-to-patient actions). The bottom instance is removed
  from `App.tsx`; the top sticky bar remains the single source.
- The sheet was capped by a viewport-height formula
  (`min(900px, (100lvh - bars) * 210/297)`), which shrank it on
  wide windows and left the middle area between the bars largely
  unused. `.editor-page` now takes the available width up to a
  readable cap (`min(1200px, 100%)`); the page scrolls under the
  sticky bars when taller than the viewport so nothing disappears,
  and width-based sizing keeps the paper stable while typing with
  the on-screen keyboard floating over it.
- `assets/echo_studio` was regenerated with the repo's own
  `tool/build_echo_studio_assets.sh` (the same build CI runs), so
  the committed bundle matches the edited source.

## Echo Windows blank page: bundle inlined into the served page + in-page error collector (decided)

- Evidence update: the on-device diagnostics banner fired with an
  empty `#root` (document delivered, React never mounted) and no
  forwarded console errors. The app shell renders without waiting
  for IndexedDB, and GPU painting would have left a mounted DOM, so
  the failure is at bundle fetch/execute time, before first render.
- The loopback server now inlines the main JS bundle into the
  served `index.html` as a module script (the bundle contains no
  closing-script sequence) and relaxes the page CSP with
  `'unsafe-inline'` for it, eliminating the subresource-fetch
  failure class entirely. Dynamic chunks (`./web-*.js`) still load
  over HTTP and also resolve at the root via a fallback in asset
  loading (`assets/echo_studio/assets/`).
- Both Echo screens inject a document-start error collector
  (`UserScript` AT_DOCUMENT_START, supported on Windows in this
  plugin version) capturing page errors, unhandled rejections and
  console.error into `window.__prErrors`. The load probe now
  reports root count, captured errors, the resource inventory
  (name/transfer/status), user agent and secure-context flag into
  the diagnostics banner. If the page still cannot render on the
  device, that banner now contains the exact cause.

## Echo on Windows back in-app: embedded WebView with GPU compositing disabled (decided)

- Supersedes the system-browser decision below: the user requires
  Echo to remain an option inside the app. Evidence from the user's
  screenshot: the page loaded (native window title = page title)
  but never painted inside WebView2 on either surface (embedded
  composition or HWND window), while Android (different device and
  render path) works. The common remaining factor is GPU-accelerated
  compositing failing silently on that machine.
- Windows therefore returns to the embedded `InAppWebView` in both
  Echo screens, served by the loopback server (stable port), using
  the explicit WebView2 environment in a writable user data folder
  with `additionalBrowserArguments: '--disable-gpu'` (a documented
  setting in this plugin version), forcing software rendering.
- The served entry page strips `crossorigin` (same-origin module
  fetch needs no CORS grant) and the bridge shim now only defines
  itself when the native bridge object is absent, so the in-app
  bridge is always preferred; the server bridge endpoint remains
  as an invisible fallback.
- Diagnostics are now visible in-app: console errors, JS/CSS load
  failures and an empty-`#root` probe after load land in a
  persistent selectable banner instead of debug-only logs. If the
  page renders (expected with software rendering) the banner never
  shows; if it ever stays blank again, one screenshot carries the
  exact error instead of another blind round.
- The external-browser launcher (`EchoExternalBrowser`) is deleted;
  the change is Dart/tests only — no new dependencies and no edits
  to the CI-regenerated `windows/` folder — so the build surface is
  unchanged and CI (analyze + test + Windows/APK build) gates it.

## Echo on Windows: system browser + loopback bridge shim; prescription note one line and Arabic on Windows (decided)

- Supersedes the native-window decision below: on the user's machine
  the `InAppBrowser` window showed the page title (the HTML loaded
  from the loopback server) but the Echo app still never rendered
  inside WebView2 — the third WebView2 attempt on that device. Both
  Echo entry points on Windows now open the bundled studio in the
  system default browser (Edge/Chrome via `rundll32`
  `url.dll,FileProtocolHandler`, see `EchoExternalBrowser`) — the
  environment the studio's own BrowserAdapter targets — with the
  copyable loopback URL shown behind it as a fallback.
- The patient bridge survives outside a WebView: the loopback server
  injects a same-origin shim defining
  `window.flutter_inappwebview.callHandler`, which POSTs to
  `/__patient_register_bridge`; the import screen registers its
  handlers there and the patient context rides in the shim, so
  finding/saving a report from the browser still imports into the
  patient file. Bridge POSTs require our own loopback Origin
  (anything else gets 403 and no handler runs). No WebView2
  environment is created on Windows anymore; `EchoWindowBrowser`
  is deleted. Android keeps the embedded WebView unchanged.
- Prescription note: one line like the drug name on every platform
  (`maxLines: 2` removed). On Windows only, the note field converts
  English-layout keystrokes to the Arabic letters on the same keys
  (`convertToArabicKeyboard` in `SuggestionField`, gated to
  Windows) because notes always hold Arabic text; the drug-name
  field keeps the opposite conversion everywhere.

## Prescription details back button; suggestions below the field; English-only record input (decided)

- `PrescriptionDetailsScreen` had no Scaffold/AppBar at all, so there
  was no visible way back (desktop especially). It now has an AppBar
  titled with the prescription number and an explicit back button
  that pops when possible and otherwise goes to the patient file.
- `SuggestionField`'s overlay hangs below its field everywhere
  (follower top edge on the field's bottom edge, downward stack);
  previously it grew upward from the field's top edge by design.
- All eight medical-record fields convert Arabic-(101)-keyboard
  keystrokes to same-key English on the fly (`convertArabicKeyboard`),
  so record input is English whatever the keyboard language, on
  Windows and phone alike. Stored suggestions are inserted verbatim.

## Echo on Windows: native window (InAppBrowser) instead of the embedded WebView (decided)

- Supersedes the embedded-WebView attempts above: the user still saw a
  blank white screen on Windows after the explicit WebView2
  environment. The embedded Windows WebView renders through a WinRT
  composition texture that can fail silently on some machines (known
  plugin defect; upstream fix direction is an HWND controller).
- On Windows both Echo entry points now open the bundled studio in
  an `InAppBrowser` native window (regular HWND controller, same
  explicit environment and loopback server), auto-opened with a
  reopen button behind it; the patient-report JS handlers and the
  patient-context seeding are registered on the window controller.
  Android keeps the embedded WebView untouched.
- The loopback server now prefers a fixed port (53117, ephemeral
  fallback) so the Echo origin — and its IndexedDB archive — is
  stable across launches instead of a fresh origin every time.

## Sheet: review box hidden when empty; sections inset from the left edge (decided)

- The review-after pill now prints only when a review was actually
  entered: `reviewAfterRuns`/`reviewAfterText` return empty for a
  blank value and the PDF guards the pill on non-empty runs (it used
  to print the bare label). The details screen trims before hiding.
- The Medical History, Examinations & Investigations and Treatments
  sections (pills, record rows incl. Labs, treatments box) are wrapped
  in one block with a 20pt extra left inset, so they sit clear of the
  sheet's left edge instead of flush against the 10pt page margin.
  Letterhead, personal/vitals strips, review pill and footer are
  untouched.

## Echo on Windows: explicit WebView2 environment with a writable user data folder (decided)

- Windows Echo screens stayed blank white even after the loopback
  server replaced request interception, because neither screen passed
  a `webViewEnvironment`: the plugin then used WebView2's default
  environment, whose user data folder sits next to the executable and
  cannot be created in a protected install directory (Microsoft
  documents that failure; the plugin leaves a blank surface).
- `EchoWebViewEnvironment` now verifies the WebView2 Runtime, creates
  one shared environment with its user data folder under the app
  support directory (`EBWebView`, via `path_provider`), and both Echo
  screens pass it to `InAppWebView`. Creation failures surface as the
  load-failure message instead of a silent blank page.
- The loopback server answers CORS for its own loopback origin only
  (the bundled module script loads with `crossorigin`), including
  `OPTIONS`; arbitrary origins get no grant. Android is unchanged.

## Audit fixes: vitals in the patient form, keyboard suggestions (decided)

- The patient form (create/edit) carries the four vital numbers directly
  under the personal-information fields, one line each, with no separate
  vitals heading. Values seed from the fresh stored measurement on edit
  and save through the vitals repository: on create when anything was
  entered, on edit only when changed (measurement time is not refreshed
  by unrelated edits). `VitalNumberRow` is shared with the patient-file
  vitals section.
- `SuggestionField` supports keyboard selection: arrows move a visible
  highlight (hover does too), Enter accepts it; handled only while the
  menu is open, attached to the field's FocusNode so it runs before the
  editable text claims the key.

## Labs one line; capital first letters; vitals merged into full data; blank drug lines ignored (decided)

- Labs renders one line tall like ECG (last explicit `maxLines: 3`
  removed from the record form).
- Medical-record and prescription field values always start with a
  capital first letter: `capitalizeFirst` in `SuggestionField` while
  typing (after Arabic-keyboard conversion), normalization at save
  time via `capitalizeFirstLetter` in `arabic_text.dart`, and the
  sheet builders capitalize values too (covers legacy/Echo data).
- The vitals tab is gone: vitals are a section under the personal
  information inside the full-data tab (embedded `_VitalsPanel`),
  with the same values, freshness, and save flow.
- Prescription save ignores blank drug lines and only rejects when no
  drug remains; previously any blank line (e.g. the extra row offered
  for the next drug) blocked saving with "add at least one drug".

## One-line record history fields; suggestion tap on press; English drug names (decided)

- Chief Complaint, PSH, PMH and Examination render one line tall like
  ECG (their explicit `maxLines: 3` removed); Labs stays three lines.
- Suggestion rows select on `onTapDown` with `canRequestFocus: false`:
  on Windows a mouse press used to blur the field, expire the 180ms
  overlay timer, and lose the tap before pointer-up.
- The prescription drug-name field converts Arabic-(101)-keyboard
  keystrokes to the English characters on the same keys on the fly
  (`lib/core/arabic_keyboard.dart`), preserving cursor/selection.
  English text is untouched; no OS keyboard-layout switching.

## Echo on Windows served from a loopback server; settings sliders fixed (decided)

- On Windows the Echo WebViews (standalone + import) load
  `http://127.0.0.1:<port>/index.html` from a tiny in-app `dart:io`
  server over the bundled assets, with request interception and the
  navigation override disabled. flutter_inappwebview 6.2.0-beta.3's
  interception on WebView2 left the Echo screens blank white.
- Android is unchanged: WebViewAssetLoader + virtual-host interceptor.
- Settings sheet: `enableDrag: false` plus an explicit close button,
  LTR-physical placement sliders, and mouse excluded from the sheet's
  scroll drag devices (wheel still scrolls), so mouse drags on Windows
  cannot be stolen by sheet gestures. Touch behavior is unchanged.

## Sheet image size and position controls (decided)

- Settings gains three sliders for the clinic-sheet image: size
  25%–300% of the default 84×72pt box (default 100%) and horizontal /
  vertical position fractions (default 0 = top-left, exactly the
  previous behavior). Values persist device-locally in
  SharedPreferences next to the image bytes and are clamped on save,
  load, and draw.
- The PDF builder takes optional scale/position parameters and draws
  the image through a full-letterhead `Positioned.fill` + `Align`, so
  any size/position combination works; the letterhead text column is
  unchanged underneath and no text ever moves.
- A live preview in Settings mirrors the chosen placement on the
  sheet letterhead.

# DECISIONS.md — سجل القرارات

الصيغة: التاريخ — القرار — السبب

## قرارات مُعتمدة مسبقاً (تُسجَّل كما هي)
- 2026-12-18 — رقم الهاتف غير فريد (عوائل تشترك برقم)، مع تحذير غير مانع عند التكرار — قرار معتمد مسبقاً.
- 2026-12-18 — الأسبوع يبدأ يوم الأحد 00:00 بتوقيت بغداد؛ «المراجِع» = مريض مميَّز لديه سجل طبي واحد على الأقل ضمن الفترة — قرار معتمد مسبقاً.
- 2026-12-18 — مدة الموعد الافتراضية 15 دقيقة؛ نوع المرض وفترة المرض نص حر — قرار معتمد مسبقاً.
- 2026-12-18 — لا Push ولا إشعارات محلية في هذا الإصدار؛ التنبيهات داخل التطبيق فقط — قرار معتمد مسبقاً.
- 2026-12-18 — الوصفة تحتوي مصفوفة JSON (items) ولا يوجد جدول منفصل للأدوية — قرار معتمد مسبقاً.
- 2026-12-18 — التشخيص لا يُطبع على الوصفة افتراضياً — قرار معتمد مسبقاً.

## قرارات هذه الجلسة
- 2026-12-22 — فتح «تقارير الإيكو» من الشريط السفلي/الجانبي بـ `push` فوق الغلاف بدل `go`، وحارس رجوع في شاشة الإيكو يحوّل الرجوع بلا صفحة سابقة إلى الرئيسية/الدخول، وإزالة زر الإيكو العائم من غلاف التطبيق — لأن `go` كان يستبدل مكدّس الصفحات فيخرج زر الرجوع من التطبيق، والزر العائم المكرر كان يغطي زري «إضافة مريض/موعد» داخل الشاشات؛ وجهة الشريط تكفي للوصول.
- 2026-12-22 — قسم «إحصاءات المواعيد» في اللوحة مطوي افتراضيًا: يظهر العنوان فقط، والضغط عليه يوسّع التفاصيل الأربع بالشكل السابق نفسه ويطويها ثانية — لتقليل ازدحام اللوحة مع بقاء الأرقام بضغطة واحدة.
- 2026-12-22 — فراغ الرقم في صفوف العلاجات بالورقة: توسيع عمود الرقم من 22pt إلى 30pt (الدائرة 20pt كما هي) فيزيد الفراغ عن النص 8pt دون تحريك شيء آخر.
- 2026-12-22 — صورة ورقة العيادة اختيارية تُختار من الإعدادات (PNG مفرغة أو JPEG، بحد 2MB، تحقق بترويسة الصيغة لا بالامتداد) وتُحفظ محليًا بايتاتٍ في التفضيلات، وتُطبع في صندوق ثابت 84×72pt أعلى يسار الترويسة بـ `contain` فوق الفراغ الحر بجانب النصوص المتمركزة — تظهر كما هي (شفافة أو عادية) ولا تغطي أي محتوى، وغيابها يبقي الورقة كما كانت.
- 2026-12-22 — ورقة A4: حُذفت الإطارات والخلفيات حول صفوف Medical History وExaminations & Investigations وعناصر المعلومات الشخصية والفعاليات الحيوية، وبقيت العلاجات كلها داخل حاوية واحدة باللون نفسه بدل حاوية لكل علاج — لأن المستخدم طلب تنظيف الورقة دون تغيير أي موضع أو حجم؛ تحققنا بمقارنة مواضع كل نص قبل التعديل وبعده (لم يتحرك نص واحد) وباختبار يقرأ أوامر الرسم في ملف PDF.
- 2026-12-22 — زر «عرض قبل الطباعة» داخل نافذة «نمط الطباعة» يفتح شاشة كاملة تعرض ملف PDF نفسه الذي سيُرسل إلى الطابعة (مع تكبير وتبديل النمط)، وزرّا «أبيض وأسود» و«ألوان» يطبعان مباشرة كالسابق — لأن المعروض يجب أن يطابق المطبوع حرفيًا، وكل نمط يُبنى مرة واحدة ثم يُعاد استخدام بايتاته.
- 2026-12-22 — أيقونة التطبيق رسم عيادة طبيب واحد (مبنى أبيض بلافتة صليب طبي على تدرج فيروزي-أزرق) يُصدَّر إلى أيقونة Android التكيفية ومقاسات PNG وملف `.ico` لويندوز والمثبّت، وتُنصب في البناء بـ `tool/install_app_icon.py` بعد توليد مجلدات المنصات مع خطوة تحقق تفشل إن غابت الأيقونة من APK أو EXE أو المثبّت — لأن `android/` و`windows/` لا تُثبَّتان في git ويُعاد توليدهما كل بناء، فنسخ الأيقونة قبل البناء فقط لا يكفي دون فحص النواتج.
- 2026-12-22 — حقل `Examination` عمود مستقل `medical_records.examination` (migration `0007`، طُبّق على المشروع الحي عبر موصل Arena قبل نشر البناء) — لأنه أول الحقول الخمسة في قسم Examinations & Investigations، وله خانة إدخال وسطر طباعة واقتراحات خاصة به. العمود اختياري، فلا تتأثر السجلات القديمة ولا نسخ التطبيق الأقدم.
- 2026-12-22 — تذييل ورقة A4: العنوان سطر واحد بجانب رقم الهاتف وكلاهما بحجم 12 (كان العنوان سطرين بحجم 7 والهاتف بحجم 8)، وارتفاع كل صف في السجل والعلاجات أقل بنقطة واحدة — حتى تتسع الورقة للصف الخامس مع خمسة علاجات دون تصغير المحتوى.
- 2026-12-22 — ورقة A4: المحتوى ومربع «المراجعة بعد» والتذييل في عمود واحد (`pw.Column`، والمحتوى داخل `Expanded` + `FittedBox`) بدل `Stack` + `Positioned` بمسافات ثابتة — لأن التذييل كبر فغطّى أسفل المربع؛ الآن يأخذ المحتوى ما يتبقى من الارتفاع فلا يتداخل جزء مع آخر ولا يُحذف التذييل.
- 2026-12-20 — **تحديث نطاق Echo Studio بناءً على تصحيح المستخدم**: الحل السابق المستند إلى اختيار ZIP/JSON يدويّاً مرفوض. تُضمّن نسخة المشروع الكامل `D.hassan` (Echo Report Studio v1.0.19+33، commit `d76521b`) كواجهة محلية مُبنية داخل APK وWindows، ويُمرّر Patient Register هوية UUID واسم المريض عند فتح التقرير. البحث في أرشيف Echo المحلي يطابق الاسم المطبّع، لكن الحفظ النهائي يبقى مربوطاً بـUUID المختار وبمراجعة/تأكيد صريح. أضيفت مسودة Conclusion من قيم القياس وشدة الحقول كما يعرّفها مصدر Echo؛ لا تُعد تشخيصاً ولا تُعتمد قبل مراجعة الطبيب. تقارير Echo تنشأ وتُخزّن محلياً على الجهاز في IndexedDB، ولا توجد قاعدة تقارير مرضى في المصدر، لذلك لا تُضمّن سجلات شخصية فعلية في ملفات التثبيت.
- 2026-12-20 — ورقة A4: سطر `Review after` له حيّز ثابت مستقل فوق التذييل، ويُرسم عنوانه الإنكليزي ومدة المراجعة العربية في مقطعين منفصلين لتفادي القص ومشكلة اتجاه النص المختلط؛ بطاقات المعلومات الشخصية تُرتّب بترتيب القراءة العربي (الاسم أولاً من اليمين).
- 2026-12-20 — اقتراحات حقول الوصفة تحفظ القيمة الكاملة لكل حقل في نطاق مستقل: اسم العلاج، ملاحظته، وعبارة «المراجعة بعد»؛ الاقتراح لاحقاً يعيد العبارة الكاملة عند إدخال بادئتها، لا كلمات منفصلة. لا حاجة إلى migration لأن `suggestions.scope` نص حر.
- 2026-12-18 — العمل على الفرع `arena/6653882c-patient-register` بدل `feat/clinic-app` — بيئة العمل تتتبع الجلسة بهذا الفرع ولا تسمح بإنشاء فروع أخرى أو التبديل؛ سيُعاد تسميته أو يُدمج في main لاحقاً بموافقتك.
- 2026-12-18 — تشغيل `supabase/migrations/0001_init.sql` يدوياً عبر SQL Editor في Supabase (أو `psql -f` محلياً) — اسم الملف `0001_init.sql` لا يطابق صيغة الـ timestamp (`YYYYMMDDHHMMSS_name.sql`) التي يتوقعها supabase CLI، فلا يلتقطه `supabase db push` تلقائياً؛ موضحاً في README.
- 2026-12-18 — `supabase/tests/bootstrap_local.sql` يمنح `authenticated` كل الصلاحيات عبر `alter default privileges` (ثم يلغي المigration DELETE/TRUNCATE) — Supabase يمنح هذه الصلاحيات افتراضياً وهي غير متوفرة على Postgres عادي؛ الملف للتشغيل المحلي فقط ولا يُشغَّل على Supabase.
- 2026-12-18 — `rls_check.sql` يبدأ بـ `TRUNCATE` مؤقت للمجداول الأربع داخل المعاملة (يستعاد كل شيء بـ `ROLLBACK`) — لضمان دقة الأرقام المتوقعة في الاختبار بغض النظر عن وجود بيانات seed.
- 2026-12-18 — اختبارات المرحلة الأولى شُغّلت فعلياً على PostgreSQL 16.2 محلي (حزمة `pgserver` عبر pip + امتدادات `pg_trgm` و`btree_gist` مبنية من مصدر PostgreSQL REL_16_2 على GitHub، لعدم توفر docker أو supabase CLI في البيئة) — لا توجد طريقة أخرى لتشغيل الملفات فعلياً هنا.
- 2026-12-18 — مشروع Flutter أُنشئ يدوياً (pubspec وبنية lib/test) بدل `flutter create` لأن Flutter SDK غير متوفر في البيئة؛ ملفات المنصات تُستكمل لاحقاً بـ `flutter create --platforms=...` عند أول بناء — موضحاً في README.
- 2026-12-18 — `intl: any` في pubspec — حزمة flutter_localizations تثبّت إصدار intl بدقّة مع كل Flutter stable، وأي قيد آخر قد يفشل في `pub get`؛ باقي الحزم مقيّدة بإصداراتها (caret).
- 2026-12-18 — ملفات Cairo الخطية (Regular/Bold) وُضعت في `assets/google_fonts/` وحدها وسُجِّلت من نفس المسار في قسم `fonts` بـ pubspec — مسار `assets/google_fonts/` إلزامي لحزمة google_fonts، ونسخة واحدة تكفي للتطبيق والـ PDF؛ لذلك لم يُنشأ `assets/fonts/`.
- 2026-12-18 — ملفات Cairo الثابتة وُلِّدت من الخط الرسمي المتغيّر `Cairo[slnt,wght].ttf` (مستودع google/fonts) عبر fontTools بوزنين 400 و700 — لا توجد نسخ ثابتة رسمية في المستودع، والخط أُسند بـ OFL.
- 2026-12-18 — google_fonts تُستخدم للعناوين بأوزان 400/700 المضمَّنة فقط، وبقية النصوص عبر `fontFamily: 'Cairo'` من قسم `fonts` — يمنع طلب أوزان غير مضمَّنة مع `allowRuntimeFetching = false`.
- 2026-12-18 — عرض أرقام منتقي التاريخ والوقت لم يُختبر في التشغيل (لا Flutter محلياً)؛ البند مفتوح حسب القسم 2 وسيُتحقَّق منه عند أول تشغيل حقيقي، وإن أظهر أرقاماً هندية فسيُطبَّق حلاً (Locale بديل أو localizations مخصص) ويُسجَّل هنا.
- 2026-12-18 — قيود إصدارات pub وُسِّعت (google_fonts/timezone/pdf/printing وسقف SDK `<5.0.0`) بعد فشل `flutter pub get` في CI — لا يمكن التحقق من أحدث الإصدارات محلياً (pub.dev غير متاح في البيئة)، والتوسيع لا يغيّر السلوك ويُترك للمحلّل في CI.
- 2026-12-18 — الهجرة من `package:flutter/material.dart` إلى `package:material_ui/material_ui.dart` (و`cupertino_ui` لمنتقي الكوبيونتو) — في Flutter stable الحالي (بعد 3.47) أصبح استيراد material مسبباً تحذير info، و`flutter analyze` يفشل عليها؛ الأسماء والـ API نفسها (المشتقات من `pub.dev` لأنهما غير موجودتين في SDK كما أثبتت خطوة الاستكشاف في CI).
- 2026-12-18 — بانر «لديك N مراجعين اليوم»: N = عدد مواعيد اليوم غير المؤكَّدة (من scheduled/confirmed)، ويختفي البانر عند تأكيد الجميع وتبقى القائمة ظاهرة — تفسير للنص «(عدد المواعيد غير المؤكَّد تذكيرها)» في القسم8.
- 2026-12-18 — قائمة المرضى: بحث بتأخير 400 مللي ثانية، ترقيم offset بصفحات 20، زر «إظهار المعطّلين»، والتعطيل/التفعيل بدل الحذف (الحذف مقيّد في القاعدة) — ترجمة عملية ل«بحث وتعطيل» في القسم 8.
- 2026-12-18 — عرض المواعيد يومي بتنقّل يومي (سهمان + زر «اليوم») بدل شبكة أسبوعية؛ الأسبوع يبدأ الأحد في `dashboard_stats` فقط كما في القسم 2 — العرض اليومي أوضح لمواعيد عيادة واحدة.
- 2026-12-18 — مدة الموعد حقل رقمي 1–720 دقيقة (افتراضي 15) في نموذج الحجز؛ الفحص مزدوج: عميلي للوقت الماضي قبل الإرسال، وقاعدة البيانات للتعارض (23P01) والماضي (P0001) وانتقالات الحالة — كلاهما يظهر بالعربية عبر `mapErrorToArabic`.
- 2026-12-18 — طباعة الوصفة عبر `Printing.layoutPdf` (نافذة طباعة/مشاركة النظام) وليس PdfPreview مضمّناً؛ اسم الملف ASCII `prescription-N.pdf`؛ التشخيص غير مطبوع حسب القرار المعتمد — **لم يُختبر فعلياً** في هذه البيئة (لا Flutter محلياً)، والاختبارات تغطي منطق العناوين والأرقام فقط.
- 2026-12-18 — اختبارات الواجهات (الدخول، قائمة المرضى، ملف المريض، اللوحة) تُحقن Fakes عبر `ProviderScope` overrides دون Supabase أو شبكة؛ محاكي المواعيد يكرّر حماية قاعدة البيانات (الماضي/التعارض/انتقالات الحالة) برسائل مطابقة لضمان التوافق.
- 2026-12-18 — `clinicHeading` يتجاوز google_fonts تلقائياً عندما يوجد متغيّر البيئة `FLUTTER_TEST` (يستبدل بـ TextStyle بخط Cairo مباشرة) — تسجيل الخط عبر google_fonts يرسل رسالة SystemFonts عبر platform channel قد تصل بعد إغلاق شجرة الاختبار فتفشل الجولة برسالة «An animation is still running even after the widget tree was disposed»؛ سلوك الإنتاج لم يتغير.
- 2026-12-19 — مشروع Supabase سحابي أُنشئ عبر موصل Arena باسم `patient-register` (ref `kkjhzjamjrzfxzzkwzht`، منطقة `eu-central-1`، خطة free، منظمة techtouch) ونُفِّذ عليه `0001_init.sql` كـ migration واحدة (`init_clinic_schema`) مع اختبار دخان ناجح: الجداول الأربع مفعولة RLS، و`anon` بلا صلاحيات قراءة أو حذف، و`dashboard_stats` تعمل، وامتدادا `btree_gist`/`pg_trgm` مثبّتان — هذا بديل لتشغيل SQL يدوياً عبر SQL Editor عند توفر الموصل؛ مفاتيح `env.json` محلية فقط (غير متعقبة) بنمط المفتاح القابل للنشر `sb_publishable_`.
- 2026-12-19 — بناء APK و ويندوز10/11 عبر GitHub Actions (build.yml): مجلدات المنصات تُولَّد داخل الـ runner بـ `flutter create --org com.clinic` (applicationId `com.clinic.clinic_app` مؤقت) ولا تُثبَّت في git؛ قيم الاتصال تُكتب في `env.json` وقت البناء فقط، والمفتاح المستخدم هو المفتاح القابل للنشر (publishable — يُشحن داخل التطبيق أصلاً) لأن صلاحية Secrets غير متاحة للـ token الحالي (403) مع بقاء `service_role` محظوراً تماماً؛ توقيع APK بمفتاح debug الافتراضي (تنصيب مباشر، لا Play Store).
- 2026-12-19 — سبب فشل تسجيل الدخول في نسخة الـ release: قالب Flutter يضع إذن `INTERNET` في `src/debug/AndroidManifest.xml` فقط وملف `main` بدونه → نسخة الrelease ممنوعة من الشبكة وكل خطأها يظهر كـ«البريد أو كلمة المرور غير صحيحة» (الحساب في Supabase كان سليماً: البريد مؤكد والكلمة مطابقة والخدمات ACTIVE_HEALTHY). الإصلاح: حقن الإذن في manifest داخل build.yml بعد `flutter create` (يُوثَّق للبناء المحلي في README) + تحسين `mapErrorToArabic`: أخطاء الشبكة → errNoInternet، و`Invalid login credentials` فقط → errInvalidCredentials، وغيرها → errUnexpected (رسائل §9 فقط، بدون كشف نص خام) + إصلاح site_url من `myapp://callback` إلى رابط المشروع (روابط استعادة كلمة المرور السابقة كانت تودي إلى localhost:3000 الافتراضي).
- 2026-12-19 — وضع العمل بدون نت (نطاق موسّع بموافقة المستخدم): حفظ محلي + طابور مزامنة FIFO يُرفع تلقائياً عند عودة الاتصال. القرارات: (1) التخزين `shared_preferences` (موجود أصلاً عبر supabase_flutter، يعمل أندرويد+ويندوز، بدون حزم أصلية جديدة؛ حجم العيادة صغير)؛ (2) معرّفات الصفوف المنشأة بلا نت تُولَّد في العميل (UUID v4) ويُحترم `assignedId` عند الإدراج للحفاظ على الربط؛ (3) كتابة = تطبيق متفائل + طابور + محاولة فورية، وضغط الطابور بالترتيب (مريض قبل مواعيده)؛ فشل شبكة يبقي العملية في الطابور، وفشل منطقى (مثل تعارض موعد) يسجل رسالة عربية من القائمة §9 ويوقف الدفعة؛ (4) حراس القاعدة تُحاكى محلياً بالرموز نفسها (P0001 appointment_in_past، 23P01 تداخل الفترات [start,end) بين scheduled/confirmed) وتبقى القاعدة هي الفيصل عند المزامنة؛ (5) القراءة بلا نت تعود لآخر نسخة محفوظة مع شريط «وضع عدم الاتصال»؛ التفاصيل غير المحفوظة وأرقام اللوحة غير المحفوظة لا تُختلق (خطأ/إعادة محاولة)؛ (6) المزامنة تعمل والتطبيق مفتوح (مؤقت 30 ثانية + زر «مزامنة الآن») — لا خدمة خلفية ولا إشعارات محلية (خارج النطاق)؛ (7) تسجيل الدخول يتطلب النت دائماً، والجلسة المحفوظة تسمح بالعمل بلا نت حتى انتهاء صلاحية الرمز؛ (8) الوصفات/السجلات قراءة فقط في التطبيق الحالي (لا كتابة للمزامنة)؛ (9) البيانات المدخلة بلا نت لا تُرفع من عدة أجهزة بتعارض الترقيم rx_number — الترقيم الفريد يُحسم بقاعدة البيانات (قيود) وتُعرض رسالة الخطأ عند فشل المزامنة.
- 2026-12-19 — توسعة نطاق بموافقة المستخدم («أضف إمكانية»): (1) إدخال/تعديل/حذف السجلات الطبية ونماذج إدخال للوصفات — الوصفة مرتبطة بسجل طبي واحد (قيود UNIQUE في القاعدة) وترقيم `rx_number` تلقائي لكل مريض عبر trigger تُعاد قيمته بعد الإدراج؛ (2) حذف المريض فعلياً (كان التعطيل فقط) مع حماية القاعدة للبيانات المرتبطة (FK restrict → رسالة errHasRelatedData)؛ السجلات الطبية قابلة للحذف (الوصفات لا حذف لها)؛ (3) الإحصاءات: عدد/نسبة الملغاة والغائبين تحت أرقام الزائرين بنوافذ «شهر/سنة» وقابلة للنقر لفتح قائمة الأسماء؛ (4) الإغلاق التلقائي no_show: بعد انتهاء يوم الموعد بالكامل (منتصف ليل بغداد لليوم التالي) تتحول مواعيد أمس scheduled/confirmed إلى no_show بتحديث واحد، ويُستدعى عند فتح اللوحة/قائمة المواعيد مع إزالة التذكيرات المرتبطة؛ (5) عمر المريض يُدخل رقماً مباشراً بدون منقي تاريخ ميلاد، ويُخزَّن 1 يناير من سنة الميلاد (تقريبي مقصود) ويُعرض العمر عبر yearsBetween؛ (6) زر الإعدادات أعلى الشاشة بجانب تسجيل الخروج: وضع فاتح/داكن/النظام وواجهة عربية/إنجليزية؛ (7) الترجمة ثنائية في `core/strings.dart` (العربية الافتراضي) — ورق A5 يبقى عربياً RTL ثابتاً حسب المواصفات.
- 2026-12-19 — تغييرات قاعدة البيانات للتوسعة (migration `0002_deletes_status_stats` نُفِّذ على مشروع Supabase السحابي): سماح DELETE على patients/medical_records للـ authenticated، توسيع trigger مزامنة تواريخ الزيارة ليشمل DELETE، ودالة `appointment_status_stats(from,to)` للنِسب — الوصفات والمواعيد تبقى بلا حذف.
- 2026-12-19 — ورقة الطباعة أصبحت **A4 للاستشارة** بدل A5 (بتعريف المستخدم): ترويسة العيادة (عيادة الدكتور / حسن علي عجيل بجيوري / سطور الاختصاص / FIBMS، CABM‑MBCH.B) في الأعلى، ثم سطر واحد للمعلومات الشخصية (الاسم/العمر/الهاتف/العنوان) مضمون عدم تكسيره لسطر واحد (FittedBox)، ثم سطر واحد للعلامات الحيوية من اليسار لليمين (`BP: 120/70 mmHg   PR: 60 bpm   SpO₂: 95%   Temperature: 36°C`)، ثم حقول السجل (PMH / P&H / Chief Complaint / Investigation: ECG / Echo / Cath report / Lab tests)، ثم العلاجات سطرًا سطرًا (`1- اسم العلاج   الملاحظة`)، ثم «المراجعة بعد»، وأخيرًا بخط كوفي «مع تمنياتنا لكم بالصحة والعافية». أسماء الحقول والأرقام وثابتة كما هي بالإنكليزية (تعريف المستخدم)، والورقة تبقى عربية RTL. خط Noto Kufi Arabic (OFLOFL، وزن 500) أُخذ من google/fonts ووُلّدت له نسخة ثابتة بـ fontTools وحُزمت مع Cairo.
- 2026-12-19 — المعلومات الشخصية للمرضى تضم فقط: الاسم (إجباري)، العمر، رقم الهاتف (إجباري)، العنوان. أعمدة العيادة القديمة (الجنس/التشخيص/نوع المرض/...) تبقى في القاعدة وتُحفظ كما هي عند تعديل مريض قديم، لكنها لم تعد تُعرض ولا تُحرَّر.
- 2026-12-19 — الفعاليات الحيوية: صف واحد لكل مريض في `patient_vitals` (bp_sys/bp_dia/pr/spo2/temperature + measured_at)، تُدخل كأرقام فقط، وصالحة **24 ساعة** ثم تُقرأ كأصفار عند العرض والطباعة (التصفير في التطبيق عند القراءة — لا مهمة خلفية). الجدول يُحذف مع المريض (cascade) حتى لا يمنع حذفه.
- 2026-12-19 — التنبؤ (autocomplete): جدول `suggestions` (scope + value + عدد الاستخدام) لكل مستطيل بمفرده؛ أول استخدام يُحفظ النص الكامل، والاقتراحات تظهر فوق المستطيل متتالية صعودًا مرتبة بالأكثر استخدامًا؛ حقل «المراجعة بعد» ينبّه بالكلمات المستخدمة. تسجيل القيم best-effort (لا يعطّل حفظ السجل/الوصفة) ويُزامن كبقية الكتابات دون اتصال.
- 2026-12-19 — علاجات الوصفة: كل علاج سطر واحد `{drug_name, note}` داخل نفس عمود `items` JSONB (مفتاح `drug_name` مطلوب من قاعدة البيانات)، والقديم (dose/frequency/duration) يُعرض عبر `displayNote` للتوافق. «المراجعة بعد» عمود جديد `prescriptions.review_after` (migration 0004).
- 2026-12-19 — **تحديث/توضيح لقرار عدم الاتصال (3)** بعد عطل مُلاحَظ (بانر «عمليات بانتظار المزامنة: 7» عالق مع خطأ «لا يمكن الحذف لوجود بيانات مرتبطة»): الفشل **الشبكي** يبقى كما هو (العملية في الطابور وتتوقف الدفعة — الترتيب الزمني مهم)، أمّا الفشل **المنطقي** (قاعدة العمل ترفض العملية، مثل 23503) فلا يوقف الدفعة بعد الآن: تُعلَّم العملية **blocked** برسالة عربية من القائمة §9 وتستمر المزامنة بما بعدها بالترتيب نفسه. العملية المرفوضة تبقى معلّقة حتى يقرر المستخدم من البانر («تجاهل الفاشلة» = حذف نهائي، «إعادة المحاولة» = إعادة إرسالها)، ولا حذف صامت. وعند الرفض الفوري تُعاد المزامنة: `enqueue` يعيد `OpResult{synced|queued|rejected}` والمزخرف يلفّ التفاؤل (يحذف مفتاح الكاش) ويرمى الخطأ ليعرض النموذج الرسالة المعيارية (لا نص خام). **المبرر**: الترتيب الزمني لا يتطلب تسميم الطابور كله؛ رفض عملية واحدة قرار مستقل عن مصير ما بعدها، والاسترداد حق المستخدم.
- 2026-12-20 — **سياسة الحذف: متتالية منظَّمة (CASCADE) لا منعاً** — بعد فحص الأخطاء (23503 متكررة في لوق القاعدة + 42501 خفي على المواعيد/الوصفات) وتجربة حسم مُلغاة أثبتت أن CASCADE يعمل تحت RLS بدور التطبيق دون منح صلاحيات: migration 0005 تغيّر قواعد حذف `appointments.patient_id`، `medical_records.patient_id`، `prescriptions.patient_id`، `prescriptions.medical_record_id` إلى ON DELETE CASCADE. حذف المريض = حذف كل بياناته (مواعيد/سجلات/وصفات/فعاليات) في معاملة واحدة؛ حذف السجل = حذف وصفاته. **الموعد والوصفة يظلان غير قابلين للحذف بمفردهما** (42501 على مستوى القاعدة — لم تُمنح أي صلاحية DELETE جديدة، أقل امتياز)، ونافذة التأكيد تصرّح بأن الحذف شامل ولا يُرجَع. هذا يُفسّر «حماية القاعدة للبيانات المرتبطة» في قرار الحذف القديم: الحماية = عدم اليُتمام (لا صفوف معلّقة) عبر CASCADE، لا رفض الحذف. أثر مُلاحَظ: عمليات الحذف المرفوضة سابقاً في طابور الأجهزة تنجح عند «إعادة المحاولة» بعد الترقية.
- 2026-12-20 — **صلاحيات كاملة لدور authenticated + سياسات مقيَّدة بالعيادة** (تغيير للقرار المعماري السابق بطلب المستخدم): migration 0006 (`authenticated_full_access`) تمنح SELECT/INSERT/UPDATE/DELETE على الجداول الخمسة لدور authenticated، وتمنع anon/public كلياً، وتوحّد سياسات RLS في سياسة `*_all` لكل جدول `TO authenticated USING (true) WITH CHECK (true)` — أي «بيانات المستخدم/عيادته» = بيانات العيادة الواحدة لكل طاقمها (لا ملكية per-user في النموذج: لا عمود created_by، والعيادة طبيب واحد يتقاسم طاقمها البيانات؛ التملك الفردي مستقبلية تحتاج أعمدة ملكية). CASCADE يبقى كما هو (0005). **الموعد والوصفة أصبحا قابلين للحذف المباشر** (ينسخ قرار «المواعيد والوصفات غير قابلة للحذف» — أُلغي بنص المستخدم 2026-12-20): واجهة `delete` في الواجهتين + زر حذف بتأكيد في شاشتي التفاصيل + عمليتا `appointment_delete`/`prescription_delete` في طابور المزامنة بلا حظر محلي. التحقق: تجربة ROLLBACK بدور authenticated أثبتت حذف الموعد/الوصفة مباشرة (rows=1) وحذف السجل/المريض مع تنظيف التابعين.
- 2026-12-20 — **تصميم ورقة الطباعة الجديد (صورة المستخدم المرجعية)**: ترويسة بتدرج أزرق مع شارة «عيادة الدكتور» واسم الطبيب بخط عريض كبير وسطرَي الاختصاص وشارة الشهادات (LTR)، ثم أربع بطاقات للمعلومات الشخصية (الاسم/العمر/الهاتف/العنوان، كل بطاقة سطر واحد مضمون عدم التكسير)، ثم أربع بطاقات للفعاليات الحيوية (BP/PR/SpO₂/Temperature نصوصها LTR)، ثم شارة «التاريخ المرضي» (PMH/P&H)، ثم شارة «الفحوصات والاستقصاءات» (Chief Complaint + Investigation: ECG/Echo/Cath report/Lab tests)، ثم شارة «العلاجات» بدوائر مرقّمة والنص بالوسط (`اسم العلاج — الملاحظة`)، ثم «المراجعة بعد …» **بالوسط** في شارة، وأخيراً شريط كوفي «مع تمنياتنا لكم بالصحة والعافية». الخط: النص **12** والعناوين أكبر وسميك (Cairo Bold)، والتسلسل مطابق لملف المريض والصورة. المريض التجريبي (أحمد محمد علي …) مُدخل في القاعدة ومدوَّن في DEMO_DATA.md مع اختبارات تغطي كل قيمته.
- 2026-12-20 — **قابلية تعديل كل المُدخلات (طلب المستخدم)**: الوصفة قابلة للتعديل (الأدوية + «المراجعة بعد») عبر نموذج جديد `prescription_update` في طابور المزامنة؛ وصلة السجل ورقم الوصفة يظلان كما هما (رقم الوصفة تُعيّنه قاعدة البيانات عند الإدراج فقط)، ونص ملاحظات الوصفة يُحفظ كما هو لأن نموذج الإدخال لا يحرره. الموعد قابل للتعديل (الوقت + المدة + الملاحظات) عبر `appointment_update`؛ **يُمنع تعديل موعد قديم أو منتهٍ** (النموذج يرفض الأوقات الماضية، والزر يختفي للمواعيد المنتهية)، وفحص التعارض يستثني الموعد نفسه، والتحقق من الماضي يسري على التعديل كما على الإنشاء. حالة الموعد لا تُغيَّر من التعديل (تبقى عبر «تغيير الحالة»).
- 2026-12-20 — **ترتيب الأقسام**: تبويبات ملف المريض (وورقة الطباعة بنفس الترتيب): البيانات الشخصية، المواعيد، السجلات، الفعاليات الحيوية، **الوصفات أخيراً** (بدل موقعها الثاني بطلب المستخدم).
- 2026-12-20 — **إصلاح قصّ ورقة A4**: جداول الورقة تُبنى بـ `pw.Table` (لا Row/Expanded) لمنع القص الأفقي، والتذييل «مع تمنياتنا لكم بالصحة والعافية» مثبَّت أسفل الورقة (Stack + Positioned) فلا يُحذف بتضخم ارتفاع سطور Cairo؛ شارة الاختصاصات (FIBMS, CABM, MBCH.B) بحروف ASCII مع خط Helvetica لأن محرك PDF يفتقد علامات الترقيم غير ASCII في Cairo (كانت تظهر مربعات).
- 2026-12-20 — **تنظيم واجهات ويندوز (سطح المكتب) بلا فصل في الكود**: الكود واحد للمنصتين، و«التنظيم» يُحصَّل بانضباط العرض: `core/layout.dart` (CenteredContent + kListMaxWidth 960 / kDetailMaxWidth 720 / kWideMaxWidth 1120 + statsColumns) — صدفة `ClinicShell` تُركِّز كل الشاشات بعرض أقصى 1120، وشاشتا التفاصيل 720، وشبكة إحصاءات اللوحة 4 أعمدة على سطح المكتب (3 على المحمول المتوسط، 2 على الجوال). النافذة: عنوان «Doctor Clinic App» وحجم 1280×800 عبر تهيئة ملفات القالب في CI (لا مجلدات منصات في git).
- 2026-12-20 — **مُثبِّت ويندوز Setup.exe** (Inno Setup 6 المضمَّن في الـ runner) عبر `packaging/windows_setup.iss`: تثبيت per-user بلا صلاحيات مدير + اختصارات سطح المكتب/قائمة ابدأ + تشغيل بعد التثبيت، ويُرفع كأثر `clinic_app-windows-setup` إلى جانب الحزمة المحمولة `clinic_app-windows-x64` — أي أن نسخة ويندوز الآن مساوية للـ APK في القابلية للتثبيت (كانت مجلداً مضغوطاً فقط). مطابقة المنصتين موثقة في WINDOWS_PARITY.md.
- 2026-12-20 — **إصلاح «خلل اللغة العربية» في الورقة (صورة المستخدم 09:37)**: محرك pdf يعكس ترتيب الحروف داخل النصوص المختلطة (لاتيني+عربي في `pw.Text` واحد) — كل علاج «اسم — ملاحظة» كان يُرسم بملاحظة عربية معكوسة. الحل: تقسيم سطر العلاج إلى **أجزاء أحادية الاتجاه** (`treatmentRuns` — اسم/شرطة/ملاحظة، كل جزء `pw.Text` مغلّف باتجاهه) داخل صف RTL (الاسم يميناً). كذلك قيم صفوف السجلات الطبية العربية تُرسم RTL (`isArabicText`)، وبطاقات المعلومات الشخصية تحوي نصها داخل `FittedBox.scaleDown` (رقم الهاتف `07700000000` كان يُقصّ لطوله في بطاقة ضيقة — التعليق في clinic_sheet_lines كان يَعِد بالتصغير لكن الكود لم يكن يفعله). شارة «المراجعة بعد» أُعيد بناؤها بنفس بنية الشارات المُثبتة + مسافة حارسة بعد الأخير (حيل ضد إسقاط آخر ابن في العمود). قيم السجلات المختلطة لغةً داخل جملة واحدة تبقى حالة حدّية موثقة.

- 2026-12-20 — **تنسيق الطباعة حسب طلب المستخدم**: عناوين أقسام ورقة A4 (`Medical History`, `Examinations & Investigations`, `Treatments`) بالإنكليزية ومحاذاة يساراً؛ كل علاج يبدأ من اليسار مع الجزء الإنكليزي أولاً ثم العربي على السطر نفسه؛ `Review after: <المدة المدخلة>` يطبع تحت العلاجات وقبل التذييل، مع الإبقاء على مدة المستخدم كما هي. حقل `review_after` موجود ومحفوظ في مسار الوصفة؛ التعديل هنا تنسيقي/عرضي واختباراته تغطي النص وترتيب اللغات.
- 2026-12-22 — **التوقيع الرسمي لAPK التطبيق الرئيسي (الجولة 6)**: وظيفة Android في `build.yml` تقرأ الأسرار الأربعة (`KEYSTORE_BASE64` + كلمتا مرور المخزن والمفتاح + الاسم المستعار) وتعمل بالتوقيع الرسمي فقط عند اكتمالها: فك الـ base64 (بتجاهل الفراغات) إلى `android/app/upload-keystore.jks` داخل الـ runner، تحقق بـ `keytool` من الاسم المستعار ورفض شهادة Android Debug وحفظ بصمة SHA-256، ثم ترقيم ملف Gradle المولَّد عبر `tool/configure_android_signing.py` (idempotent، Kotlin DSL وGroovy، يفشل بصوت عالٍ بدل توقيع خاطئ صامت)، وبعد البناء تحقق بـ `apksigner` من مطابقة بصمة الموقّع للبصمة المحفوظة، وحذف ملف التوقيع دائمًا. عند غياب أي سر يبقى السلوك السابق (توقيع قالب debug) مع تحذير — حتى لا تنكسر البنايات القائمة. لا يُحفظ أي keystore أو قيمة سر في git أبدًا؛ وتوكن Arena الحالي بلا صلاحية Secrets (403)، فتُضبط القيم من مالك المستودع في Settings → Secrets → Actions، ويُنصح بتدوير كلمات المرور التي شُاركت في المحادثة ثم تحديث الأسرار.
- 2026-12-22 — سكربت `tool/configure_android_signing.py` يُقرأ توقيع الإصدار من متغيرات بيئة Gradle (`KEYSTORE_*`) وقت البناء فقط، ولا يكتب أي سر في ملفات؛ اختُبر محليًا على قالبَي Kotlin DSL وGroovy صناعيين مع تشغيل مزدوج (idempotent) ورفض غياب المتغيرات.
- 2026-12-24 — اعتماد أدوار `admin`/`secondary` ونشرها بعد موافقة المستخدم على `read_allowed` + `in_app_admin` + `both`: طُبّق على الحي migration `0008_account_roles` (الإصدار `20261224185124`) بعد مراجعة الكائنات الإضافية ونجاح اختبار PostgreSQL Local الكامل مع rollback وCASCADE وترiggers الحي. جدول `account_roles` خصوصي بـRLS، والمستخدم الموجود رُقّي إلى admin، وسياسات القراءة/الكتابة وtrigger fail-closed مفعّلة. نُشرت Edge Function `create-secondary-user` بحالة ACTIVE و`verify_jwt=true`؛ service role يبقى سراً خادمياً فقط ولا يدخل التطبيق. أُضيف `clinicapp://reset-password` إلى URI Allow List مع إبقاء Signup معطّلاً وبقية إعدادات Auth كما هي. اختُبرت الدالة محلياً بواجهة Supabase وهمية؛ لم تُجرِ اختبارات Flutter لأن SDK غير متوفر، ولم يُرفع الفرع.
- 2026-12-24 — «حذف خاصية حساب conclusion» (طلب المالك): حُذف زر «Draft conclusion» / «حساب Conclusion» من شريط الإجراءات، وحُذفت معه وحدة `src/core/conclusion.ts` كاملة (`generateConclusionDraft` و`measuredFieldCount`) واختبارها — بقيت ميتة بعد إزالة الزر، وإبقاؤها كان سيكون ترقيعًا. الاستنتاج يكتبه الطبيب وحده، وحارس الاختبار `tests/regressionGuards.test.tsx` يمنع عودة أي صياغة أو دالة تولّد مسودة استنتاج باللغتين.
- 2026-12-24 — شريط تنسيق التقارير والاستنتاجات أصبح جلسة تحرير واحدة يملكها المحرِّر لا الصندوق: `EditableSheet` يحتفظ بحالة `activeBox` (مصدر الحقيقة الوحيد لـ«الشريط مفتوح») ويعرض `NarrativeFormattingBar` واحدًا للصندوقين، والصندوق يبلّغ فقط بأنه يُحرَّر (`session.begin/leave/end/dismiss`). السبب: كان الصندوق يرسم شريطه ويُفكّكه مع كل رجفة تركيز — ومنها الضغط على زر من الشريط نفسه — فيختفي الشريط بين كل ضغطة (بلاغ المالك). الضمان الآن بنيوي: لا شيء يحدث أثناء التحرير (كتابة، تحديد، ضغط زر، فقدان تركيز لحظي للنافذة) يغيّر `activeBox`، فلا يُعاد بناء الشريط. أُزيلت كل نوافذ السماح الزمنية والمتغيرات العامة على مستوى الوحدة التي كانت ترقيعًا (`noteBarPress`/`pressedInside`/`PRESS_GRACE_MS`)، وحلّ محلها شرط صريح واحد: `isEditingChrome()` + تأخير واحد مسمّى `BLUR_SETTLE_MS` (120 مللي ثانية) لأن `relatedTarget` غير موثوق في كل المحركات. حُذف `NarrativeBox` و`onHandle` لأن الصندوق صار يخاطب الجلسة مباشرة، وحُذف `headingAnchorBox` و`.sheet-title-anchor` (غير مستعملين)، وأُضيفت قاعدة `.narrative-formatting-bar { display: contents }`.
- 2026-12-24 — كل أسئلة التطبيق («الخروج دون حفظ؟»، «حذف التقرير؟») صارت حوارًا داخل الصفحة (`ConfirmationDialog`)، وأُزيل آخر استدعاء لـ`window.confirm` من `ArchiveView`. السبب: برنامج الوندوز يستضيف WebView2 بلا مفوَّض حوارات، فيُسكَت `window.confirm` بصمت وتعود إجابته «لا» فيبدو الزر ميتًا؛ كما كان الحذف يسأل مرتين (المكتبة ثم التطبيق). `ArchiveView` صار يبلّغ عن الرغبة فقط (`onRequestDelete`) والتطبيق يسأل، والجواب الآمن (إلغاء) هو صاحب التركيز.
- 2026-12-24 — رسائل التنبيه (toast) صارت رمزًا ثابتًا اختياره `: تفصيل` بدل جملة مترجمة وقت الفعل، و`renderToast` يترجمه بلغة الواجهة الحالية. السبب: كان المستخدم يرى رمزًا تقنيًا مثل `exportSuccess Downloads/…` لأن الفاصل كان مسافة لا نقطتين، ولكي تتبع الرسائل لغة الواجهة لا اللغة التي كانت مضبوطة لحظة الفعل. إخفاقا النسخ الاحتياطي والاستعادة صارا يمران عبر `failureCode` فلا يظهر السبب التقني على الشاشة (يبقى في الطرفية).
- 2026-12-24 — علامة المضيف التي يقرأها الإيكو اسمها `data-patient-register-platform` بقيمتين `windows`/`android` (لا `data-patient-register-host`). يحقنها `EchoStudioLocalServer` في الصفحة التي يقدّمها على الوندوز، و`EchoStudioAssetInterceptor` في صفحة أندرويد، عبر وحدة Dart نقية `echo_studio_platform_mark.dart` (بلا استيراد Flutter، فتُختبر كتحويل نص). السبب: `platform.kind` وحده لا يميّز الوندوز من المتصفح العادي (كلاهما `browser`)، ووكيل مستخدم WebView قابل للتزييف؛ والعلامة هي الفيصل الوحيد في اختيار تخطيط المحرر.
- 2026-12-24 — اختبار حزمة الإنتاج `tests/bundleLayout.test.tsx` يُقلع الحزمة الحقيقية لكل مضيف. قراران في أدواته: (1) التخزين يُمسح مرة واحدة لكل سيناريو (`beforeEach`) لا عند كل «تحميل صفحة»، لأن سيناريو «الصفحة تُحمَّل مرة أخرى» يحتاج بقاء الإعدادات على الجهاز نفسه؛ (2) Capacitor يسجّل الإضافات مرة واحدة لحظة تقييم الحزمة، فبيئة أندرويد (الجسر + ترويسات الإضافات) تُوضَع قبل أول تقييم للحزمة، وإلا بقيت الطبقة الأصلية صامتة. كما صُحّح جدول النداءات الأصلية في الاختبار (كان مسطّحًا والكود يقرأه متداخلًا) فكان كل نداء أصلي يعود `{}` بصمت — وهذا ما جعل اختبارَي الطباعة والتنزيل على أندرويد يفشلان.
- 2026-12-24 — تصحيح معلومة ذُكِرت للمالك عن فحص التحديث: وحدة الإيكو داخل **برنامج العيادة** لا تفحص التحديث إطلاقًا، ولا يمكن أن تعرض حوارًا يطلب تثبيت APK آخر. ثلاث طبقات مستقلة تمنع ذلك: (1) برنامج العيادة تطبيق Flutter لا Capacitor، وصفحة الإيكو التي يقدّمها `EchoStudioAssetInterceptor` (أندرويد) و`EchoStudioLocalServer` (ويندوز) لا تحقن إلا `window.flutter_inappwebview`؛ فتُنشئ `@capacitor/core` عامَّ `window.Capacitor` بنفسها بمنصة `web` و`isNativePlatform() === false`، فيختار التطبيق `BrowserAdapter` (`platformKind === 'browser'`) ويكون `useAppUpdate.canCheck === false` فلا يعمل الفحص أصلاً؛ (2) ولو استُدعي `checkAndroidUpdate` لعاد من أول سطر (`!Capacitor.isNativePlatform() || Capacitor.getPlatform() !== 'android'`)؛ (3) ومعترض أصول أندرويد يردّ على كل طلب https خارجي بـ403 «Offline Resource Blocked». هذا كله مثبت الآن باختبار مستقل `tests/clinicProgramHost.test.tsx` يُقلع حزمة الإنتاج على صفحة بلا Capacitor أصلاً (ولذا احتاج ملفًا خاصًا: مُقيِّم الحزمة يعمل مرة واحدة لكل ملف اختبار) ويسجّل كل طلب شبكة: صفر طلبات في برنامجَي أندرويد والويندوز. ولأن الاختبار قد يكون صوريًا، أُضيف فيه اختبار رابع يقلب المنصة إلى أندرويد أصلية على **نفس الصفحة** فيثبت أن المسجّل يلتقط طلب `api.github.com` فعلًا — أي أن الصفر ناتج عن المنصة لا عن مسجّل معطَّل. فحص التحديث يخص نسخة Echo Studio المستقلة (APK/Electron) وحدها، وهو مكانه الصحيح.
