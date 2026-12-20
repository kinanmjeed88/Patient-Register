import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// Echo Report Studio backup format written by its `createBackupArchive`.
const String echoStudioBackupFormat = 'echo-report-studio-backup';
const int _supportedBackupVersion = 1;
const int _supportedSchemaVersion = 3;
const int _maxArchiveBytes = 32 * 1024 * 1024;
const int _maxReports = 500;
const int _maxReportJsonBytes = 2 * 1024 * 1024;
const int _maxConclusionCharacters = 50 * 1024;

/// The identity and clinical conclusion needed by the receiver.
class EchoStudioReport {
  const EchoStudioReport({
    required this.id,
    required this.patientName,
    required this.studyDate,
    required this.conclusion,
    this.age = '',
    this.fileNumber = '',
  });

  final String id;
  final String patientName;
  final String age;
  final String fileNumber;
  final DateTime studyDate;
  final String conclusion;

  bool get hasConclusion => conclusion.trim().isNotEmpty;
}

class EchoStudioImportException implements Exception {
  const EchoStudioImportException(this.code);

  /// Stable, non-sensitive reason key; UI maps this to localized copy.
  final String code;

  @override
  String toString() => 'EchoStudioImportException($code)';
}

/// Reads either an Echo Studio backup ZIP or a single exported report JSON.
/// The archive is inspected in memory only; no archive paths are written to disk.
List<EchoStudioReport> parseEchoStudioImport(
  Uint8List bytes, {
  required String fileName,
}) {
  if (bytes.isEmpty) throw const EchoStudioImportException('empty');
  if (bytes.length > _maxArchiveBytes) {
    throw const EchoStudioImportException('too_large');
  }

  final lowerName = fileName.toLowerCase();
  if (lowerName.endsWith('.json')) {
    try {
      final value = jsonDecode(utf8.decode(bytes));
      final report = _parseReport(value);
      if (report == null) {
        throw const EchoStudioImportException('invalid_report');
      }
      return [report];
    } on EchoStudioImportException {
      rethrow;
    } on Object {
      throw const EchoStudioImportException('invalid_json');
    }
  }

  if (!lowerName.endsWith('.zip')) {
    throw const EchoStudioImportException('unsupported_file');
  }

  _preflightZip(bytes);
  Archive archive;
  try {
    archive = ZipDecoder().decodeBytes(bytes, verify: true);
  } on Object {
    throw const EchoStudioImportException('corrupt_archive');
  }

  final byName = <String, ArchiveFile>{};
  for (final file in archive.files) {
    if (!file.isFile) continue;
    if (byName.containsKey(file.name)) {
      throw const EchoStudioImportException('invalid_manifest');
    }
    byName[file.name] = file;
  }
  final manifestFile = byName['manifest.json'];
  if (manifestFile == null) {
    throw const EchoStudioImportException('not_echo_backup');
  }

  final manifestBytes = _fileBytes(manifestFile, maxBytes: 256 * 1024);
  final dynamic manifest;
  try {
    manifest = jsonDecode(utf8.decode(manifestBytes));
  } on Object {
    throw const EchoStudioImportException('invalid_manifest');
  }
  if (manifest is! Map<String, dynamic> ||
      manifest['format'] != echoStudioBackupFormat) {
    throw const EchoStudioImportException('not_echo_backup');
  }

  final backupVersion = manifest['version'];
  final schemaVersion = manifest['schemaVersion'];
  if (backupVersion is! int ||
      backupVersion < 1 ||
      backupVersion > _supportedBackupVersion ||
      schemaVersion is! int ||
      schemaVersion < 1 ||
      schemaVersion > _supportedSchemaVersion) {
    throw const EchoStudioImportException('unsupported_version');
  }

  final files = manifest['files'];
  if (files is! List || files.isEmpty || files.length > _maxReports) {
    throw const EchoStudioImportException('invalid_manifest');
  }

  final reports = <EchoStudioReport>[];
  final ids = <String>{};
  var totalBytes = 0;
  for (final pathValue in files) {
    if (pathValue is! String || !_isSafeArchivePath(pathValue)) {
      throw const EchoStudioImportException('invalid_manifest');
    }
    final reportFile = byName[pathValue];
    if (reportFile == null) {
      throw const EchoStudioImportException('missing_report');
    }
    if (reportFile.size > _maxReportJsonBytes) {
      throw const EchoStudioImportException('report_too_large');
    }
    totalBytes += reportFile.size;
    if (totalBytes > _maxArchiveBytes) {
      throw const EchoStudioImportException('too_large');
    }

    final dynamic json;
    try {
      json = jsonDecode(utf8.decode(_fileBytes(
        reportFile,
        maxBytes: _maxReportJsonBytes,
      )));
    } on EchoStudioImportException {
      rethrow;
    } on Object {
      throw const EchoStudioImportException('invalid_report');
    }
    final report = _parseReport(json);
    if (report == null) {
      throw const EchoStudioImportException('invalid_report');
    }
    if (!ids.add(report.id)) {
      throw const EchoStudioImportException('duplicate_report_id');
    }
    reports.add(report);
  }
  return reports;
}

