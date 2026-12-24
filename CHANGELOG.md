- Echo editor: all controls (back, saved state, send-to-patient, export image, print, archive, settings, new report) now live in one side rail instead of top bars, and the sheet uses the full remaining screen beside it.
- Echo editor sheet now always shows the COMPLETE A4 page fitted between the top bar and the action bar — no pinch zoom and no scrolling under the bars (the bars are solid fixed rows of the workspace, and the former two-finger zoom is removed).
- Echo editor: the duplicate bottom action bar (back / print / export image) is removed — the sticky top bar has all of them — and the sheet now fills the available width between the bars (up to 1200px) instead of shrinking to a height-based cap, scrolling under the sticky bars when needed.
- Windows: Echo now loads its app bundle inlined into the served page (no separate script fetch to fail) with dynamic chunks still served locally, and the diagnostics banner now reports the page's own captured errors and resource list if anything still cannot render.
- Windows: Echo reports are back inside the app (embedded view) with WebView2 GPU compositing disabled — the fix for the blank white screen on machines where GPU rendering fails silently — and any page error now shows in an on-screen diagnostics banner instead of failing invisibly.
- Windows: Echo reports now open in the system browser (Edge/Chrome) instead of the in-app WebView, which stayed blank white on some machines — saving a report from Echo still imports it into the patient file through the local bridge. Prescription notes are one line like drug names, and on Windows they are always Arabic: English keyboard letters convert to the Arabic letters on the same keys as you type.
- Prescription details: a working back button in the app bar returns to the patient file. Suggestions now drop down below their field on every screen. Medical-record fields accept English input only — Arabic keyboard layouts convert to the English letters on the same keys as you type.
- Windows: Echo reports now open in a native window instead of the embedded WebView (whose rendering surface could stay blank white on some machines), and the local Echo server uses a stable port so saved reports persist between launches.
- Sheet: the review-after box now appears only when a review is written (hidden when the field is empty), and the Medical History / Examinations & Investigations / Treatments sections (with Labs) are inset from the sheet's left edge.
- Windows: Echo reports no longer show a blank screen — the WebViews now run in an explicit WebView2 environment with a writable user data folder under the app support directory (previously WebView2 used its default folder next to the executable, which fails in protected install locations), and the local Echo server answers loopback CORS.
- Audit fixes: patient form now includes vital signs under the personal information (one line each, saved with the patient, no separate heading); suggestion menus support arrow keys + Enter.
- Records: Labs is one line tall like ECG. Record and prescription fields (and the printed sheet) always start with a capital letter. Patient file: vitals moved into the full-data tab under personal information (no separate tab). Prescriptions: blank drug lines no longer block saving when one drug is written.
- Records: Chief Complaint, PSH, PMH and Examination are one line tall like ECG. Suggestions: tapping a suggestion with the mouse on Windows now selects it. Prescriptions: drug names typed with an Arabic keyboard layout convert to English automatically on the same keys.
- Windows: Echo reports no longer show a blank screen (local loopback server instead of WebView request interception); Settings sheet-image sliders now drag correctly with the mouse (LTR sliders, no swipe-dismiss, explicit close button).
- Settings: clinic-sheet image gains size (25%–300%) and horizontal/vertical position sliders with a live preview; the PDF letterhead draws the image at the chosen placement (defaults unchanged: 100%, top-left).
# Changelog

