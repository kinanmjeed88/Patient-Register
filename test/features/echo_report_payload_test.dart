import 'package:flutter_test/flutter_test.dart';
import 'package:clinic_app/features/echo_import/data/echo_record_mapper.dart';
import 'package:clinic_app/features/echo_import/data/echo_report_payload.dart';
import 'package:clinic_app/features/records/data/records_repository.dart';

void main() {
  const patientId = 'a15d38e4-a2d4-4a11-9b31-1d9e6e2c4f00';
  const reportId = '550e8400-e29b-41d4-a716-446655440004';

  Map<String, Object?> reportJson({String conclusion = 'LV systolic function preserved.'}) => {
        'id': reportId,
        'patient': {
          'name': 'أحمد محمد علي',
          'age': '58',
          'fileNumber': 'E-102',
          'studyDate': '2026-12-18',
        },
        'reportText': 'Measurements reviewed.',
        'conclusion': conclusion,
      };

  test('validates the bridge payload and parses the Echo report identity', () {
    final payload = EchoReportPayload.tryParse(reportJson());
    expect(payload, isNotNull);
    expect(payload!.id, reportId);
    expect(payload.patientName, 'أحمد محمد علي');
    expect(payload.studyDate, DateTime(2026, 12, 18));
    expect(payload.conclusion, 'LV systolic function preserved.');
    expect(EchoReportPayload.tryParse({'patient': {}}), isNull);
  });

  test('maps only the conclusion to the selected patient stable UUID', () {
    final report = EchoReportPayload.tryParse(reportJson())!;
    final draft = echoReportToMedicalRecordDraft(
      report: report,
      patientId: patientId,
    );

    expect(draft.patientId, patientId);
    expect(draft.visitDate, report.studyDate);
    expect(draft.echo, report.conclusion);
    expect(draft.notes, echoStudioImportMarker(reportId));
  });

  test('updates a previously linked record without discarding its other fields', () {
    final existing = MedicalRecordSummary(
      id: 'record-123',
      patientId: patientId,
      visitDate: DateTime(2026, 12, 1),
      complaint: 'Chest discomfort',
      pmh: 'Hypertension',
      ph: 'Previous operation',
      examination: 'Chest clear',
      ecg: 'Sinus rhythm',
      echo: 'Old conclusion',
      cathReport: 'No intervention',
      labTests: 'Normal',
      notes: 'Existing note\n${echoStudioImportMarker(reportId)}',
    );

    final draft = echoReportToMedicalRecordDraft(
      report: EchoReportPayload.tryParse(reportJson(conclusion: 'Updated conclusion'))!,
      patientId: patientId,
      existing: existing,
    );

    expect(draft.id, existing.id);
    expect(draft.patientId, patientId);
    expect(draft.echo, 'Updated conclusion');
    expect(draft.complaint, existing.complaint);
    expect(draft.pmh, existing.pmh);
    expect(draft.ph, existing.ph);
    expect(draft.examination, existing.examination);
    expect(draft.ecg, existing.ecg);
    expect(draft.cathReport, existing.cathReport);
    expect(draft.labTests, existing.labTests);
    expect(draft.notes, existing.notes);
  });
}
