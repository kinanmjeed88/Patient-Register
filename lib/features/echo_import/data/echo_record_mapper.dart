import 'package:clinic_app/features/echo_import/data/echo_report_payload.dart';
import 'package:clinic_app/features/records/data/records_repository.dart';

String echoStudioImportMarker(String reportId) =>
    '[echo-report-studio:$reportId]';

/// Maps an Echo Studio report onto the selected Patient Register UUID.
/// The patient name is checked before this mapper is called; it is not used as
/// the persisted relationship key.
MedicalRecordDraft echoReportToMedicalRecordDraft({
  required EchoReportPayload report,
  required String patientId,
  MedicalRecordSummary? existing,
}) {
  final marker = echoStudioImportMarker(report.id);
  final oldNotes = existing?.notes?.trim() ?? '';
  final notes = oldNotes.contains(marker)
      ? oldNotes
      : [if (oldNotes.isNotEmpty) oldNotes, marker].join('\n');

  return MedicalRecordDraft(
    id: existing?.id,
    patientId: patientId,
    visitDate: report.studyDate,
    complaint: existing?.complaint,
    pmh: existing?.pmh,
    ph: existing?.ph,
    examination: existing?.examination,
    ecg: existing?.ecg,
    echo: report.conclusion,
    cathReport: existing?.cathReport,
    labTests: existing?.labTests,
    diagnosis: existing?.diagnosis,
    followUpDate: existing?.followUpDate,
    diseaseType: existing?.diseaseType,
    diagnosisDate: existing?.diagnosisDate,
    illnessDuration: existing?.illnessDuration,
    notes: notes,
  );
}