## 2026-12-24 — بلا «حساب Conclusion»، وشريط تنسيق ثابت، وأسئلة داخل التطبيق، وسكة الوندوز وحدها
- **حُذفت خاصية «حساب Conclusion» / Draft conclusion** من تقارير الإيكو (الزر، والدالة التي تولّد المسودة، وملفها واختباره). الاستنتاج يكتبه الطبيب وحده، ولا توجد في التطبيق أي صياغة تعرض توليده.
- **شريط أدوات التقرير والاستنتاج لم يعد يختفي**: شريط واحد للصندوقين يبقى كما هو — نفس العنصر — أثناء الكتابة وتحديد النص والضغط المتتالي على «سميك» و«تكبير» و«تصغير»، وينتقل بين التقرير والاستنتاج، ولا يُغلق إلا بزر ✕ أو بترك الصندوقين.
- **أسئلة التطبيق داخل التطبيق**: «توجد تغييرات غير محفوظة. هل تريد الخروج؟» و«هل تريد حذف هذا التقرير نهائياً؟» تُعرضان بحوار داخل الصفحة بدل `window.confirm` الذي كان يُسكَت أحيانًا في الويندوز فيبدو الزر بلا استجابة؛ والحذف لم يعد يسأل مرتين.
- **رسائل التأكيد تُقرأ كجُمل**: بدل رموز مثل `exportSuccess Downloads/…` تظهر «تم التصدير إلى …» و«تم حفظ التقرير» بلغة الواجهة.
- **الورقة بكامل الشاشة والأزرار جانبية في برنامج الويندوز فقط**: السكة الجانبية (رجوع، حالة الحفظ، إرسال إلى ملف المريض، تنزيل صورة، طباعة، الأرشيف، الإعدادات، تقرير جديد) لبرنامج الويندوز ونسخة Electron؛ **أندرويد يبقى كما كان** بشريطه العلوي وشريط إجراءاته الأفقي فوق الورقة، وكذلك المتصفح العادي. العلامة التي يعرف بها الإيكو مضيفه: `data-patient-register-platform="windows"` يحقنها الخادم المحلي، و`="android"` يحقنها معترض أصول أندرويد.
- **وحدة الإيكو داخل برنامج العيادة لا تطلب الإنترنت إطلاقًا**: لا يظهر داخلها أي حوار «يتوفر تحديث جديد» ولا أي طلب لتثبيت ملف APK آخر — فحص التحديث يخص نسخة Echo Studio المستقلة وحدها. صار هذا مثبتًا باختبار يشغّل حزمة الإنتاج على صفحة برنامج العيادة نفسها ويؤكد أن عدد طلبات الشبكة صفر في الويندوز وأندرويد.
- تحقق: `npm run verify` كامل في مصدر الإيكو (فحص أنواع + lint + تنسيق + 444 اختبارًا + بناء)، مع اختبارات جديدة لشريط التنسيق، وحراسة تمنع عودة صياغة «حساب Conclusion»، واختبارات ضد حزمة الإنتاج الحقيقية لكل مضيف.


## 2026-12-22 — توقيع APK الرسمي بالأسرار
- بناء APK أصبح جاهزًا للتوقيع الرسمي بمفتاح الإصدار عند ضبط أسرار `KEYSTORE_*` الأربعة في GitHub: يتحقق البناء من صحة المفتاح والاسم المستعار، ويوقّع به، ثم يثبت أن بصمة الموقّع مطابقة له قبل رفع الـ APK.
- دون ضبط الأسرار يبقى سلوك البناء كما هو (تنصيب مباشر بمفتاح القالب) مع تنبيه واضح في سجل البناء.

## 2026-12-22 — إصلاحات تنقّل وواجهة، ومسافة العلاجات، وصورة الورقة
- «تقارير الإيكو» من الشريط السفلي تُفتح فوق التطبيق فيعمل زر الرجوع (والرجوع النظامي) للعودة إلى الشاشة السابقة بدل الخروج من التطبيق.
- إزالة أيقونة الإيكو العائمة من الغلاف لأنها كانت تغطي زري «إضافة مريض» و«إضافة موعد»؛ الوصول للإيكو من الشريط السفلي/الجانبي كما هو.
- «إحصاءات المواعيد» مطوية افتراضيًا: يظهر العنوان فقط، والضغط عليه يُظهر التفاصيل بنفس شكلها الحالي.
- ورقة A4: فراغ أكبر قليلًا بين رقم العلاج ونصه.
- جديد: صورة اختيارية للورقة تُضاف من الإعدادات (PNG مفرغة أو JPEG) وتظهر أعلى يسار الورقة بحجم ثابت لا يغطي أي محتوى، مع معاينة وإزالة من الإعدادات.

