// Patient list row, full record, form payload and repository contract
// (spec section 8: patients management).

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
}

/// Create/edit payload of the patient form. `phone` is raw user input; the
/// repository normalizes it before saving.
class PatientDraft {
  PatientDraft({
    this.id,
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
  final String fullName;
  final String phone;
  final DateTime? dateOfBirth;
  final String? gender; // 'male' | 'female' | null
  final String? address;
  final String? diseaseType;
  final DateTime? diagnosisDate;
  final String? illnessDuration;
  final String? notes;
}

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
}
