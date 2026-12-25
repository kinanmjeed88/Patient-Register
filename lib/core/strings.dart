// Central registry of every user-visible string in the app, Arabic + English.
// Code, table/column names and technical comments stay English.
//
// Each name resolves against the active locale at read time (core/settings.dart,
// default Arabic), so call sites keep using the same identifiers.

import 'package:clinic_app/core/offline/offline_store.dart';
import 'package:clinic_app/core/settings.dart';

// App shell
String get appTitle => tr('العيادة', 'Clinic');
String get navHome => tr('الرئيسية', 'Home');
String get navPatients => tr('المرضى', 'Patients');
String get navAppointments => tr('المواعيد', 'Appointments');
String get navEcho => tr('تقارير الإيكو', 'Echo Studio');
String get echoStandaloneAction =>
    tr('استوديو الإيكو دون تسجيل دخول', 'Open Echo Studio without signing in');
String get logout => tr('تسجيل الخروج', 'Sign out');
String get settingsTitle => tr('الإعدادات', 'Settings');

// Connection
String get connectionTitle => tr('لم يتم ضبط الاتصال', 'Connection not configured');
String get connectionBody => tr(
      'لم يتم إعداد مفاتيح الاتصال بقاعدة البيانات. أضف القيم في ملف env.json ثم شغّل التطبيق بـ --dart-define-from-file=env.json.',
      'Database connection keys are missing. Add the values in env.json and run the app with --dart-define-from-file=env.json.',
    );

// Common
String get retry => tr('إعادة المحاولة', 'Retry');
String get loading => tr('جارٍ التحميل...', 'Loading...');
String get emptyList => tr('لا توجد بيانات', 'No data');
String get genericError => tr('حدث خطأ غير متوقع. حاول مجدداً', 'Something went wrong. Please try again');
String get save => tr('حفظ', 'Save');
String get cancel => tr('إلغاء', 'Cancel');
String get confirm => tr('تأكيد', 'Confirm');
String get close => tr('إغلاق', 'Close');
String get back => tr('رجوع', 'Back');
String get sheetPrintStyleTitle => tr('نمط الطباعة', 'Print style');
String get sheetPrintStyleHint => tr('اختر الأبيض والأسود افتراضياً، أو اطبع الورقة بالألوان.', 'Choose black and white by default, or print the sheet in color.');
String get sheetBlackAndWhite => tr('أبيض وأسود', 'Black and white');
String get sheetColorPrint => tr('ألوان', 'Color');
String get sheetPreviewLabel => tr('عرض قبل الطباعة', 'Print preview');
String get printAction => tr('طباعة', 'Print');
String get notRegistered => tr('غير مسجّل', 'Not set');
String get dash => tr('—', '—');

// Login
String get loginTitle => tr('تسجيل الدخول', 'Sign in');
String get emailLabel => tr('البريد الإلكتروني', 'Email');
String get passwordLabel => tr('كلمة المرور', 'Password');
String get signInAction => tr('تسجيل الدخول', 'Sign in');
String get showPassword => tr('إظهار كلمة المرور', 'Show password');
String get hidePassword => tr('إخفاء كلمة المرور', 'Hide password');
String get emailRequired => tr('أدخل البريد الإلكتروني', 'Email is required');
String get passwordRequired => tr('أدخل كلمة المرور', 'Password is required');
String get forgotPasswordAction => tr('نسيت كلمة المرور؟', 'Forgot password?');
String get changePasswordTitle => tr('تغيير كلمة المرور', 'Change password');
String get currentPasswordLabel => tr('كلمة المرور الحالية', 'Current password');
String get newPasswordLabel => tr('كلمة المرور الجديدة', 'New password');
String get confirmPasswordLabel => tr('تأكيد كلمة المرور الجديدة', 'Confirm new password');
String get changePasswordAction => tr('تغيير كلمة المرور', 'Change password');
String get reauthenticationCodeLabel => tr('رمز إعادة التحقق', 'Reauthentication code');
String get sendReauthenticationCodeAction => tr('إرسال رمز جديد', 'Send a new code');
String get resetPasswordTitle => tr('استعادة كلمة المرور', 'Reset password');
String get sendResetLinkAction => tr('إرسال رابط الاستعادة', 'Send reset link');
String get resetPasswordHint => tr(
      'أدخل بريدك الإلكتروني وسنرسل لك رابطاً لتعيين كلمة مرور جديدة.',
      'Enter your email and we will send a link to choose a new password.',
    );
