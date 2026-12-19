// Patient list row, full record, form payload and repository contract
// (spec section 8: patients management).

import 'package:clinic_app/core/errors.dart' show errPhoneInvalid;
import 'package:clinic_app/core/phone.dart' show normalizePhone;

/// One row of the patients list / search results.
class PatientSummary {
  const PatientSummary({
    required this.id,
    required this.fullName,
    required this.phone,
    this.isActive = true,
  });

  final String id;
  final String fullName;
  final String phone;
  final bool isActive;

  Map<String, dynamic> toJson() => {
        'id': id,
        'full_name': fullName,
        'phone': phone,
        'is_active': isActive,
      };

  factory PatientSummary.fromJson(Map<String, dynamic> row) => PatientSummary(
        id: row['id'] as String,
        fullName: row['full_name'] as String,
        phone: row['phone'] as String,
        isActive: (row['is_active'] as bool?) ?? true,
      );
}

/// Full patient record for the file screen and the edit form.
class PatientDetails {
  const PatientDetails({
    required this.id,
    required this.fullName,
    required this.phone,
    required this.isActive,
    this.dateOfBirth,
    this.gender,
    this.address,
    this.diseaseType,
    this.diagnosisDate,
    this.illnessDuration,
    this.firstVisitDate,
    this.lastVisitDate,
    this.notes,
  });

  final String id;
  final String fullName;
  final String phone;
  final bool isActive;
  final DateTime? dateOfBirth;
  final String? gender;
  final String? address;
  final String? diseaseType;
  final DateTime? diagnosisDate;
  final String? illnessDuration;
  final DateTime? firstVisitDate;
  final DateTime? lastVisitDate;
  final String? notes;

  Map<String, dynamic> toJson() => {
        'id': id,
        'full_name': fullName,
        'phone': phone,
        'is_active': isActive,
        'date_of_birth': ymdOrNull(dateOfBirth),
        'gender': gender,
        'address': address,
        'disease_type': diseaseType,
        'diagnosis_date': ymdOrNull(diagnosisDate),
        'illness_duration': illnessDuration,
        'first_visit_date': firstVisitDate?.toIso8601String(),
        'last_visit_date': lastVisitDate?.toIso8601String(),
        'notes': notes,
      };

  factory PatientDetails.fromJson(Map<String, dynamic> row) => PatientDetails(
        id: row['id'] as String,
        fullName: row['full_name'] as String,
        phone: row['phone'] as String,
        isActive: (row['is_active'] as bool?) ?? true,
        dateOfBirth: parseDateField(row['date_of_birth'] as String?),
        gender: row['gender'] as String?,
        address: row['address'] as String?,
        diseaseType: row['disease_type'] as String?,
        diagnosisDate: parseDateField(row['diagnosis_date'] as String?),
        illnessDuration: row['illness_duration'] as String?,
        firstVisitDate: parseDateField(row['first_visit_date'] as String?),
        lastVisitDate: parseDateField(row['last_visit_date'] as String?),
        notes: row['notes'] as String?,
      );
}

/// Create/edit payload of the patient form. `phone` is raw user input; the
/// repository normalizes it before saving.
class PatientDraft {
  PatientDraft({
    this.id,
    this.assignedId,
    required this.fullName,
    required this.phone,
    this.dateOfBirth,
    this.gender,
    this.address,
    this.diseaseType,
    this.diagnosisDate,
    this.illnessDuration,
    this.notes,
  });

  final String? id; // null = create

  /// Client-generated id for rows created while offline; honored on insert so
  /// queued dependent writes (appointments) can reference the row.
  final String? assignedId;
  final String fullName;
  final String phone;
  final DateTime? dateOfBirth;
  final String? gender; // 'male' | 'female' | null
  final String? address;
  final String? diseaseType;
  final DateTime? diagnosisDate;
  final String? illnessDuration;
  final String? notes;

  /// Row map for insert/update: phone normalized and validated (throws
  /// [FormatException] with `errPhoneInvalid`), dates as `yyyy-MM-dd`.
  Map<String, dynamic> toRow() {
    final normalized = normalizePhone(phone);
    if (normalized == null) {
      throw FormatException(errPhoneInvalid);
    }
    return {
      'full_name': fullName.trim(),
      'phone': normalized,
      'date_of_birth': ymdOrNull(dateOfBirth),
      'gender': gender,
      'address': address,
      'disease_type': diseaseType,
      'diagnosis_date': ymdOrNull(diagnosisDate),
      'illness_duration': illnessDuration,
      'notes': notes,
    };
  }

  PatientDraft copyWith({String? id, String? assignedId}) => PatientDraft(
        id: id ?? this.id,
        assignedId: assignedId ?? this.assignedId,
        fullName: fullName,
        phone: phone,
        dateOfBirth: dateOfBirth,
        gender: gender,
        address: address,
        diseaseType: diseaseType,
        diagnosisDate: diagnosisDate,
        illnessDuration: illnessDuration,
        notes: notes,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'assigned_id': assignedId,
        'full_name': fullName,
        'phone': phone,
        'date_of_birth': dateOfBirth?.toIso8601String(),
        'gender': gender,
        'address': address,
        'disease_type': diseaseType,
        'diagnosis_date': diagnosisDate?.toIso8601String(),
        'illness_duration': illnessDuration,
        'notes': notes,
      };

  factory PatientDraft.fromJson(Map<String, dynamic> json) => PatientDraft(
        id: json['id'] as String?,
        assignedId: json['assigned_id'] as String?,
        fullName: json['full_name'] as String,
        phone: json['phone'] as String,
        dateOfBirth: parseDateField(json['date_of_birth'] as String?),
        gender: json['gender'] as String?,
        address: json['address'] as String?,
        diseaseType: json['disease_type'] as String?,
        diagnosisDate: parseDateField(json['diagnosis_date'] as String?),
        illnessDuration: json['illness_duration'] as String?,
        notes: json['notes'] as String?,
      );
}

/// `yyyy-MM-dd` for date columns, `null` passthrough.
String? ymdOrNull(DateTime? date) {
  if (date == null) return null;
  final m = date.month.toString().padLeft(2, '0');
  final d = date.day.toString().padLeft(2, '0');
  return '${date.year}-$m-$d';
}

/// Tolerant date parsing for remote/cached rows (date-only or full ISO).
DateTime? parseDateField(String? raw) =>
    (raw == null || raw.isEmpty) ? null : DateTime.parse(raw);

abstract interface class PatientsRepository {
  /// Paged list ordered by `full_name` then `id` (spec section 9).
  Future<List<PatientSummary>> list({
    String query = '',
    bool includeInactive = false,
    int offset = 0,
    int limit = 20,
  });

  /// Full record or `null` when it does not exist.
  Future<PatientDetails?> getById(String id);

  /// Another patient already using [phone] (duplicate-phone warning).
  Future<PatientSummary?> findByPhone(String phone, {String? excludeId});

  /// Creates (id == null) or updates the patient; returns the saved row.
  Future<PatientSummary> save(PatientDraft draft);

  /// Enable/disable a patient (no deletes anywhere, spec section 4).
  Future<void> setActive(String id, {required bool active});

  /// Hard delete (approved scope extension). FKs restrict: a patient with
  /// appointments or medical records cannot be deleted (23503).
  Future<void> delete(String id);
}
