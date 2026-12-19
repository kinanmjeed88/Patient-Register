import 'package:flutter_test/flutter_test.dart';

import 'package:clinic_app/core/offline/uuid_gen.dart';

void main() {
  test('newUuidV4 produces RFC-4122 version-4 UUIDs', () {
    final a = newUuidV4();
    final b = newUuidV4();
    expect(a, matches(RegExp(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
    expect(a, isNot(b));
  });
}
