// Central registry of every Arabic UI string in the app.
// Code, table/column names and technical comments stay English.

// App shell
const String appTitle = 'العيادة';
const String navHome = 'الرئيسية';
const String navPatients = 'المرضى';
const String navAppointments = 'المواعيد';
const String logout = 'تسجيل الخروج';

// Connection
const String connectionTitle = 'لم يتم ضبط الاتصال';
const String connectionBody =
    'لم يتم إعداد مفاتيح الاتصال بقاعدة البيانات. أضف القيم في ملف env.json ثم شغّل التطبيق بـ --dart-define-from-file=env.json.';

// Common
const String retry = 'إعادة المحاولة';
const String loading = 'جارٍ التحميل...';
const String emptyList = 'لا توجد بيانات';
const String genericError = 'حدث خطأ غير متوقع. حاول مجدداً';
const String save = 'حفظ';
const String cancel = 'إلغاء';
const String confirm = 'تأكيد';
const String close = 'إغلاق';
const String notRegistered = 'غير مسجّل';

// Login
const String loginTitle = 'تسجيل الدخول';
const String emailLabel = 'البريد الإلكتروني';
const String passwordLabel = 'كلمة المرور';
const String signInAction = 'تسجيل الدخول';
const String showPassword = 'إظهار كلمة المرور';
const String hidePassword = 'إخفاء كلمة المرور';
const String emailRequired = 'أدخل البريد الإلكتروني';
const String passwordRequired = 'أدخل كلمة المرور';

// Tab placeholders (replaced by the real screens in later phases)
const String dashboardTab = 'لوحة التحكم';
const String patientsTab = 'قائمة المرضى';
const String appointmentsTab = 'عرض المواعيد';

// Dashboard (Phase 3)
const String statsTotalPatients = 'إجمالي المرضى';
const String statsWeekPatients = 'مراجعو هذا الأسبوع';
const String statsMonthPatients = 'مراجعو هذا الشهر';
const String statsYearPatients = 'مراجعو هذه السنة';
const String todayAppointmentsTitle = 'مواعيد اليوم';
const String confirmReminder = 'تأكيد التذكير';
const String confirmAllReminders = 'تأكيد الكل';
const String newPatient = 'مريض جديد';
const String bookAppointment = 'حجز موعد';
const String searchPatientsHint = 'بحث بالاسم أو الهاتف';

// Route stubs replaced by the real screens in later phases
const String stubNewPatient = 'شاشة «مريض جديد» — المرحلة 4';
const String stubNewAppointment = 'شاشة «حجز موعد» — المرحلة 5';
const String stubPatientFile = 'ملف المريض — المرحلة 4';
const String stubAppointmentDetails = 'تفاصيل الموعد — المرحلة 5';
const String noAppointmentsToday = 'لا مواعيد اليوم';

/// Banner sentence: «لديك N مراجعين اليوم».
String todayBannerText(int count) => 'لديك $count مراجعين اليوم';

// Patients (Phase 4)
const String showInactive = 'إظهار المعطّلين';
const String activeLabel = 'نشط';
const String inactiveLabel = 'معطّل';
const String newPatientTitle = 'مريض جديد';
const String editPatient = 'تعديل بيانات المريض';
const String fullNameLabel = 'الاسم الكامل';
const String phoneLabel = 'الهاتف';
const String dateOfBirthLabel = 'تاريخ الميلاد';
const String genderLabel = 'الجنس';
const String genderMale = 'ذكر';
const String genderFemale = 'أنثى';
const String addressLabel = 'العنوان';
const String diseaseTypeLabel = 'نوع المرض';
const String diagnosisDateLabel = 'تاريخ التشخيص';
const String illnessDurationLabel = 'فترة المرض';
const String notesLabel = 'الملاحظات';
const String requiredField = 'هذا الحقل مطلوب';
const String fullNameTooShort = 'الاسم الكامل حرفان على الأقل';
const String continueAction = 'متابعة';
const String notFound = 'غير موجود';
const String dash = '—';
const String tabFullData = 'البيانات الكاملة';
const String tabRecords = 'السجلات الطبية';
const String tabPrescriptions = 'الوصفات';
const String firstVisitLabel = 'أول مراجعة';
const String lastVisitLabel = 'آخر مراجعة';
const String noVisits = 'لا توجد مراجعات';
const String enableAction = 'تفعيل';
const String disableAction = 'تعطيل';
const String enableConfirm = 'هل تريد تفعيل هذا المريض؟';
const String disableConfirm = 'هل تريد تعطيل هذا المريض؟';
const String patientStatus = 'الحالة';
const String visitDateLabel = 'تاريخ الزيارة';
const String complaintLabel = 'الشكوى';
const String diagnosisLabel = 'التشخيص';
const String doseLabel = 'الجرعة';
const String frequencyLabel = 'عدد المرات';
const String durationLabel = 'المدة';
const String instructionsLabel = 'التعليمات';

