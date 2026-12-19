import 'dart:math';

/// RFC 4122 version-4 UUID using `Random.secure` (no extra package needed).
///
/// Used for client-generated row ids so records created while offline can be
/// referenced by queued writes (appointments of a not-yet-synced patient).
String newUuidV4() {
  final rng = Random.secure();
  final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
  // Mark as version 4 (variant 10).
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;

  String hex(int start, int end) => bytes
      .sublist(start, end)
      .map((b) => b.toRadixString(16).padLeft(2, '0'))
      .join();

  return '${hex(0, 4)}-${hex(4, 6)}-${hex(6, 8)}-${hex(8, 10)}-${hex(10, 16)}';
}