/// Check the ZIP central directory before inflating any entry. This caps both
/// entry count and declared uncompressed size, preventing a tiny ZIP bomb from
/// allocating unbounded memory during decoding.
void _preflightZip(Uint8List bytes) {
  const eocdSignature = 0x06054b50;
  const centralSignature = 0x02014b50;
  const minEocdLength = 22;
  const maxZipComment = 0xffff;
  if (bytes.length < minEocdLength) {
    throw const EchoStudioImportException('corrupt_archive');
  }
  final data = ByteData.sublistView(bytes);
  final searchStart = bytes.length - minEocdLength - maxZipComment;
  var eocdOffset = -1;
  for (var i = bytes.length - minEocdLength;
      i >= (searchStart < 0 ? 0 : searchStart);
      i--) {
    if (data.getUint32(i, Endian.little) == eocdSignature) {
      final commentLength = data.getUint16(i + 20, Endian.little);
      if (i + minEocdLength + commentLength == bytes.length) {
        eocdOffset = i;
        break;
      }
    }
  }
  if (eocdOffset < 0) {
    throw const EchoStudioImportException('corrupt_archive');
  }

  final diskNumber = data.getUint16(eocdOffset + 4, Endian.little);
  final centralDisk = data.getUint16(eocdOffset + 6, Endian.little);
  final entriesOnDisk = data.getUint16(eocdOffset + 8, Endian.little);
  final entryCount = data.getUint16(eocdOffset + 10, Endian.little);
  final centralSize = data.getUint32(eocdOffset + 12, Endian.little);
  final centralOffset = data.getUint32(eocdOffset + 16, Endian.little);
  if (diskNumber != 0 ||
      centralDisk != 0 ||
      entriesOnDisk != entryCount ||
      entryCount == 0 ||
      entryCount > _maxReports + 32 ||
      centralOffset + centralSize > eocdOffset) {
    throw const EchoStudioImportException('corrupt_archive');
  }

  var cursor = centralOffset;
  var uncompressedTotal = 0;
  for (var i = 0; i < entryCount; i++) {
    if (cursor + 46 > eocdOffset ||
        data.getUint32(cursor, Endian.little) != centralSignature) {
      throw const EchoStudioImportException('corrupt_archive');
    }
    final flags = data.getUint16(cursor + 8, Endian.little);
    final method = data.getUint16(cursor + 10, Endian.little);
    final compressedSize = data.getUint32(cursor + 20, Endian.little);
    final uncompressedSize = data.getUint32(cursor + 24, Endian.little);
    final nameLength = data.getUint16(cursor + 28, Endian.little);
    final extraLength = data.getUint16(cursor + 30, Endian.little);
    final commentLength = data.getUint16(cursor + 32, Endian.little);
    final next = cursor + 46 + nameLength + extraLength + commentLength;
    if (next > eocdOffset ||
        compressedSize == 0xffffffff ||
        uncompressedSize == 0xffffffff ||
        (flags & 1) != 0 ||
        (method != 0 && method != 8)) {
      throw const EchoStudioImportException('corrupt_archive');
    }
    if (uncompressedSize > _maxReportJsonBytes) {
      throw const EchoStudioImportException('report_too_large');
    }
    uncompressedTotal += uncompressedSize;
    if (uncompressedTotal > _maxArchiveBytes) {
      throw const EchoStudioImportException('too_large');
    }
    cursor = next;
  }
  if (cursor != centralOffset + centralSize) {
    throw const EchoStudioImportException('corrupt_archive');
  }
}

