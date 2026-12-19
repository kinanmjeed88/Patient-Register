// Prescriptions read model for the patient file (numbered creation and the
// A5 template arrive in Phase 6). rx_number comes from the DB trigger and
// never changes (spec section 3).

/// One drug line of a prescription (JSON `items` element).
class DrugItem {
  const DrugItem({
    required this.name,
    this.dose,
    this.frequency,
    this.duration,
    this.instructions,
  });

  factory DrugItem.fromJson(Map<String, dynamic> json) => DrugItem(
        name: (json['drug_name'] as String?) ?? '',
        dose: json['dose'] as String?,
        frequency: json['frequency'] as String?,
        duration: json['duration'] as String?,
        instructions: json['instructions'] as String?,
      );

  final String name;
  final String? dose;
  final String? frequency;
  final String? duration;
  final String? instructions;

  Map<String, dynamic> toJson() => {
        'drug_name': name,
        'dose': dose,
        'frequency': frequency,
        'duration': duration,
        'instructions': instructions,
      };
}

/// One prescription of a patient.
class PrescriptionSummary {
  const PrescriptionSummary({
    required this.id,
    required this.rxNumber,
    required this.items,
    required this.visitDate,
    this.notes,
  });

  final String id;
  final int rxNumber;
  final List<DrugItem> items;
  final DateTime visitDate; // visit_date of the linked medical record
  final String? notes;

  /// Cached flat row: the joined `visit_date` is stored directly.
  Map<String, dynamic> toJson() => {
        'id': id,
        'rx_number': rxNumber,
        'items': [for (final item in items) item.toJson()],
        'visit_date': visitDate.toIso8601String(),
        'notes': notes,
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
        notes: row['notes'] as String?,
      );
}

abstract interface class PrescriptionsRepository {
  /// The patient's prescriptions ordered by `rx_number` ascending.
  Future<List<PrescriptionSummary>> listForPatient(String patientId);
}
