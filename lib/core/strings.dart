/// Central registry of every Arabic UI string in the app.
/// Code, table/column names and technical comments stay English.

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