String get accountsTitle => tr('إدارة الحسابات', 'Account management');
String get addSecondaryAccount => tr('إضافة حساب ثانوي', 'Add secondary account');
String get createAccountAction => tr('إنشاء الحساب', 'Create account');
String get secondaryRoleLabel => tr('الدور: حساب ثانوي', 'Role: secondary account');
String get secondaryAccountsListTitle => tr('الحسابات الثانوية', 'Secondary accounts');
String get accountActions => tr('إجراءات الحساب', 'Account actions');
String get noSecondaryAccounts => tr('لا توجد حسابات ثانوية', 'No secondary accounts');
String get deleteSecondaryAccount => tr('حذف الحساب الثانوي', 'Delete secondary account');
String get deleteSecondaryAccountConfirm => tr(
      'هل تريد حذف هذا الحساب الثانوي نهائياً؟ لا يمكن التراجع.',
      'Delete this secondary account permanently? This cannot be undone.',
    );
String get errAccountDeleted => tr('تم حذف الحساب الثانوي', 'Secondary account deleted');
String get secondaryPermissionsHint => tr(
      'يمكن للحساب الثانوي الاطلاع وإضافة المرضى والقياسات الحيوية والمواعيد الجديدة. فعّل الصلاحيات الإضافية المطلوبة فقط.',
      'The secondary account can view data and add new patients, vital measurements and appointments. Enable only the additional permissions required.',
    );
String get secondaryPermissionsTitle => tr(
      'صلاحيات الحساب الثانوي',
      'Secondary account permissions',
    );
String get permissionEditPatient => tr(
      'تعديل المريض',
      'Edit patients',
    );
String get permissionEditPatientHint => tr(
      'يسمح بتعديل بيانات مريض موجود والفعاليات الحيوية المرتبطة به.',
      'Allows editing an existing patient and their vital signs.',
    );
String get permissionDeletePatient => tr(
      'حذف المريض',
      'Delete patients',
    );
String get permissionDeletePatientHint => tr(
      'يسمح بحذف مريض موجود مع بقاء قيود البيانات المرتبطة.',
      'Allows deleting an existing patient, subject to related-data constraints.',
    );
String get permissionManageAppointments => tr(
      'صلاحيات كاملة للمواعيد',
      'Full appointment permissions',
    );
String get permissionManageAppointmentsHint => tr(
      'إنشاء ومتابعة وتعديل وتغيير حالة وحذف المواعيد.',
      'Create, view, edit, change status, delete, and manage appointment reminders.',
    );
String get editAccountPermissions => tr(
      'تعديل صلاحيات الحساب',
      'Edit account permissions',
    );
String get savePermissionsAction => tr(
      'حفظ الصلاحيات',
      'Save permissions',
    );
String get errPermissionsUpdated => tr(
      'تم تحديث صلاحيات الحساب',
      'Account permissions updated',
    );
String get noAdditionalPermissions => tr(
      'لا صلاحيات إضافية',
      'No additional permissions',
    );
String get readOnlyLabel => tr('للاطلاع فقط', 'Read only');
String get recordViewTitle => tr('تفاصيل السجل الطبي', 'Medical record details');
String get passwordRecoveryInvalid => tr(
      'رابط الاستعادة غير صالح أو منتهي. اطلب رابطاً جديداً.',
      'This reset link is invalid or expired. Request a new one.',
    );

