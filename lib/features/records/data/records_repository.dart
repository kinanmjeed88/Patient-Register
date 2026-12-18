// Medical records read model for the patient file (the record form arrives
// in Phase 6).

/// One medical record row of the patient file list.
class MedicalRecordSummary {
  const MedicalRecordSummary({
    required this.id,
    required this.visitDate,
    this.complaint,
    this.diagnosis,
    this.followUpDate,
  });

  final String id;
  final DateTime visitDate;
  final String? complaint;
  final String? diagnosis;
  final DateTime? followUpDate;
}

abstract interface class RecordsRepository {
  /// The patient's medical records, newest visit first, capped at [limit].
  Future<List<MedicalRecordSummary>> listForPatient(
    String patientId, {
    int limit = 50,
  });
}
