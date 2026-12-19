// Patient vitals (approved scope extension, user 2026-12-19): one row per
// patient with the four vital numbers. Only the numbers are entered — the
// labels/units are fixed on screen and on the printed sheet:
//   BP: 120/70 mmHg   PR: 60 bpm   SpO₂: 95%   Temperature: 36°C
// The values stay valid for [freshness] (24 hours); afterwards they are
// treated as zeroed (shown as 0 everywhere).

/// One vitals measurement of a patient.
class VitalsSnapshot {
  const VitalsSnapshot({
    required this.patientId,
    required this.measuredAt,
    this.bpSys,
    this.bpDia,
    this.pr,
    this.spo2,
    this.temperature,
  });

  final String patientId;
  final DateTime measuredAt;
  final int? bpSys;
  final int? bpDia;
  final int? pr;
  final int? spo2;
  final double? temperature;

  /// Values live for 24 hours, then they read as zero.
  static const Duration freshness = Duration(hours: 24);

  bool isFresh(DateTime now) =>
      now.toUtc().difference(measuredAt.toUtc()) < freshness;

  /// The values as they must be displayed/printed at [now]: the stored
  /// numbers while fresh, zeros after the 24-hour window.
  VitalsSnapshot effectiveAt(DateTime now) {
    if (isFresh(now)) return this;
    return VitalsSnapshot(patientId: patientId, measuredAt: measuredAt);
  }

  factory VitalsSnapshot.fromJson(Map<String, dynamic> row) => VitalsSnapshot(
        patientId: row['patient_id'] as String,
        measuredAt: DateTime.parse(row['measured_at'] as String),
        bpSys: (row['bp_sys'] as num?)?.toInt(),
        bpDia: (row['bp_dia'] as num?)?.toInt(),
        pr: (row['pr'] as num?)?.toInt(),
        spo2: (row['spo2'] as num?)?.toInt(),
        temperature: (row['temperature'] as num?)?.toDouble(),
      );

  Map<String, dynamic> toJson() => {
        'patient_id': patientId,
        'measured_at': measuredAt.toIso8601String(),
        'bp_sys': bpSys,
        'bp_dia': bpDia,
        'pr': pr,
        'spo2': spo2,
        'temperature': temperature,
      };
}

/// Save payload of the vitals form (numbers only; [measuredAt] = now).
class VitalsDraft {
  VitalsDraft({
    required this.patientId,
    this.bpSys,
    this.bpDia,
    this.pr,
    this.spo2,
    this.temperature,
    DateTime? measuredAt,
  }) : measuredAt = measuredAt ?? DateTime.now().toUtc();

  final String patientId;
  final int? bpSys;
  final int? bpDia;
  final int? pr;
  final int? spo2;
  final double? temperature;
  final DateTime measuredAt;

  VitalsSnapshot toSnapshot() => VitalsSnapshot(
        patientId: patientId,
        measuredAt: measuredAt,
        bpSys: bpSys,
        bpDia: bpDia,
        pr: pr,
        spo2: spo2,
        temperature: temperature,
      );

  factory VitalsDraft.fromJson(Map<String, dynamic> json) => VitalsDraft(
        patientId: json['patient_id'] as String,
        bpSys: (json['bp_sys'] as num?)?.toInt(),
        bpDia: (json['bp_dia'] as num?)?.toInt(),
        pr: (json['pr'] as num?)?.toInt(),
        spo2: (json['spo2'] as num?)?.toInt(),
        temperature: (json['temperature'] as num?)?.toDouble(),
        measuredAt: json['measured_at'] == null
            ? null
            : DateTime.parse(json['measured_at'] as String),
      );

  Map<String, dynamic> toJson() => {
        'patient_id': patientId,
        'bp_sys': bpSys,
        'bp_dia': bpDia,
        'pr': pr,
        'spo2': spo2,
        'temperature': temperature,
        'measured_at': measuredAt.toIso8601String(),
      };
}

abstract interface class VitalsRepository {
  /// The patient's last measurement, or `null` when none was saved yet.
  Future<VitalsSnapshot?> fetchForPatient(String patientId);

  /// Upserts the patient's measurement (one row per patient).
  Future<VitalsSnapshot> save(VitalsDraft draft);
}