// Dashboard
String get dashboardTab => tr('لوحة التحكم', 'Dashboard');
String get patientsTab => tr('قائمة المرضى', 'Patients list');
String get appointmentsTab => tr('عرض المواعيد', 'Appointments');
String get statsTotalPatients => tr('إجمالي المرضى', 'Total patients');
String get statsWeekPatients => tr('مراجعو هذا الأسبوع', 'Visitors this week');
String get statsMonthPatients => tr('مراجعو هذا الشهر', 'Visitors this month');
String get statsYearPatients => tr('مراجعو هذه السنة', 'Visitors this year');
String get todayAppointmentsTitle => tr('مواعيد اليوم', 'Today\'s appointments');
String get confirmReminder => tr('تأكيد التذكير', 'Acknowledge reminder');
String get confirmAllReminders => tr('تأكيد الكل', 'Acknowledge all');
String get newPatient => tr('مريض جديد', 'New patient');
String get bookAppointment => tr('حجز موعد', 'Book appointment');
String get searchPatientsHint => tr('بحث بالاسم أو الهاتف', 'Search by name or phone');
String get noAppointmentsToday => tr('لا مواعيد اليوم', 'No appointments today');

/// Banner sentence: «لديك N مراجعين اليوم» / "N visitors today".
String todayBannerText(int count) =>
    tr('لديك $count مراجعين اليوم', '$count visitors today');

// Patients
String get showInactive => tr('إظهار المعطّلين', 'Show disabled');
String get activeLabel => tr('نشط', 'Active');
String get inactiveLabel => tr('معطّل', 'Disabled');
String get newPatientTitle => tr('مريض جديد', 'New patient');
String get editPatient => tr('تعديل بيانات المريض', 'Edit patient');
String get fullNameLabel => tr('الاسم الكامل', 'Full name');
String get phoneLabel => tr('الهاتف', 'Phone');
String get dateOfBirthLabel => tr('تاريخ الميلاد', 'Date of birth');
String get ageLabel => tr('العمر (بالسنوات)', 'Age (years)');
String get ageInvalid => tr('أدخل عمراً صحيحاً (0–150)', 'Enter a valid age (0–150)');
String get genderLabel => tr('الجنس', 'Gender');
String get genderMale => tr('ذكر', 'Male');
String get genderFemale => tr('أنثى', 'Female');
String get addressLabel => tr('العنوان', 'Address');
String get diseaseTypeLabel => tr('نوع المرض', 'Disease type');
String get diagnosisDateLabel => tr('تاريخ التشخيص', 'Diagnosis date');
String get illnessDurationLabel => tr('فترة المرض', 'Illness duration');
String get notesLabel => tr('الملاحظات', 'Notes');
String get requiredField => tr('هذا الحقل مطلوب', 'This field is required');
String get fullNameTooShort => tr('الاسم الكامل حرفان على الأقل', 'Full name needs at least 2 characters');
String get continueAction => tr('متابعة', 'Continue');
String get notFound => tr('غير موجود', 'Not found');
String get tabFullData => tr('البيانات الكاملة', 'Full data');
String get tabRecords => tr('السجلات الطبية', 'Medical records');
String get tabPrescriptions => tr('الوصفات', 'Prescriptions');
String get firstVisitLabel => tr('أول مراجعة', 'First visit');
String get lastVisitLabel => tr('آخر مراجعة', 'Last visit');
String get noVisits => tr('لا توجد مراجعات', 'No visits');
String get enableAction => tr('تفعيل', 'Enable');
String get disableAction => tr('تعطيل', 'Disable');
String get enableConfirm => tr('هل تريد تفعيل هذا المريض؟', 'Enable this patient?');
String get disableConfirm => tr('هل تريد تعطيل هذا المريض؟', 'Disable this patient?');
String get patientStatus => tr('الحالة', 'Status');
String get deletePatient => tr('حذف المريض', 'Delete patient');
String get deletePatientConfirm => tr(
      'هل تريد حذف هذا المريض نهائياً؟ سيُحذف معه كل بياناته: المواعيد والسجلات الطبية والوصفات والفعاليات الحيوية. لا يمكن التراجع.',
      'Delete this patient permanently? All related data is deleted with them: appointments, medical records, prescriptions, and vitals. This cannot be undone.',
    );

/// Non-blocking duplicate-phone warning (spec section 8).
String duplicatePhoneWarning(String name) => tr(
      'هذا الرقم مسجّل للمريض ($name). متابعة؟',
      'This number belongs to ($name). Continue?',
    );

