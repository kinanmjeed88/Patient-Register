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
}

abstract interface class PrescriptionsRepository {
  /// The patient's prescriptions ordered by `rx_number` ascending.
  Future<List<PrescriptionSummary>> listForPatient(String patientId);
}
