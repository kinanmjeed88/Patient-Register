// Clinic letterhead and consultation-sheet constants (user 2026-12-19).
//
// The printed A4 sheet always uses these exact Arabic lines regardless of
// the UI language; edit them here only.

/// "عيادة الدكتور"
const String sheetClinicLine = 'عيادة الدكتور';

/// Doctor name line.
const String sheetDoctorName = 'حسن علي عجيل بجيوري';

/// Specialty / clinic lines, in order.
const List<String> sheetSpecialtyLines = [
  'اختصاص دقيق أمراض القلب وقسطرة الشرابين',
  'وارتفاع ضغط الدم والسكري',
  'بورد باطنية - صدرية',
];

/// Credentials line (Latin, plain ASCII — the 2026-12-20 print showed tofu
/// for non-ASCII dashes; rendered with a guaranteed Latin font).
const String sheetCredentials = 'FIBMS, CABM, MBCH.B';

/// Closing line, printed in Kufi at the bottom.
const String sheetFooter = 'مع تمنياتنا لكم بالصحة والعافية';

// ── One-line personal strip (labels fixed on the sheet) ──────────────────
const String sheetNameLabel = 'الاسم';
const String sheetAgeLabel = 'العمر';
const String sheetPhoneLabel = 'الهاتف';
const String sheetAddressLabel = 'العنوان';

// ── One-line vitals strip (fixed labels/units, user-defined) ─────────────
const String sheetBpLabel = 'BP';
const String sheetBpUnit = 'mmHg';
const String sheetPrLabel = 'PR';
const String sheetPrUnit = 'bpm';
const String sheetSpo2Label = 'SpO₂';
const String sheetSpo2Unit = '%';
const String sheetTempLabel = 'Temperature';
const String sheetTempUnit = '°C';

// ── Medical-record field labels (fixed English, user-defined) ────────────
const String sheetPmhLabel = 'PMH';
const String sheetPhLabel = 'P&H';
const String sheetChiefComplaintLabel = 'Chief Complaint';
const String sheetInvestigationLabel = 'Investigation';
const String sheetEcgLabel = 'ECG';
const String sheetEchoLabel = 'Echo';
const String sheetCathLabel = 'Cath report';
const String sheetLabsLabel = 'Lab tests';

// ── Prescription section labels (Arabic, fixed on the sheet) ─────────────
const String sheetTreatmentLabel = 'العلاجات';
const String sheetReviewAfterLabel = 'المراجعة بعد';

// ── Section-pill titles (image design, user 2026-12-20) ──────────────────
/// «التاريخ المرضي» pill over PMH / P&H.
const String sheetHistoryTitle = 'التاريخ المرضي';

/// «الفحوصات والاستقصاءات» pill over Chief Complaint / Investigation block.
const String sheetFindingsTitle = 'الفحوصات والاستقصاءات';