/// Non-blocking duplicate-phone warning (spec section 8).
String duplicatePhoneWarning(String name) => 'هذا الرقم مسجّل للمريض ($name). متابعة؟';

/// «عدد الأدوية: N» for the prescription list subtitle.
String medicationsCount(int count) => 'عدد الأدوية: $count';

// Offline mode (approved scope extension)
const String offlineBanner = 'وضع عدم الاتصال — تُعرض آخر البيانات المحفوظة';
const String syncNowAction = 'مزامنة الآن';
const String syncDone = 'تمت المزامنة';
const String syncStillPending = 'تعذّرت المزامنة — سنتحقق لاحقاً';
const String savedLocallyMessage = 'تم الحفظ محلياً — سيُرفع عند عودة الاتصال';

/// «عمليات بانتظار المزامنة: N» for the offline banner.
String pendingOpsText(int count) => 'عمليات بانتظار المزامنة: $count';

// Appointments (Phase 5)
const String newAppointment = 'حجز موعد';
const String patientLabel = 'المريض';
const String selectPatientHint = 'ابحث بالاسم أو الهاتف لاختيار المريض';
const String patientRequired = 'اختر المريض أولاً';
const String dateAndTimeLabel = 'التاريخ والوقت';
const String pickDateLabel = 'اضغط لاختيار التاريخ';
const String pickTimeLabel = 'اضغط لاختيار الوقت';
const String durationMinutesLabel = 'المدة (دقائق)';
const String durationInvalid = 'أدخل مدة صحيحة بالدقائق (1–720)';
const String dateTimeRequired = 'التاريخ والوقت مطلوبان';
const String noAppointmentsDay = 'لا توجد مواعيد في هذا اليوم';
const String todayAction = 'اليوم';
const String prevDayTooltip = 'اليوم السابق';
const String nextDayTooltip = 'اليوم التالي';
const String statusHeading = 'الحالة';
const String confirmStatusAction = 'تأكيد الموعد';
const String completeAction = 'إكمال';
const String cancelAction = 'إلغاء الموعد';
const String noShowAction = 'غائب';
const String closedAppointment = 'موعد منتهٍ — لا يمكن تعديله';
const String areYouSure = 'هل أنت متأكد؟';
const String addFirstPatient = 'لا يوجد مريض مناسب؟ أضف مريضاً جديداً';
String durationMinutesText(int minutes) => 'المدة: $minutes دقيقة';

const List<String> _weekdayNames = [
  'الاثنين',
  'الثلاثاء',
  'الأربعاء',
  'الخميس',
  'الجمعة',
  'السبت',
  'الأحد',
];

/// Arabic weekday of [day] — pass a Baghdad-local or date-only DateTime.
String weekdayName(DateTime day) => _weekdayNames[day.weekday - 1];

// Prescriptions print (Phase 6)
const String previewA5 = 'معاينة وطباعة A5';

/// Arabic label for an appointment status (DB values are English).
String statusLabel(String status) {
  switch (status) {
    case 'scheduled':
      return 'مجدول';
    case 'confirmed':
      return 'مؤكد';
    case 'completed':
      return 'مكتمل';
    case 'cancelled':
      return 'ملغي';
    case 'no_show':
      return 'لم يحضر';
    default:
      return status;
  }
}

/// Titles for prescription numbers: 1..10 use Arabic ordinal names,
/// anything above uses "الوصفة رقم N" (spec section 3).
String prescriptionTitle(int rxNumber) {
  const names = <String>[
    'الوصفة الأولى',
    'الوصفة الثانية',
    'الوصفة الثالثة',
    'الوصفة الرابعة',
    'الوصفة الخامسة',
    'الوصفة السادسة',
    'الوصفة السابعة',
    'الوصفة الثامنة',
    'الوصفة التاسعة',
    'الوصفة العاشرة',
  ];
  if (rxNumber >= 1 && rxNumber <= names.length) {
    return names[rxNumber - 1];
  }
  return 'الوصفة رقم $rxNumber';
}
