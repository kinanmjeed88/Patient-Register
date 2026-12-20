import 'package:clinic_app/features/echo_import/data/echo_studio_backup.dart';
import 'package:clinic_app/features/records/data/records_repository.dart';

/// Build a new medical-record draft bound to the already-selected patient UUID.
/// Name matching is only used to filter candidates; it is never the persisted FK.
MedicalRecordDraft echoReportToMedicalRecordDraft({
  required EchoStudioReport report,
  required String patientId,
}) =>
    MedicalRecordDraft(
      patientId: patientId,
      visitDate: report.studyDate,
      echo: report.conclusion.trim(),
      notes: echoStudioImportMarker(report.id),
    );
