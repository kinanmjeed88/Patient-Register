import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:clinic_app/features/echo_import/data/echo_record_mapper.dart';
import 'package:clinic_app/features/echo_import/data/echo_studio_backup.dart';

void main() {
  test('reads a native Echo Studio backup and its conclusion', () {
    final backup = _backup([
      _report(
        id: '550e8400-e29b-41d4-a716-446655440001',
        name: 'أحمد محمد علي',
        studyDate: '2026-12-18',
        conclusion: 'Normal LV systolic function.',
        age: '58',
        fileNumber: 'E-102',
      ),
    ]);

    final reports = parseEchoStudioImport(
      backup,
      fileName: 'echo-backup.zip',
    );

    expect(reports, hasLength(1));
    expect(reports.single.id, '550e8400-e29b-41d4-a716-446655440001');
    expect(reports.single.patientName, 'أحمد محمد علي');
    expect(reports.single.studyDate, DateTime.utc(2026, 12, 18, 12));
    expect(reports.single.conclusion, 'Normal LV systolic function.');
    expect(reports.single.fileNumber, 'E-102');
  });

  test('reads one exported Echo report JSON', () {
    final bytes = Uint8List.fromList(utf8.encode(jsonEncode(_report(
      id: '550e8400-e29b-41d4-a716-446655440002',
      name: 'Sara Ali',
      studyDate: '2026-12-17',
      conclusion: 'No significant abnormality.',
    ))));

    expect(
      parseEchoStudioImport(bytes, fileName: 'echo-report.json').single.id,
      '550e8400-e29b-41d4-a716-446655440002',
    );
  });

  test('rejects unrelated ZIP files and invalid patient dates', () {
    final unrelated = _zip({'notes.txt': utf8.encode('not a backup')});
    expect(
      () => parseEchoStudioImport(unrelated, fileName: 'other.zip'),
      throwsA(isA<EchoStudioImportException>()),
    );

    final invalidDate = Uint8List.fromList(utf8.encode(jsonEncode(_report(
      id: '550e8400-e29b-41d4-a716-446655440003',
      name: 'Patient Name',
      studyDate: '2026-02-31',
      conclusion: 'Conclusion',
    ))));
    expect(
      () => parseEchoStudioImport(invalidDate, fileName: 'report.json'),
      throwsA(isA<EchoStudioImportException>()),
    );
  });

  test('maps imported conclusions to the selected stable patient UUID', () {
    final report = EchoStudioReport(
      id: '550e8400-e29b-41d4-a716-446655440004',
      patientName: 'أحمد محمد علي',
      age: '58',
      fileNumber: 'E-102',
      studyDate: DateTime.utc(2026, 12, 18, 12),
      conclusion: 'Normal LV systolic function.',
    );
    const patientId = 'a15d38e4-a2d4-4a11-9b31-1d9e6e2c4f00';

    final draft = echoReportToMedicalRecordDraft(
      report: report,
      patientId: patientId,
    );

    expect(draft.patientId, patientId);
    expect(draft.visitDate, report.studyDate);
    expect(draft.echo, report.conclusion);
    expect(draft.notes, echoStudioImportMarker(report.id));
  });

  test('normalizes names only for candidate search and stores stable import ids',
      () {
    expect(
      normalizeEchoPatientName('أحمد  علي'),
      normalizeEchoPatientName('احمد علي'),
    );
    expect(
      recordHasEchoStudioImport(
        'other note\n${echoStudioImportMarker('report-001')}',
        'report-001',
      ),
      isTrue,
    );
    expect(
      recordHasEchoStudioImport(
        echoStudioImportMarker('report-001'),
        'report-002',
      ),
      isFalse,
    );
  });
}

Uint8List _backup(List<Map<String, Object?>> reports) {
  final entries = <String, List<int>>{};
  final paths = <String>[];
  for (var i = 0; i < reports.length; i++) {
    final path = 'Patient/2026/12/report-$i.json';
    paths.add(path);
    entries[path] = utf8.encode(jsonEncode(reports[i]));
  }
  entries['manifest.json'] = utf8.encode(jsonEncode({
    'format': echoStudioBackupFormat,
    'version': 1,
    'schemaVersion': 3,
    'createdAt': '2026-12-20T12:00:00.000Z',
    'appVersion': '1.0.19',
    'reportCount': reports.length,
    'settings': {'values': <String, Object?>{}},
    'files': paths,
  }));
  return _zip(entries);
}

Map<String, Object?> _report({
  required String id,
  required String name,
  required String studyDate,
  required String conclusion,
  String age = '',
  String fileNumber = '',
}) => {
      'id': id,
      'schemaVersion': 3,
      'boxHeights': null,
      'patient': {
        'name': name,
        'age': age,
        'referredBy': '',
        'studyDate': studyDate,
        'fileNumber': fileNumber,
      },
      'filterId': 'adult-general',
      'findings': <Object?>[],
      'reportText': '',
      'conclusion': conclusion,
      'narrativeFormat': null,
      'createdAt': '2026-12-18T10:00:00.000Z',
      'updatedAt': '2026-12-18T10:00:00.000Z',
    };

Uint8List _zip(Map<String, List<int>> entries) {
  final archive = Archive();
  for (final entry in entries.entries) {
    archive.addFile(ArchiveFile(entry.key, entry.value.length, entry.value));
  }
  return Uint8List.fromList(ZipEncoder().encode(archive)!);
}