// Medical records
String get addRecord => tr('إضافة سجل طبي', 'Add medical record');
String get echoImportAction =>
    tr('فتح استوديو الإيكو', 'Open Echo Studio');
String get echoImportTitle =>
    tr('استوديو تقارير الإيكو', 'Echo Report Studio');
String get echoEmbeddedSection =>
    tr('تقرير الإيكو', 'Echo Report');
String get echoChangePatient =>
    tr('تغيير المريض', 'Change patient');
String get echoStudioStartFailure => tr(
      'تعذّر تشغيل استوديو الإيكو المضمّن',
      'Could not start the embedded Echo Studio',
    );
String get echoStudioLoadFailure =>
    tr('تعذّر تحميل تقرير الإيكو', 'Could not load Echo Studio');
String get echoDiagnosticsEmptyRoot => tr(
      'صفحة الإيكو فارغة: لم يُرسم التطبيق بعد التحميل. انسخ هذا النص وأرسله للمطوّر:',
      'Echo page is empty: the app did not render after load. Copy this text and send it to the developer:',
    );
String get echoStudioRequiresNative => tr(
      'استوديو الإيكو المدمج متاح داخل تطبيق Android وWindows.',
      'The embedded Echo Studio is available in the Android and Windows apps.',
    );
String get echoStudyDateLabel => tr('تاريخ الفحص', 'Study date');
String get echoOpenReport => tr('فتح التقرير', 'Open report');
String get echoUpdateImported => tr('تحديث الخلاصة', 'Update conclusion');
String get echoImportUpdatedSuccess =>
    tr('تم تحديث خلاصة الإيكو في السجل الطبي', 'Updated the Echo conclusion in the medical record');
String get patientSearchLabel => tr('ابحث باسم المريض أو الهاتف', 'Search patient by name or phone');
String get echoNoPatientMatches => tr('لا توجد نتائج؛ ابحث عن المريض أولاً.', 'No patients found. Search for a patient first.');
String get echoImportHelp => tr(
      'استوديو Echo Report Studio مضمّن ويعمل دون اتصال. اختر المريض لفتح تقاريره المحفوظة محلياً ومراجعة الخلاصة قبل ربطها بسجله.',
      'Echo Report Studio is bundled and works offline. Choose a patient to open their locally stored reports and review a conclusion before linking it to their record.',
    );
String get echoChooseFile =>
    tr('اختيار ملف التصدير', 'Choose export file');
String get echoNoMatchingName => tr(
      'لا توجد تقارير يطابق اسم مريضها اسم الملف الحالي. لم يُستورد أي شيء.',
      'No report has a patient name matching this patient file. Nothing was imported.',
    );
String get echoNoReports =>
    tr('لا توجد تقارير في الملف المحدد', 'The selected file contains no reports');
String get echoNoConclusion =>
    tr('لا تحتوي هذه التقارير على خلاصة قابلة للاستيراد', 'These reports have no conclusion to import');
String get echoSourcePatient => tr('اسم المريض في التقرير', 'Patient name in report');
String get echoSourceAge => tr('العمر في التقرير', 'Age in report');
String get echoSourceFileNumber => tr('رقم الملف في التقرير', 'File number in report');
String get echoConclusionLabel => tr('الخلاصة', 'Conclusion');
String get echoImportConfirmTitle =>
    tr('تأكيد استيراد الخلاصة', 'Confirm conclusion import');
String get echoTargetPatient =>
    tr('سيُربط السجل بالمريض المحدد', 'The record will be linked to this patient');
String get echoStablePatientId =>
    tr('معرّف المريض الثابت', 'Stable patient ID');
String get echoIdentityNotice => tr(
      'ملف Echo Studio لا يتضمن معرّف المريض الداخلي. الاسم للعثور على التقارير فقط؛ راجع العمر ورقم الملف، وتأكد من هوية المريض قبل الاستيراد.',
      'Echo Studio files do not contain this app’s patient ID. The name only filters reports; verify the age and file number and confirm the patient before importing.',
    );
