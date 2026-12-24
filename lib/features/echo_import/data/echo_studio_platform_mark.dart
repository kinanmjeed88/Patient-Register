/// Marks the bundled Echo Studio entry page with the Patient Register platform.
///
/// The Echo page is one bundle served by three hosts: this app on Windows
/// (loopback HTTP server), this app on Android (asset interceptor on a virtual
/// HTTPS host) and no host at all (the standalone Echo Studio, or a plain
/// browser). Only the first two are «Patient Register», and the page has to be
/// able to tell them apart without guessing from the user agent — the Windows
/// WebView reports the very same `browser` platform kind as a plain browser.
///
/// So each host writes `<html … data-patient-register-platform="windows">`
/// respectively `…="android"` into the entry page it serves, BEFORE the app
/// boots. The Echo app reads that mark and nothing else decides the editor
/// layout: the Windows program gets the side rail beside a full-screen sheet,
/// Android keeps the editor it had before it.
///
/// Plain Dart, no Flutter: the injection is a string transformation and is
/// tested as one.
library;

/// Attribute the Echo app reads (see `patientRegisterHost.ts` there).
const String patientRegisterPlatformAttribute =
    'data-patient-register-platform';

/// Value the Windows loopback server writes into the served entry page.
const String patientRegisterPlatformWindows = 'windows';

/// Value the Android asset interceptor writes into the served entry page.
const String patientRegisterPlatformAndroid = 'android';

/// Writes [platform] into the `<html …>` tag of [html].
///
/// Idempotent: a page that already carries the attribute gets its value
/// replaced, so a page that is prepared twice still ends up with one mark. The
/// rest of the document is left exactly as it was — this runs on the shipped
/// `index.html`, which must stay byte-for-byte otherwise.
///
/// Returns [html] unchanged when it has no `<html>` tag at all.
String markPatientRegisterPlatform(String html, {required String platform}) {
  final existing = RegExp(
    '$patientRegisterPlatformAttribute\\s*=\\s*"[^"]*"',
  );
  if (existing.hasMatch(html)) {
    return html.replaceFirst(
      existing,
      '$patientRegisterPlatformAttribute="$platform"',
    );
  }
  final htmlTag = RegExp(r'<html(\s[^>]*)?>', caseSensitive: false);
  final match = htmlTag.firstMatch(html);
  if (match == null) return html;
  final tag = match.group(0)!;
  final selfClosing = tag.endsWith('/>');
  final insertAt = selfClosing ? tag.length - 2 : tag.length - 1;
  final marked =
      '${tag.substring(0, insertAt)} $patientRegisterPlatformAttribute="$platform"'
      '${tag.substring(insertAt)}';
  return html.replaceFirst(htmlTag, marked);
}
