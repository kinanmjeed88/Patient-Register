import 'package:clinic_app/features/echo_import/data/echo_studio_platform_mark.dart';
import 'package:flutter_test/flutter_test.dart';

/// The mark that tells the Echo app which Patient Register program serves it.
///
/// Pure Dart, so the injection is verified as the string transformation it is —
/// no WebView, no asset bundle, no platform channel.
void main() {
  group('markPatientRegisterPlatform', () {
    test('adds the mark to the html tag the shipped entry page has', () {
      const page = '<!DOCTYPE html>\n<html lang="en" dir="ltr">\n  <head></head>\n</html>\n';

      final marked = markPatientRegisterPlatform(
        page,
        platform: patientRegisterPlatformWindows,
      );

      expect(
        marked,
        contains('<html lang="en" dir="ltr" data-patient-register-platform="windows">'),
      );
      // Nothing else about the page changes.
      expect(marked.replaceFirst(' data-patient-register-platform="windows"', ''), page);
    });

    test('adds the mark to a bare html tag too', () {
      expect(
        markPatientRegisterPlatform('<html><body></body></html>', platform: 'android'),
        '<html data-patient-register-platform="android"><body></body></html>',
      );
    });

    test('replaces an existing mark instead of adding a second one', () {
      const page = '<html lang="en" data-patient-register-platform="android" dir="ltr"></html>';

      final marked = markPatientRegisterPlatform(page, platform: patientRegisterPlatformWindows);

      expect(marked, contains('data-patient-register-platform="windows"'));
      expect(marked, isNot(contains('android')));
      expect(
        RegExp(patientRegisterPlatformAttribute).allMatches(marked).length,
        1,
        reason: 'one page carries exactly one mark',
      );
    });

    test('is idempotent, so a page prepared twice still has one mark', () {
      const page = '<html lang="en" dir="ltr"></html>';

      final once = markPatientRegisterPlatform(page, platform: patientRegisterPlatformAndroid);
      final twice = markPatientRegisterPlatform(once, platform: patientRegisterPlatformAndroid);

      expect(twice, once);
    });

    test('leaves a page without an html tag untouched', () {
      expect(markPatientRegisterPlatform('<div></div>', platform: 'windows'), '<div></div>');
    });

    test('keeps Arabic and every other byte of the page intact', () {
      const page = '<html lang="ar" dir="rtl"><body>تقرير</body></html>';

      final marked = markPatientRegisterPlatform(page, platform: 'android');

      expect(marked, contains('<body>تقرير</body>'));
      expect(marked, contains('data-patient-register-platform="android"'));
    });

    test('names the two platforms exactly as the Echo app reads them', () {
      // `patientRegisterHost.ts` in the Echo bundle compares against these
      // literal values; a rename here would silently drop the Windows rail.
      expect(patientRegisterPlatformAttribute, 'data-patient-register-platform');
      expect(patientRegisterPlatformWindows, 'windows');
      expect(patientRegisterPlatformAndroid, 'android');
    });
  });
}