## 2026-12-22 — ورقة أنظف، معاينة قبل الطباعة، وأيقونة العيادة
- ورقة A4: بلا حاويات حول محتوى Medical History وExaminations & Investigations، وبلا إطار أو خلفية للمعلومات الشخصية والفعاليات الحيوية؛ والعلاجات كلها داخل حاوية واحدة بنفس اللون. لم يتغير أي موضع أو حجم نص.
- زر «عرض قبل الطباعة» في نافذة «نمط الطباعة»: يعرض الورقة كاملة مع التكبير وتبديل النمط، وزر الطباعة يرسل الملف المعروض نفسه إلى الطابعة.
- أيقونة احترافية للتطبيق تمثل عيادة طبيب: تظهر على الشاشة الرئيسية في Android وعلى ملف Windows التنفيذي واختصاراته ونافذة المثبّت، ويتحقق البناء من وجودها في النواتج الثلاثة.

## 2026-12-22 — حقل Examination وسطر العنوان في ورقة A4
- إضافة حقل `Examination` أولاً في قسم Examinations & Investigations (قبل ECG): خانة في نموذج السجل باقتراحات خاصة بها، وسطر في الورقة المطبوعة. يبقى محفوظاً عند العمل دون اتصال وعند استيراد تقرير Echo.
- عنوان العيادة في التذييل سطر واحد بجانب رقم الهاتف وبخط أكبر.
- قاعدة البيانات: migration 0007 (عمود `examination` في `medical_records`).

## 2026-12-20 — فتح Echo Studio مستقلاً دون تسجيل دخول
- إضافة أيقونة عائمة في شاشة الدخول وشاشة عدم ضبط الاتصال وداخل العيادة؛ تفتح الاستوديو مباشرة دون حساب أو اتصال.
- نقل مسار `/echo-studio` إلى مسار عام مستقل، مع إبقاء ربط تقارير المرضى مقتصراً على فتح الاستوديو من ملف المريض.
- إلغاء خادم localhost كلياً؛ تُقرأ ملفات APK/Windows المضمّنة مباشرة عبر اعتراض WebView، وتُمنع طلبات HTTP(S) الخارجية من شاشة الاستوديو.

## 2026-12-20 — دمج Echo Report Studio كاملاً داخل Patient Register
- تضمين تطبيق Echo Report Studio الأصلي داخل APK وWindows عبر موارد محلية وWebView offline، مع قسم رئيسي مستقل وربط مباشر من ملف المريض.
- تمرير هوية المريض المختار، البحث في تقارير الاستوديو بالاسم المطبّع، وعرض التقرير المطابق للمراجعة قبل حفظه في السجل المرتبط بـUUID المريض.
- إضافة توليد مسودة Conclusion من القياسات المدخلة وفق مصنّف الشدة والحدود المرجعية في المصدر؛ تبقى قابلة للتحرير وموسومة بأنها تتطلب مراجعة الطبيب.
- حفظ/تحديث الخلاصة في حقل Echo عبر المستودع offline-first مع علامة تمنع التكرار. لا تُضمّن تقارير مرضى فعلية داخل حزم التطبيق.

## 2026-12-20 — إصلاح ظهور المراجعة بعد وترتيب بطاقات المعلومات
- حجز مساحة مستقلة لسطر المراجعة فوق التذييل، مع تصغير عمود المحتوى عند الحاجة حتى لا يُقصّ السطر أو آخر العلاجات.
- فصل العنوان الإنكليزي عن مدة المراجعة العربية إلى مقاطع اتجاهية مستقلة.
- ترتيب بطاقات المعلومات الشخصية من اليمين إلى اليسار ليبدأ الاسم من جهة اليمين.

## 2026-12-20 — إصلاح الاقتراحات وتوسعتها للوصفة
- حقل ملاحظة كل علاج أصبح يقترح النص الكامل المحفوظ، وأصبح لكل من اسم العلاج وملاحظته ومراجعة ما بعد الوصفة قاموس مستقل.
- «المراجعة بعد» تحفظ وتقترح العبارة كاملة بدل تجزئتها إلى كلمات.
- اختيار اقتراح لا يعيد فتح القائمة، ونتائج البحث القديمة لا تتغلب على الأحدث؛ محاذاة الاقتراح تتبع اتجاه الحقل.