bool _isSafeArchivePath(String path) {
  if (path.isEmpty || path.startsWith('/') || path.contains('\\')) return false;
  return path.split('/').every((part) => part.isNotEmpty && part != '.' && part != '..');
}

Uint8List _fileBytes(ArchiveFile file, {required int maxBytes}) {
  if (file.size < 0 || file.size > maxBytes) {
    throw const EchoStudioImportException('report_too_large');
  }
  final content = file.content;
  if (content is! List<int> || content.length > maxBytes) {
    throw const EchoStudioImportException('invalid_report');
  }
  return Uint8List.fromList(content);
}

EchoStudioReport? _parseReport(dynamic input) {
  if (input is! Map<String, dynamic>) return null;
  final id = _asString(input['id']).trim();
  final patient = input['patient'];
  if (!_isUuid(id) || patient is! Map<String, dynamic>) return null;
  final name = _asString(patient['name']).trim();
  final dateValue = _asString(patient['studyDate']).trim();
  final conclusion = _asString(input['conclusion']).trim();
  if (name.length < 2 ||
      name.length > 300 ||
      conclusion.length > _maxConclusionCharacters ||
      !_isValidDate(dateValue)) {
    return null;
  }

  final date = DateTime.tryParse(dateValue);
  if (date == null) return null;
  return EchoStudioReport(
    id: id,
    patientName: name,
    age: _asString(patient['age']).trim(),
    fileNumber: _asString(patient['fileNumber']).trim(),
    studyDate: DateTime.utc(date.year, date.month, date.day, 12),
    conclusion: conclusion,
  );
}

bool _isValidDate(String value) {
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) return false;
  final parsed = DateTime.tryParse(value);
  return parsed != null &&
      parsed.year.toString().padLeft(4, '0') == value.substring(0, 4) &&
      parsed.month.toString().padLeft(2, '0') == value.substring(5, 7) &&
      parsed.day.toString().padLeft(2, '0') == value.substring(8, 10);
}

bool _isUuid(String value) => RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
    ).hasMatch(value);

String _asString(Object? value) {
  if (value is String) return value;
  if (value is num && value.isFinite) return value.toString();
  return '';
}

/// Persistent source marker used to prevent importing the same Echo report
/// twice, including after the offline write queue syncs to Supabase.
String echoStudioImportMarker(String reportId) =>
    '[echo-report-studio:$reportId]';

bool recordHasEchoStudioImport(String? notes, String reportId) =>
    (notes ?? '').split('\n').any((line) => line.trim() == echoStudioImportMarker(reportId));

/// Name normalization follows the Echo Studio archive grouping rules while
/// keeping the application patient UUID as the actual record relationship.
String normalizeEchoPatientName(String value) => value
    .replaceAll(RegExp(r'[\u064B-\u065F\u0670\u06D6-\u06ED]'), '')
    .replaceAll('\u0640', '')
    .replaceAll('أ', 'ا')
    .replaceAll('إ', 'ا')
    .replaceAll('آ', 'ا')
    .replaceAll('ى', 'ي')
    .replaceAll('ة', 'ه')
    .replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim()
    .toLowerCase();
