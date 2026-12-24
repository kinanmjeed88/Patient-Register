export type Language = 'en' | 'ar';

type Dictionary = Record<string, { en: string; ar: string }>;

/**
 * UI strings. Clinical parameter labels live in the field catalogue; only
 * interface chrome is translated here so a new language never risks the
 * correctness of a printed report.
 */
export const STRINGS: Dictionary = {
  appName: { en: 'Echo Report Studio', ar: 'استوديو تقارير الإيكو' },
  doctorName: { en: 'Dr. Hassan Ali Ajeel Al-Jubouri', ar: 'الدكتور حسن علي عجيل الجبوري' },
  newReport: { en: 'New report', ar: 'تقرير جديد' },
  archive: { en: 'Archive', ar: 'الأرشيف' },
  search: { en: 'Search', ar: 'بحث' },
  searchPlaceholder: { en: 'Search patient, date, conclusion…', ar: 'ابحث بالاسم أو التاريخ أو الاستنتاج…' },
  print: { en: 'Print', ar: 'طباعة' },
  printHint: {
    en: 'Saves the report automatically, then opens the system print dialog.',
    ar: 'يحفظ التقرير تلقائياً ثم يفتح نافذة الطباعة في النظام.',
  },
  exportImage: { en: 'Export image', ar: 'تصدير صورة' },
  patientRequired: {
    en: 'Enter the patient name and age first.',
    ar: 'الرجاء كتابة اسم المريض والعمر أولاً.',
  },
  noticeOk: { en: 'OK', ar: 'حسناً' },
  saved: { en: 'Saved', ar: 'تم الحفظ' },
  unsaved: { en: 'Unsaved changes', ar: 'تغييرات غير محفوظة' },
  delete: { en: 'Delete', ar: 'حذف' },
  duplicate: { en: 'Duplicate', ar: 'نسخ' },
  open: { en: 'Open', ar: 'فتح' },
  back: { en: 'Back', ar: 'رجوع' },
  settings: { en: 'Settings', ar: 'الإعدادات' },
  backup: { en: 'Backup', ar: 'النسخ الاحتياطي' },
  createBackup: { en: 'Create backup', ar: 'إنشاء نسخة احتياطية' },
  restoreBackup: { en: 'Restore from backup', ar: 'استعادة من نسخة احتياطية' },
  language: { en: 'Language', ar: 'اللغة' },
  imageQuality: { en: 'Image quality', ar: 'جودة الصورة' },
  patientFolders: { en: 'Patients', ar: 'المرضى' },
  studies: { en: 'studies', ar: 'دراسة' },
  noReports: { en: 'No reports yet', ar: 'لا توجد تقارير بعد' },
  noReportsHint: { en: 'Create your first echocardiography report.', ar: 'أنشئ أول تقرير إيكو.' },
  noResults: { en: 'No matching studies', ar: 'لا توجد نتائج مطابقة' },
  notMeasured: { en: 'Not measured', ar: 'لم يُقس' },
  confirmDelete: { en: 'Delete this report permanently?', ar: 'هل تريد حذف هذا التقرير نهائياً؟' },
  confirmYes: { en: 'OK', ar: 'موافق' },
  confirmNo: { en: 'Cancel', ar: 'إلغاء' },
  confirmLeave: {
    en: 'Unsaved changes. Leave anyway?',
    ar: 'توجد تغييرات غير محفوظة. هل تريد الخروج؟',
  },
  confirmNewReport: {
    en: 'Start a new report? The report on screen will be closed.',
    ar: 'بدء تقرير جديد؟ سيُغلق التقرير المعروض.',
  },
  draftClosed: { en: 'The unsaved report was closed', ar: 'أُغلق التقرير غير المحفوظ' },
  settingsHint: {
    en: 'Settings are stored on this device and included in backups.',
    ar: 'تُحفظ الإعدادات على هذا الجهاز وتُضمّن في النسخ الاحتياطي.',
  },
  lastSaved: { en: 'Last saved', ar: 'آخر حفظ' },
  showAll: { en: 'All patients', ar: 'كل المرضى' },
  expandAll: { en: 'Expand all', ar: 'توسيع الكل' },
  collapseAll: { en: 'Collapse all', ar: 'طي الكل' },
  clinicIdentity: { en: 'Clinic identity', ar: 'بيانات الطبيب والترويسة' },
  clinicIdentityHint: {
    en: 'Printed on every report and export',
    ar: 'تُطبع على كل تقرير وكل تصدير',
  },
  chooseLogo: { en: 'Add logo / icon', ar: 'إضافة صورة أو أيقونة' },
  replaceLogo: { en: 'Replace image', ar: 'تغيير الصورة' },
  removeLogo: { en: 'Remove image', ar: 'إزالة الصورة' },
  logoHint: {
    en: 'PNG or JPG, up to 1.4 MB. Printed centred above the header.',
    ar: 'PNG أو JPG بحد أقصى 1.4 ميغابايت. تُطبع في وسط أعلى الترويسة.',
  },
  restoreIdentityDefaults: {
    en: 'Restore signed wording',
    ar: 'استعادة النص الأصلي',
  },
  formatting: { en: 'Text formatting', ar: 'تنسيق النص' },
  formatBold: { en: 'Bold (Ctrl+B)', ar: 'غامق (Ctrl+B)' },
  formatUnderline: { en: 'Underline (Ctrl+U)', ar: 'تحته خط (Ctrl+U)' },
  formatEnlarge: { en: 'Enlarge selected text', ar: 'تكبير النص المحدد' },
  formatShrink: { en: 'Shrink selected text', ar: 'تصغير النص المحدد' },
  formatClear: { en: 'Clear formatting', ar: 'إزالة التنسيق' },
  formatCut: { en: 'Cut (Ctrl+X)', ar: 'قص (Ctrl+X)' },
  formatCopy: { en: 'Copy (Ctrl+C)', ar: 'نسخ (Ctrl+C)' },
  formatPaste: { en: 'Paste (Ctrl+V)', ar: 'لصق (Ctrl+V)' },
  formatDismiss: { en: 'Hide the editing bar', ar: 'إخفاء شريط التحرير' },
  pasteFallback: {
    en: 'This frame may not read the clipboard directly. Press Ctrl+V (or right-click → Paste) in the box below.',
    ar: 'لا يستطيع هذا الإطار قراءة الحافظة مباشرة. اضغط Ctrl+V (أو انقر بزر يمين ثم لصق) في المربع أدناه.',
  },
  formatDrag: { en: 'Drag to move', ar: 'اسحب للتحريك' },
  suggestions: { en: 'Word suggestions', ar: 'اقتراحات الكلمات' },
};

export function t(key: keyof typeof STRINGS, language: Language): string {
  const entry = STRINGS[key];
  if (!entry) return String(key);
  return entry[language];
}

export function isRtl(language: Language): boolean {
  return language === 'ar';
}