## 2026-12-20 — تحسين تنسيق ورقة الاستشارة A4
- إظهار مدة «Review after» المدخلة بوضوح تحت العلاجات وقبل سطر التمنيات.
- عناوين Medical History وExaminations & Investigations وTreatments بالإنكليزية ومحاذاة يسار الورقة.
- ترتيب كل علاج من اليسار: النص الإنكليزي أولاً ثم النص العربي بجانبه في السطر نفسه.

## 2026-12-20 — إصلاح عرض العربية في ورقة الطباعة (العلاجات) + الهاتف + «المراجعة بعد»
- العلاجات «اسم — ملاحظة» تُقسَّم لأجزاء أحادية الاتجاه (لاتيني/عربي) فتُرسم العربية صحيحة بدل الانعكاس؛ الاسم يميناً والملاحظة يساراً.
- رقم الهاتف لم يعد يُقصّ: بطاقات المعلومات الشخصية تحوي نصها (FittedBox) — كل القيم تظهر كاملة.
- شارة «المراجعة بعد» تُرسم بنمط الشارات المُثبتة وتبقى ظاهرة دائماً (القيمة أو الوسم وحده).
- قيم السجلات العربية تُرسم RTL تلقائياً.

## 2026-12-20 — تنظيم واجهات ويندوز + مُثبِّت Setup.exe + تدقيق المطابقة
- تنظيم كامل لواجهات سطح المكتب: محتوى متمركز بعرض أقصى (قوائم 960/تفاصيل 720/لوحة 1120)، شبكة الإحصاءات 4 أعمدة على الشاشات العريضة، عنوان النافذة «Doctor Clinic App» وحجمها 1280×800.
- مُثبِّت ويندوز `clinic_app-windows-setup.exe` (اختصارات + تثبيت بلا صلاحيات مدير) بجانب الحزمة المحمولة — نسخة ويندوز الآن مساوية للـ APK في التثبيت.
- `WINDOWS_PARITY.md`: تدقيق بنداً ببند لمطابقة APK ↔ ويندوز + بنود «لم يُختبر».

## 2026-12-20 — قابلية تعديل الوصفات والمواعيد + إصلاح قصّ ورقة A4
- تعديل الوصفة (الأدوية + «المراجعة بعد») وتعديل الموعد (الوقت/المدة/الملاحظات) مع منع تعديل المواعيد القديمة والمنتهية؛ أزرار «تعديل» في شاشتي التفاصيل.
- ورقة الطباعة: لا قصّ أفقي (جداول `pw.Table`)، علاجات كاملة و«المراجعة بعد» ظاهرة، التذييل مثبَّت أسفل صفحة A4 الواحدة، شارة الاختصاصات بلا مربعات (ASCII + Helvetica).
- تبويب «الوصفات» صار آخر أقسام الملف (وترتيب الورقة = ترتيب الأقسام).

## 2026-12-20 — تصميم ورقة الطباعة الجديد + مريض تجريبي
- الورقة مطابقة لصورة التصميم: ترويسة بتدرج أزرق، بطاقات المعلومات الشخصية والفعاليات الحيوية، أقسام «التاريخ المرضي»/«الفحوصات والاستقصاءات»/«العلاجات» بشارات زرقاء، علاجات مرقّمة بالنص بالوسط، «المراجعة بعد …» بالوسط، شريط كوفي سفلي.
- خط النص 12 والعناوين أكبر وسميك (Cairo Bold).
- مريض تجريبي «أحمد محمد علي» مُدخل في القاعدة + DEMO_DATA.md + اختبارات تغطي كل القيم.

