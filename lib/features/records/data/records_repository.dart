// Medical records: read model for the patient file plus the write side
// (create / edit / delete — approved scope extension).

import 'package:clinic_app/core/errors.dart' show errInvalidValue;
import 'package:clinic_app/features/patients/data/patients_repository.dart'
    show parseDateField, ymdOrNull;

/// One medical record row of the patient file list.
class MedicalRecordSummary {
  const MedicalRecordSummary({
    required this.id,
    required this.visitDate,
    this.patientId,
    this.complaint,
    this.diagnosis,
    this.followUpDate,
    this.diseaseType,
    this.diagnosisDate,
    this.illnessDuration,
    this.notes,
  });

  final String id;
  final DateTime visitDate;

  /// Present on cached/supabase rows (needed for offline lookups).
  final String? patientId;
  final String? complaint;
  final String? diagnosis;
  final DateTime? followUpDate;
  final String? diseaseType;
  final DateTime? diagnosisDate;
  final String? illnessDuration;
  final String? notes;

  Map<String, dynamic> toJson() => {
        'id': id,
        'visit_date': visitDate.toIso8601String(),
        'patient_id': patientId,
        'complaint': complaint,
        'diagnosis': diagnosis,
        'follow_up_date': ymdOrNull(followUpDate),
        'disease_type': diseaseType,
        'diagnosis_date': ymdOrNull(diagnosisDate),
        'illness_duration': illnessDuration,
        'notes': notes,
      };

  factory MedicalRecordSummary.fromJson(Map<String, dynamic> row) =>
      MedicalRecordSummary(
        id: row['id'] as String,
        visitDate: DateTime.parse(row['visit_date'] as String),
        patientId: row['patient_id'] as String?,
        complaint: row['complaint'] as String?,
        diagnosis: row['diagnosis'] as String?,
        followUpDate: parseDateField(row['follow_up_date'] as String?),
        diseaseType: row['disease_type'] as String?,
        diagnosisDate: parseDateField(row['diagnosis_date'] as String?),
        illnessDuration: row['illness_duration'] as String?,
        notes: row['notes'] as String?,
      );
}

/// Create/edit payload of the record form.
class MedicalRecordDraft {
  const MedicalRecordDraft({
    this.id,
    this.assignedId,
    required this.patientId,
    required this.visitDate,
    this.complaint,
    this.diagnosis,
    this.followUpDate,
    this.diseaseType,
    this.diagnosisDate,
    this.illnessDuration,
    this.notes,
  });

  factory MedicalRecordDraft.fromJson(Map<String, dynamic> json) =>
      MedicalRecordDraft(
        id: json['id'] as String?,
        assignedId: json['assigned_id'] as String?,
        patientId: json['patient_id'] as String,
        visitDate: DateTime.parse(json['visit_date'] as String),
        complaint: json['complaint'] as String?,
        diagnosis: json['diagnosis'] as String?,
        followUpDate: parseDateField(json['follow_up_date'] as String?),
        diseaseType: json['disease_type'] as String?,
        diagnosisDate: parseDateField(json['diagnosis_date'] as String?),
        illnessDuration: json['illness_duration'] as String?,
        notes: json['notes'] as String?,
      );

  final String? id; // null = create

  /// Client-generated id for rows created while offline.
  final String? assignedId;
  final String patientId;
  final DateTime visitDate;
  final String? complaint;
  final String? diagnosis;
  final DateTime? followUpDate;
  final String? diseaseType;
  final DateTime? diagnosisDate;
  final String? illnessDuration;
  final String? notes;

  /// Validates the form values (throws [FormatException] with
  /// `errInvalidValue`) and builds the insert/update row map.
  Map<String, dynamic> toRow() {
    if (visitDate.isAfter(DateTime.now().toUtc().add(const Duration(days: 1)))) {
      throw FormatException(errInvalidValue);
    }
    return {
      'patient_id': patientId,
      'visit_date': visitDate.toUtc().toIso8601String(),
      'complaint': complaint,
      'diagnosis': diagnosis,
      'follow_up_date': ymdOrNull(followUpDate),
      'disease_type': diseaseType,
      'diagnosis_date': ymdOrNull(diagnosisDate),
      'illness_duration': illnessDuration,
      'notes': notes,
    };
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'assigned_id': assignedId,
        'patient_id': patientId,
        'visit_date': visitDate.toIso8601String(),
        'complaint': complaint,
        'diagnosis': diagnosis,
        'follow_up_date': ymdOrNull(followUpDate),
        'disease_type': diseaseType,
        'diagnosis_date': ymdOrNull(diagnosisDate),
        'illness_duration': illnessDuration,
        'notes': notes,
      };

  MedicalRecordDraft copyWith({String? id, String? assignedId}) =>
      MedicalRecordDraft(
        id: id ?? this.id,
        assignedId: assignedId ?? this.assignedId,
        patientId: patientId,
        visitDate: visitDate,
        complaint: complaint,
        diagnosis: diagnosis,
        followUpDate: followUpDate,
        diseaseType: diseaseType,
        diagnosisDate: diagnosisDate,
        illnessDuration: illnessDuration,
        notes: notes,
      );
}

abstract interface class RecordsRepository {
  /// The patient's medical records, newest visit first, capped at [limit].
  Future<List<MedicalRecordSummary>> listForPatient(
    String patientId, {
    int limit = 50,
  });

  /// Creates (id == null) or updates the record; returns the saved row.
  Future<MedicalRecordSummary> save(MedicalRecordDraft draft);

  /// Hard delete. The FK restricts when a prescription references the
  /// record (23503 -> errHasRelatedData).
  Future<void> delete(String id);
}
