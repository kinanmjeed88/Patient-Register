# تطبيق العيادة الطبية (clinic_app)

تطبيق لإدارة عيادة طبية يركّز على المراجعين (المرضى): إحصائيات، ملفات المرضى، حجز مواعيد هاتفية، سجلات طبية، ووصفات مرقّمة قابلة للطباعة والتصدير بقياس A5.

- العميل: Flutter (Dart) — أندرويد أولاً، مع Windows 10/11 كهدف معلن، والكود غير معتمد على أندرويد وحده.
- الخلفية: Supabase فقط (Postgres + Auth + RLS) دون خادم وسيط.
- الواجهة: عربية RTL بالكامل، Material 3، خط Cairo مضمَّن داخل التطبيق.
- الحالة: المرحلة 1 (قاعدة البيانات) منفَّذة؛ مراحل التطبيق (Flutter) قيد التنفيذ.

## إعداد Supabase (مرة واحدة)

1. أنشئ مشروعاً جديداً في [supabase.com](https://supabase.com).
2. **عطّل التسجيل العام**: Authentication → Sign In / Providers → Email → **Allow new users to sign up = Off**. حسابات الدخول تُنشأ يدوياً من لوحة Supabase (Authentication → Users → Add user)، وكلها بنفس الصلاحيات دون أدوار.
3. افتح **SQL Editor** وأنشئ ملفاً جديداً، ثم الصق محتوى [`supabase/migrations/0001_init.sql`](supabase/migrations/0001_init.sql) كاملاً وشغّله.
   > **ملاحظة مهمة:** اسم الملف `0001_init.sql` لا يطابق صيغة الـ timestamp التي يتوقعها supabase CLI (`YYYYMMDDHHMMSS_name.sql`)، لذلك لا يلتقطه `supabase db push` تلقائياً. اشغّله يدوياً عبر SQL Editor كما هو (سُجّل في DECISIONS.md).
4. (اختياري، للتطوير فقط) اشغّل [`supabase/seed.sql`](supabase/seed.sql) — بيانات تجريبية بهواتف وهمية. **لا يُشغَّل على قاعدة الإنتاج.**
5. تحقق من RLS: اشغّل [`supabase/tests/rls_check.sql`](supabase/tests/rls_check.sql) — يطبع `PASS` لكل فحص، وينتهي بـ `ROLLBACK` فلا يُبقي أي بيانات.

## تشغيل قاعدة البيانات محلياً (بدون Supabase — اختياري)

لتطوير بدون مشروع Supabase على Postgres عادي (15+):

```bash
psql -d your_db -f supabase/tests/bootstrap_local.sql   # ينشئ الأدوار anon/authenticated (لا يُشغَّل على Supabase)
psql -d your_db -f supabase/migrations/0001_init.sql
psql -d your_db -f supabase/tests/rls_check.sql         # اختبار RLS (ينتهي بـ ROLLBACK)
psql -d your_db -f supabase/seed.sql                    # بيانات تجريبية فقط
```

## تشغيل التطبيق

```bash
# 1) أنشئ ملف env.json المحلي (غير مُدرج في git) من النموذج:
cp env.example.json env.json
# ثم ضع فيه SUPABASE_URL و SUPABASE_ANON_KEY الحقيقيين

# 2) شغّل:
flutter pub get
flutter run --dart-define-from-file=env.json
```

- إن كانت قيم env.json فارغة تُعرض شاشة «لم يتم ضبط الاتصال» بدل انهيار التطبيق.
- خط Cairo (Regular وBold) مضمَّن داخل `assets/google_fonts/` ولا يُحمَّل من الإنترنت وقت التشغيل.
- ملفات المنصات (android/windows/web): إن لم تكن موجودة أنشئها بـ
  `flutter create --platforms=android,windows,web --org com.clinic --project-name clinic_app .`
  (اسم الحزمة `clinic_app`، واسم العرض في أندرويد «العيادة»، و applicationId مؤقت:
  `com.clinic.clinic_app`).

## الأمان

- التطبيق يستخدم **anon key** فقط. ممنوع استخدام مفتاح خدمة الدور (service role) في التطبيق أو المستودع أو السجلات.
- RLS مفعّل على كل الجداول: `authenticated` يقرأ ويُضيف ويُعدّل فقط، **ولا يوجد DELETE** إطلاقاً (الإزالة = تعطيل المريض أو إلغاء الموعد).
- التسجيل العام معطّل؛ الحسابات تُنشأ يدوياً.

## روابط سريعة

- قاعدة البيانات: [`supabase/migrations/0001_init.sql`](supabase/migrations/0001_init.sql)
- بيانات الاختبار: [`supabase/tests/`](supabase/tests/)
- سجل القرارات: [`DECISIONS.md`](DECISIONS.md)

## بناء APK ونسخة ويندوز (GitHub Actions)

- مع كل push إلى الفرع تُشغَّل ورکفلو **Build APK + Windows** بجانب CI:
  - **`clinic_app-android-apk`** → ملف `app-release.apk` (applicationId `com.clinic.clinic_app`) نزّله من صفحة الـ Run وثبّته مباشرة على أندرويد.
  - **`clinic_app-windows-x64`** → مجلد `Release` كاملاً (برنامج `clinic_app.exe` + الملفات المرافقة) — انسخه لأي ويندوز 10/11 (x64) وشغّله.
- مجلدات المنصات (`android/` و`windows/`) لا تُثبَّت في git؛ يُولِّدها الـ runner داخل البناء بـ `flutter create` بنفس نسخة Flutter المستخدمة محلياً (`flutter create --platforms=android,windows .`).
- **مهم للبناء المحلي**: بعد `flutter create` أضف سطر `<uses-permission android:name="android.permission.INTERNET"/>` داخل `<manifest>` في `android/app/src/main/AndroidManifest.xml` — قالب Flutter يضع الإذن في ملف debug فقط، وبدونه **تفشل كل محاولات الشبكة في نسخة الـ release** (كان سبب فشل تسجيل الدخول الأول). الورکفلو يضيفه تلقائياً عند البناء السحابي.
- بيانات الاتصال بـ Supabase تُكتب داخل `env.json` وقت البناء فقط؛ المفتاح المستخدم هو المفتاح **القابل للنشر (publishable)** الآمن للشحن داخل التطبيق — يمكن نقله إلى **Settings → Secrets → Actions** لاحقاً بتعديل سطر واحد في `build.yml`.
- **مشاركة البيانات**: التطبيق أندرويد وبرنامج الويندوز يتصلان **بنفس مشروع Supabase ونفس القاعدة** — أي مريض أو موعد أو وصفة تُدخل من جهاز يظهر في الآخر عند تحديث الشاشة (مع احترام RLS والصلاحيات نفسها للجميع).

## وضع العمل بدون نت (Offline)
- التطبيق يحفظ آخر البيانات المعروضة محلياً، وعند انقطاع الشبكة يستمر بالعرض مع شريط «وضع عدم الاتصال» في لوحة التحكم.
- أي إدخال أثناء الانقطاع (مريض/موعد/تأكيد تذكير) **يُحفظ محلياً ويُرفع تلقائياً** عند عودة الاتصال (مؤقت 30 ثانية أو زر «مزامنة الآن») ما دام التطبيق مفتوحاً.
- عند انقطاع النت تُطبَّق حراس المواعيد محلياً بنفس رسائل القاعدة («لا يمكن الحجز في وقت ماضٍ»، «هذا الوقت محجوز مسبقاً»).
- تسجيل الدخول يتطلب اتصالاً بالإنترنت؛ بعد الدخول الأول تبقى الججلسة محفوظة ويمكن العمل بالبيانات المحفوظة حتى انتهاء صلاحية الجلسة.
- «السجلات الطبية» و«الوصفات» قراءة فقط في هذا الإصدار؛ الطباعة/PDF تعمل محلياً لو كانت الوصفة معروضة مسبقاً.