String get echoImportConfirmAction =>
    tr('تأكيد الاستيراد', 'Confirm import');
String get echoConfirmIdentity =>
    tr('راجعت البيانات وأؤكد أن هذه الخلاصة تخص هذا المريض', 'I verified the details and confirm this conclusion belongs to this patient');
String echoReportCount(int count) =>
    tr('عدد التقارير: $count', 'Reports: $count');
String echoImportSelectedCount(int count) =>
    tr('استيراد $count تقرير', 'Import $count report(s)');
String echoImportSuccess(int count) =>
    tr('تمت إضافة $count خلاصة إلى السجل الطبي', 'Added $count conclusion(s) to the medical record');
String get echoAlreadyImported =>
    tr('مستورد سابقاً', 'Already imported');
String get echoImportDuplicate =>
    tr('تم استيراد هذا التقرير مسبقاً', 'This report has already been imported');
String get echoImportFailure => tr(
      'تعذّر حفظ التقرير. تحقق من حالة المزامنة وحاول مجدداً.',
      'Could not save the report. Check sync status and try again.',
    );
String echoImportFileError(String code) {
  switch (code) {
    case 'empty':
      return tr('الملف فارغ', 'The selected file is empty');
    case 'too_large':
    case 'report_too_large':
      return tr('حجم الملف أكبر من الحد المسموح', 'The file exceeds the allowed size');
    case 'unsupported_file':
      return tr('اختر ملف ZIP أو JSON', 'Choose a ZIP or JSON file');
    case 'not_echo_backup':
      return tr('هذا ليس تصديراً احتياطياً من Echo Report Studio', 'This is not an Echo Report Studio backup');
    case 'unsupported_version':
      return tr('إصدار النسخة الاحتياطية غير مدعوم', 'This backup version is not supported');
    case 'no_matching_name':
      return echoNoMatchingName;
    case 'no_reports':
      return echoNoReports;
    case 'all_already_imported':
      return echoImportDuplicate;
    case 'save_failed':
      return echoImportFailure;
    case 'read_failed':
      return tr('تعذّرت قراءة الملف المحدد', 'Could not read the selected file');
    case 'corrupt_archive':
    case 'invalid_manifest':
    case 'missing_report':
    case 'invalid_report':
    case 'invalid_json':
    case 'duplicate_report_id':
      return tr('الملف تالف أو بياناته غير مكتملة', 'The file is damaged or incomplete');
    default:
      return tr('تعذّرت قراءة الملف المحدد', 'Could not read the selected file');
  }
}
String get recordNewTitle => tr('سجل طبي جديد', 'New medical record');
String get recordEditTitle => tr('تعديل السجل الطبي', 'Edit medical record');
String get deleteRecord => tr('حذف السجل الطبي', 'Delete record');
String get deleteRecordConfirm => tr(
      'هل تريد حذف هذا السجل نهائياً؟ ستُحذف وصفاته المرتبطة به. لا يمكن التراجع.',
      'Delete this medical record permanently? Its prescriptions are deleted with it. This cannot be undone.',
    );
String get deleteAppointment => tr('حذف الموعد', 'Delete appointment');
String get deleteAppointmentConfirm => tr(
      'هل تريد حذف هذا الموعد نهائياً؟ لا يمكن التراجع.',
      'Delete this appointment permanently? This cannot be undone.',
    );
String get deletePrescription => tr('حذف الوصفة', 'Delete prescription');
String get deletePrescriptionConfirm => tr(
      'هل تريد حذف هذه الوصفة نهائياً؟ لا يمكن التراجع.',
      'Delete this prescription permanently? This cannot be undone.',
    );

/// Generic «تعديل» action label.
String get editAction => tr('تعديل', 'Edit');
String get appointmentEditTitle => tr('تعديل الموعد', 'Edit appointment');
String get prescriptionEditTitle => tr('تعديل الوصفة', 'Edit prescription');
String get visitDateLabel => tr('تاريخ الزيارة', 'Visit date');
String get complaintLabel => tr('الشكوى', 'Complaint');
String get diagnosisLabel => tr('التشخيص', 'Diagnosis');
String get followUpDateLabel => tr('تاريخ المتابعة', 'Follow-up date');

