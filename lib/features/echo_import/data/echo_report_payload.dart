class EchoReportPayload {
  const EchoReportPayload({
    required this.id,
    required this.patientName,
    required this.studyDate,
    required this.conclusion,
    this.age = '',
    this.fileNumber = '',
    this.reportText = '',
  });

  final String id;
  final String patientName;
  final DateTime studyDate;
  final String conclusion;
  final String age;
  final String fileNumber;
  final String reportText;

  static EchoReportPayload? tryParse(Object? value) {
    if (value is! Map) return null;
    final report = Map<String, dynamic>.from(value);
    final patientValue = report['patient'];
    if (patientValue is! Map) return null;
    final patient = Map<String, dynamic>.from(patientValue);
    final id = _string(report['id']).trim();
    final name = _string(patient['name']).trim();
    final rawDate = _string(patient['studyDate']).trim();
    final studyDate = DateTime.tryParse(rawDate);
    if (id.isEmpty || name.isEmpty || studyDate == null) return null;

    return EchoReportPayload(
      id: id,
      patientName: name,
      studyDate: DateTime(studyDate.year, studyDate.month, studyDate.day),
      conclusion: _string(report['conclusion']).trim(),
      age: _string(patient['age']).trim(),
      fileNumber: _string(patient['fileNumber']).trim(),
      reportText: _string(report['reportText']).trim(),
    );
  }
}

String _string(Object? value) => value is String ? value : '';
