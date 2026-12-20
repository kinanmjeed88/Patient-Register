// Prescriptions: read model for the patient file plus numbered creation
// (approved scope extension). rx_number is assigned by the DB trigger and
// never changes (spec section 3).
//
// Content follows the treatment layout (user 2026-12-19): every drug line is
// one line `name` (English) + free `note` (e.g. "بعد الطعام لمدة شهر"), and
// the prescription ends with "المراجعة بعد" free text. Legacy lines that
// stored dose/frequency/duration keep rendering through [displayNote].

/// One drug line of a prescription (JSON `items` element).
class DrugItem {
  const DrugItem({
    required this.name,
    this.note,
    this.dose,
    this.frequency,
    this.duration,
    this.instructions,
  });

  factory DrugItem.fromJson(Map<String, dynamic> json) => DrugItem(
        name: (json['drug_name'] as String?) ?? '',
        note: json['note'] as String?,
        dose: json['dose'] as String?,
        frequency: json['frequency'] as String?,
        duration: json['duration'] as String?,
        instructions: json['instructions'] as String?,
      );

  final String name;
  final String? note;

  // Legacy fields kept for items created before the treatment rework.
  final String? dose;
  final String? frequency;
  final String? duration;
  final String? instructions;

  /// The trailing text of the line: the new `note`, or the legacy parts
  /// joined (older prescriptions).
  String get displayNote =>
      (note != null && note!.trim().isNotEmpty)
          ? note!.trim()
          : [
              if (dose != null && dose!.trim().isNotEmpty) dose!.trim(),
              if (frequency != null && frequency!.trim().isNotEmpty)
                frequency!.trim(),
              if (duration != null && duration!.trim().isNotEmpty)
                duration!.trim(),
              if (instructions != null && instructions!.trim().isNotEmpty)
                instructions!.trim(),
            ].join(' ');

  Map<String, dynamic> toJson() => {
        'drug_name': name,
        if (note != null && note!.trim().isNotEmpty) 'note': note!.trim(),
      };
}

/// One prescription of a patient.
class PrescriptionSummary {
  const PrescriptionSummary({
    required this.id,
    required this.rxNumber,
    required this.items,
    required this.visitDate,
    this.medicalRecordId,
    this.notes,
    this.reviewAfter,
  });

  final String id;
  final int rxNumber;
  final List<DrugItem> items;
  final DateTime visitDate; // visit_date of the linked medical record

  /// The linked record (one prescription per record in the DB).
  final String? medicalRecordId;
  final String? notes;

  /// "المراجعة بعد" free text at the end of the prescription.
  final String? reviewAfter;

  /// Cached flat row: the joined `visit_date` is stored directly.
  Map<String, dynamic> toJson() => {
        'id': id,
        'rx_number': rxNumber,
        'items': [for (final item in items) item.toJson()],
        'visit_date': visitDate.toIso8601String(),
        'medical_record_id': medicalRecordId,
        'notes': notes,
        'review_after': reviewAfter,
      };

  factory PrescriptionSummary.fromJson(Map<String, dynamic> row) =>
      PrescriptionSummary(
        id: row['id'] as String,
        rxNumber: (row['rx_number'] as num).toInt(),
        items: [
          for (final e in (row['items'] as List? ?? const []))
            DrugItem.fromJson(Map<String, dynamic>.from(e as Map)),
        ],
        visitDate: DateTime.parse(row['visit_date'] as String),
        medicalRecordId: row['medical_record_id'] as String?,
        notes: row['notes'] as String?,
        reviewAfter: row['review_after'] as String?,
      );
}

/// Create payload of the prescription form. One prescription per medical
/// record (`medical_record_id` is unique in the DB).
class PrescriptionDraft {
  const PrescriptionDraft({
    this.id,
    this.assignedId,
    required this.patientId,
    required this.medicalRecordId,
    required this.visitDate,
    required this.items,
    this.notes,
    this.reviewAfter,
  });

  factory PrescriptionDraft.fromJson(Map<String, dynamic> json) =>
      PrescriptionDraft(
        id: json['id'] as String?,
        assignedId: json['assigned_id'] as String?,
        patientId: json['patient_id'] as String,
        medicalRecordId: json['medical_record_id'] as String,
        visitDate: DateTime.parse(json['visit_date'] as String),
        items: [
          for (final e in (json['items'] as List? ?? const []))
            DrugItem.fromJson(Map<String, dynamic>.from(e as Map)),
        ],
        notes: json['notes'] as String?,
        reviewAfter: json['review_after'] as String?,
      );

  /// Existing row id — set when updating, null when creating.
  final String? id;

  /// Client-generated id for rows created while offline.
  final String? assignedId;
  final String patientId;
  final String medicalRecordId;

  /// visit_date of the linked record (display only; the DB derives it).
  final DateTime visitDate;
  final List<DrugItem> items;
  final String? notes;
  final String? reviewAfter;

  Map<String, dynamic> toRow() => {
        if (assignedId != null) 'id': assignedId,
        'patient_id': patientId,
        'medical_record_id': medicalRecordId,
        'items': [for (final item in items) item.toJson()],
        if (notes != null && notes!.trim().isNotEmpty) 'notes': notes!.trim(),
        if (reviewAfter != null && reviewAfter!.trim().isNotEmpty)
          'review_after': reviewAfter!.trim(),
      };

  PrescriptionDraft copyWith({String? assignedId}) => PrescriptionDraft(
        assignedId: assignedId ?? this.assignedId,
        patientId: patientId,
        medicalRecordId: medicalRecordId,
        visitDate: visitDate,
        items: items,
        notes: notes,
        reviewAfter: reviewAfter,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'assigned_id': assignedId,
        'patient_id': patientId,
        'medical_record_id': medicalRecordId,
        'visit_date': visitDate.toIso8601String(),
        'items': [for (final item in items) item.toJson()],
        'notes': notes,
        'review_after': reviewAfter,
      };
}

abstract interface class PrescriptionsRepository {
  /// The patient's prescriptions ordered by `rx_number` ascending.
  Future<List<PrescriptionSummary>> listForPatient(String patientId);

  /// Inserts the prescription; the DB trigger assigns the next per-patient
  /// rx_number and checks the record belongs to the patient.
  Future<PrescriptionSummary> create(PrescriptionDraft draft);

  /// Updates items/notes/review-after of an existing prescription
  /// ([PrescriptionDraft.id] required). The record link and rx_number stay.
  Future<PrescriptionSummary> update(PrescriptionDraft draft);

  /// Hard-deletes the prescription. [patientId] scopes the offline cache.
  Future<void> delete(String id, {required String patientId});
}