// Prescriptions
String get printSheetLabel =>
    tr('طباعة ورقة العيادة (A4)', 'Print clinic sheet (A4)');
String get addPrescription => tr('إضافة وصفة', 'Add prescription');
String get prescriptionNewTitle => tr('وصفة جديدة', 'New prescription');
String get recordLabel => tr('السجل الطبي', 'Medical record');
String get selectRecordHint =>
    tr('اختر سجلاً طبياً', 'Select a medical record');
String get noRecordForRx => tr(
      'لا توجد سجلات طبية بدون وصفة — أضف سجلاً طبياً أولاً',
      'No medical record without a prescription — add a record first',
    );
String get addDrug => tr('إضافة دواء', 'Add drug');
String get removeDrug => tr('حذف', 'Remove');
String get atLeastOneDrug => tr('أضف دواءً واحداً على الأقل', 'Add at least one drug');
String get maxDrugs => tr('30 دواء كحد أقصى', '30 drugs maximum');
String get doseLabel => tr('الجرعة', 'Dose');
String get frequencyLabel => tr('عدد المرات', 'Frequency');
String get durationLabel => tr('المدة', 'Duration');
String get instructionsLabel => tr('التعليمات', 'Instructions');

// ── Consultation sheet scope (user 2026-12-19) ───────────────────────────
String get vitalsTitle => tr('الفعاليات الحيوية', 'Vitals');
String get vitalsLastMeasuredLabel => tr('آخر قياس', 'Last measured');
String get vitalsNone => tr('لا يوجد قياس محفوظ', 'No saved measurement');
String get vitalsExpired => tr(
    'انتهت صلاحية القياس بعد ٢٤ ساعة — تُعرض الأصفار',
    'Reading expired after 24 hours — showing zeros');
String get vitalsNumbersHint =>
    tr('الأرقام فقط', 'Numbers only');
String get drugNameLabel => tr('اسم العلاج', 'Drug name');
String get drugNoteLabel => tr('الملاحظة', 'Note');
String get addTreatment => tr('إضافة علاج', 'Add treatment');
String get removeTreatment => tr('حذف العلاج', 'Remove treatment');
String get reviewAfterLabel => tr('المراجعة بعد', 'Review after');
String get reviewAfterHint =>
    tr('كلمات تُقترح تلقائياً', 'Words are suggested automatically');

/// «عدد الأدوية: N» / "Drugs: N".
String medicationsCount(int count) =>
    tr('عدد الأدوية: $count', 'Drugs: $count');

