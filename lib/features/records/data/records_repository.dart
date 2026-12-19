// Medical records read model for the patient file (the record form arrives
// in Phase 6).

/// One medical record row of the patient file list.
class MedicalRecordSummary {
  const MedicalRecordSummary({
    required this.id,
    required this.visitDate,
    this.patientId,
    this.complaint,
    this.diagnosis,
    this.followUpDate,
  });

  final String id;
  final DateTime visitDate;

  /// Present on cached rows (needed for offline per-patient lookups).
  final String? patientId;
  final String? complaint;
  final String? diagnosis;
  final DateTime? followUpDate;

  Map<String, dynamic> toJson() => {
        'id': id,
        'visit_date': visitDate.toIso8601String(),
        'patient_id': patientId,
        'complaint': complaint,
        'diagnosis': diagnosis,
        'follow_up_date': followUpDate?.toIso8601String(),
      };

  factory MedicalRecordSummary.fromJson(Map<String, dynamic> row) =>
      MedicalRecordSummary(
        id: row['id'] as String,
        visitDate: DateTime.parse(row['visit_date'] as String),
        patientId: row['patient_id'] as String?,
        complaint: row['complaint'] as String?,
        diagnosis: row['diagnosis'] as String?,
        followUpDate: (row['follow_up_date'] as String?) != null
            ? DateTime.parse(row['follow_up_date'] as String)
            : null,
      );
}

abstract interface class RecordsRepository {
  /// The patient's medical records, newest visit first, capped at [limit].
  Future<List<MedicalRecordSummary>> listForPatient(
    String patientId, {
    int limit = 50,
  });
}