## 2026-12-20 — صلاحيات كاملة لدور authenticated + حذف المواعيد والوصفات (0006)
- migration 0006: GRANT SELECT/INSERT/UPDATE/DELETE لكل الجداول لدور authenticated، ومنع anon، وسياسات RLS موحّدة `*_all` لكل جدول.
- الموعد والوصفة أصبحا قابلين للحذف المباشر (زر حذف بتأكيد في شاشتي التفاصيل) عبر طابور المزامنة بلا حظر محلي.
- CASCADE (0005) يبقى: حذف المريض/السجل ينظّف التابعين تلقائياً.

## 2026-12-20 — الحذف المتتالي للبيانات المرتبطة (0005)
- حذف المريض يحذف كل بياناته (مواعيد/سجلات/وصفات/فعاليات)، وحذف السجل يحذف وصفاته — تلقائياً وفي معاملة واحدة (CASCADE على مستوى القاعدة).
- الموعد والوصفة يظلان غير قابلين للحذف بمفردهما على مستوى القاعدة (بدون أي صلاحيات جديدة).
- نافذتا التأكيد تصرّحان بأن الحذف شامل ونهائي؛ حوار البانر يحدد نوع العمليات المرفوضة («حذف مريض ×2» مثلاً).

## 2026-12-19 — إصلاح عطل طابور المزامنة (عمليات عالقة)
- فشل منطقى واحد (مثل «لا يمكن الحذف لوجود بيانات مرتبطة») لا يعطّل الطابور كله بعد الآن: العملية المرفوضة تُعلَّم وتُتخطى، والمزامنة تستمر بالباقي بالترتيب.
- رفض القاعدة عند الحفظ/الحذف يُظهر الخطأ العربي في النموذج مباشرة ويلفّ التعديل المتفائل (لم يعد الحذف يبدو ناجحاً).
- البانر يعرض «عمليات مرفوضة: N» مع حوار [تجاهل الفاشلة / إعادة المحاولة / إلغاء] لاستردادها.

## 2026-12-19 — توسعة الإدخال والإعدادات
- نماذج إدخال/تعديل/حذف السجلات الطبية، وإدخال الوصفات بترقيم تلقائي لكل مريض (مرتبطة بسجل طبي).
- حذف المريض مع حماية القاعدة للبيانات المرتبطة.
- إحصاءات الملغاة/الغائبين (شهر/سنة) مع قوائم الأسماء، والإغلاق التلقائي «غائب» بعد انتهاء اليوم.
- عمر رقمي مباشر في نموذج المريض (بدون منقي تاريخ ميلاد).
- زر الإعدادات: وضع فاتح/داكن + واجهة عربية/إنجليزية (A5 عربي دائماً).
- كل الإدخالات تعمل داخل وضع العمل بدون نت (طابور مزامنة).
- قاعدة البيانات: migration `0002_deletes_status_stats` (حذف محمي + إحصاءات الحالات).

## 2026-12-18 — وضع العمل بدون نت
- حفظ محلي + طابور مزامنة FIFO + قراءة من الذاكرة المؤقتة + بانر «مزامنة الآن».

## 2026-12-17 — الإصدار الأول (MVP)
- الدخول، المرضى، المواعيد، السجلات والوصفات (قراءة)، التذكيرات، لوحة التحكم، طباعة A5.

## 2026-12-19 — ورقة استشارة A4 + الفعاليات الحيوية + التنبؤ
- طباعة A4 بترويسة العيادة (حسن علي عجيل بجيوري) + معلومات شخصية بسطر واحد + علامات حيوية بسطر واحد LTR + السجل + العلاجات + «المراجعة بعد» + خاتمة كوفية.
- تبويب الفعاليات الحيوية (BP/PR/SpO₂/Temp أرقام فقط) بتخزين 24 ساعة ثم تصفير.
- حقول السجل: PMH / P&H / Chief Complaint / Investigation (ECG/Echo/Cath/Lab) مع تنبؤ لكل مستطيل.
- العلاجات: سطر لكل علاج (اسم + ملاحظة) مع تنبؤ الأسماء، و«المراجعة بعد» بالكلمات.
- معلومات المريض: الاسم (إجباري) + العمر + الهاتف (إجباري) + العنوان فقط.
- قاعدة البيانات: migration 0003 (حقول السجل + patient_vitals + suggestions) و0004 (review_after).