/// Arabic ordinal titles 1..10, then «الوصفة رقم N»; English: "Prescription N".
String prescriptionTitle(int rxNumber) {
  if (AppSettings.localeCode == 'en') return 'Prescription $rxNumber';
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

// Appointments
String get newAppointment => tr('حجز موعد', 'Book appointment');
String get patientLabel => tr('المريض', 'Patient');
String get selectPatientHint =>
    tr('ابحث بالاسم أو الهاتف لاختيار المريض', 'Search by name or phone to pick a patient');
String get patientRequired => tr('اختر المريض أولاً', 'Pick a patient first');
String get dateAndTimeLabel => tr('التاريخ والوقت', 'Date and time');
String get pickDateLabel => tr('اضغط لاختيار التاريخ', 'Tap to pick a date');
String get pickTimeLabel => tr('اضغط لاختيار الوقت', 'Tap to pick a time');
String get durationMinutesLabel => tr('المدة (دقائق)', 'Duration (minutes)');
String get durationInvalid =>
    tr('أدخل مدة صحيحة بالدقائق (1–720)', 'Enter a valid duration in minutes (1–720)');
String get dateTimeRequired => tr('التاريخ والوقت مطلوبان', 'Date and time are required');
String get noAppointmentsDay => tr('لا توجد مواعيد في هذا اليوم', 'No appointments on this day');
String get todayAction => tr('اليوم', 'Today');
String get prevDayTooltip => tr('اليوم السابق', 'Previous day');
String get nextDayTooltip => tr('اليوم التالي', 'Next day');
String get statusHeading => tr('الحالة', 'Status');
String get confirmStatusAction => tr('تأكيد الموعد', 'Confirm appointment');
String get completeAction => tr('إكمال', 'Complete');
String get cancelAction => tr('إلغاء الموعد', 'Cancel appointment');
String get noShowAction => tr('غائب', 'No-show');
String get closedAppointment => tr('موعد منتهٍ — لا يمكن تعديله', 'Closed appointment — cannot be edited');
String get areYouSure => tr('هل أنت متأكد؟', 'Are you sure?');
String get addFirstPatient => tr('لا يوجد مريض مناسب؟ أضف مريضاً جديداً', 'No match? Add a new patient');
String durationMinutesText(int minutes) =>
    tr('المدة: $minutes دقيقة', 'Duration: $minutes min');

// Appointment status statistics (cancellations / no-shows)
String get appointmentStatsTitle => tr('إحصاءات المواعيد', 'Appointment statistics');
String get cancelledLabel => tr('الملغاة', 'Cancelled');
String get noShowLabel => tr('الغائبون', 'No-show');
String get monthPeriod => tr('هذا الشهر', 'This month');
String get yearPeriod => tr('هذه السنة', 'This year');

/// «الملغاة (هذا الشهر): 3 (12%)» — count and share of the period's total.
String statusRatioText(String label, String period, int count, int total) {
  final pct = total == 0 ? 0 : (count * 100 / total).round();
  return tr('$label ($period): $count ($pct%)', '$label ($period): $count ($pct%)');
}

/// Title of the status list screen, e.g. «المواعيد الملغاة (هذا الشهر)».
String statusListTitle(String statusLabel, String period) =>
    tr('مواعيد $statusLabel ($period)', '$statusLabel appointments ($period)');

/// Arabic weekday of [day] — pass a Baghdad-local or date-only DateTime.
String weekdayName(DateTime day) {
  if (AppSettings.localeCode == 'en') {
    const names = <String>[
      'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday',
    ];
    return names[day.weekday - 1];
  }
  const names = <String>[
    'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد',
  ];
  return names[day.weekday - 1];
}

/// Label for an appointment status (DB values are English).
String statusLabel(String status) {
  if (AppSettings.localeCode == 'en') {
    switch (status) {
      case 'scheduled':
        return 'Scheduled';
      case 'confirmed':
        return 'Confirmed';
      case 'completed':
        return 'Completed';
      case 'cancelled':
        return 'Cancelled';
      case 'no_show':
        return 'No-show';
      default:
        return status;
    }
  }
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

// Offline mode
String get offlineBanner => tr('وضع عدم الاتصال — تُعرض آخر البيانات المحفوظة', 'Offline — showing last saved data');
String get syncNowAction => tr('مزامنة الآن', 'Sync now');
String get syncDone => tr('تمت المزامنة', 'Synced');
String get syncStillPending => tr('تعذّرت المزامنة — سنتحقق لاحقاً', 'Sync failed — will retry later');
String get refreshDataTooltip => tr(
      'مزامنة التغييرات وجلب أحدث البيانات',
      'Sync changes and fetch latest data',
    );
String get refreshingData => tr('جارٍ تحديث البيانات...', 'Refreshing data...');
String get savedLocallyMessage => tr('تم الحفظ محلياً — سيُرفع عند عودة الاتصال', 'Saved locally — will upload when online');

/// «عمليات بانتظار المزامنة: N» / "Pending sync operations: N".
String pendingOpsText(int count) =>
    tr('عمليات بانتظار المزامنة: $count', 'Pending sync operations: $count');

/// «عمليات مرفوضة: N» / "Rejected operations: N".
String failedOpsText(int count) =>
    tr('عمليات مرفوضة: $count', 'Rejected operations: $count');

/// Lead-in line before the rejected-op kind summary in the recovery dialog.
String get failedOpKindsLabel =>
    tr('العمليات المرفوضة:', 'Rejected operations:');

/// Arabic label of one queued sync-op kind (see [OfflineOpKinds]).
String opKindLabel(String kind) {
  switch (kind) {
    case OfflineOpKinds.patientSave:
      return tr('حفظ مريض', 'Patient save');
    case OfflineOpKinds.patientSetActive:
      return tr('تغيير حالة مريض', 'Patient status change');
    case OfflineOpKinds.patientDelete:
      return tr('حذف مريض', 'Patient delete');
    case OfflineOpKinds.appointmentCreate:
      return tr('إنشاء موعد', 'Appointment create');
    case OfflineOpKinds.appointmentStatus:
      return tr('تغيير حالة موعد', 'Appointment status change');
    case OfflineOpKinds.appointmentDelete:
      return tr('حذف موعد', 'Appointment delete');
    case OfflineOpKinds.appointmentUpdate:
      return tr('تعديل موعد', 'Appointment update');
    case OfflineOpKinds.reminderAck:
      return tr('تأكيد تذكير', 'Reminder acknowledgement');
    case OfflineOpKinds.remindersAckAll:
      return tr('تأكيد كل التذكيرات', 'Acknowledge all reminders');
    case OfflineOpKinds.recordSave:
      return tr('حفظ سجل طبي', 'Record save');
    case OfflineOpKinds.recordDelete:
      return tr('حذف سجل طبي', 'Record delete');
    case OfflineOpKinds.prescriptionCreate:
      return tr('إنشاء وصفة', 'Prescription create');
    case OfflineOpKinds.prescriptionDelete:
      return tr('حذف وصفة', 'Prescription delete');
    case OfflineOpKinds.prescriptionUpdate:
      return tr('تعديل وصفة', 'Prescription update');
    case OfflineOpKinds.vitalsSave:
      return tr('حفظ فعاليات حيوية', 'Vitals save');
    case OfflineOpKinds.suggestionRecord:
      return tr('تسجيل اقتراح', 'Suggestion record');
  }
  return tr('عملية مزامنة', 'Sync operation');
}

/// Dialog title for the failed-op recovery choices.
String get failedOpTitle =>
    tr('عملية مزامنة مرفوضة', 'Sync operation rejected');

/// «تجاهل» the blocked (rejected) ops permanently.
String get discardFailedAction => tr('تجاهل الفاشلة', 'Discard failed');

/// «إعادة المحاولة» the blocked (rejected) ops.
String get retryFailedAction =>
    tr('إعادة المحاولة', 'Retry');

// Settings
String get themeHeading => tr('المظهر', 'Appearance');
String get lightMode => tr('الوضع النهاري', 'Light mode');
String get darkMode => tr('الوضع الليلي', 'Dark mode');
String get systemMode => tr('تلقائي (حسب الجهاز)', 'System default');
String get languageHeading => tr('اللغة', 'Language');
String get arabicLanguage => tr('العربية', 'Arabic');
String get englishLanguage => tr('English', 'English');
String get sheetImageSettingsTitle => tr('صورة ورقة العيادة', 'Clinic sheet image');
String get sheetImageSettingsHint => tr(
      'تظهر الصورة في ورقة العيادة؛ تحكّم بحجمها وموضعها أدناه. صيغة PNG مفرغة أو JPEG، بحجم لا يتجاوز 2 ميجابايت. الحجم الكبير أو الموضع الأوسط قد يغطي نص الترويسة.',
      'Shown on the clinic sheet; control its size and position below. Transparent PNG or JPEG, up to 2 MB. A large size or middle position may cover letterhead text.',
    );
String get sheetImageSizeLabel => tr('حجم الصورة', 'Image size');
String get sheetImagePosXLabel => tr('الموضع الأفقي', 'Horizontal position');
String get sheetImagePosYLabel => tr('الموضع العمودي', 'Vertical position');
String get chooseSheetImage => tr('اختيار صورة', 'Choose image');
String get removeSheetImage => tr('إزالة الصورة', 'Remove image');
String get sheetImageInvalid => tr(
      'الصورة غير صالحة: اختر صورة PNG أو JPEG بحجم لا يتجاوز 2 ميجابايت.',
      'Invalid image: choose a PNG or JPEG no larger than 2 MB.',
    );
