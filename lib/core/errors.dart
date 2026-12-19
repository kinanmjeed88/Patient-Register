import 'package:supabase_flutter/supabase_flutter.dart';

// User-facing Arabic messages (spec section 9). Never show raw error text.
const String errUnexpected = 'حدث خطأ غير متوقع. حاول مجدداً';
const String errNoInternet = 'لا يوجد اتصال بالإنترنت';
const String errInvalidCredentials = 'البريد أو كلمة المرور غير صحيحة';
const String errTimeBooked = 'هذا الوقت محجوز مسبقاً';
const String errNoPermission = 'لا تملك صلاحية تنفيذ هذا الإجراء';
const String errHasRelatedData = 'لا يمكن الحذف لوجود بيانات مرتبطة';
const String errAlreadyRegistered = 'هذه البيانات مسجّلة مسبقاً';
const String errInvalidValue = 'قيمة غير صالحة في أحد الحقول';
const String errAppointmentInPast = 'لا يمكن الحجز في وقت ماضٍ';
const String errInvalidTransition = 'لا يمكن تغيير الحالة بهذا الشكل';
const String errAppointmentClosed = 'لا يمكن تعديل موعد منتهٍ';
const String errPhoneInvalid = 'رقم الهاتف غير صالح';

/// Translates any error thrown by Supabase/network layers into a safe Arabic
/// message. Raw error text is never surfaced to the user.
String mapErrorToArabic(Object error) {
  if (error is PostgrestException) return _fromPostgrest(error);
  if (error is AuthException) {
    // A network failure during sign-in throws AuthException too — never
    // blame the password for a connectivity or rate-limit problem.
    if (_looksLikeNetwork(error.message)) return errNoInternet;
    if (error.message == 'Invalid login credentials') {
      return errInvalidCredentials;
    }
    return errUnexpected;
  }
  if (_looksLikeNetwork(error.toString())) return errNoInternet;
  return errUnexpected;
}

String _fromPostgrest(PostgrestException error) {
  switch (error.code) {
    case '23P01':
      return errTimeBooked;
    case '42501':
      return errNoPermission;
    case '23503':
      return errHasRelatedData;
    case '23505':
      return errAlreadyRegistered;
    case '23514':
      return errInvalidValue;
    case 'P0001':
      switch (error.message) {
        case 'appointment_in_past':
          return errAppointmentInPast;
        case 'invalid_status_transition':
          return errInvalidTransition;
        case 'appointment_closed':
          return errAppointmentClosed;
        default:
          return errUnexpected;
      }
    default:
      if (_looksLikeNetwork(error.message)) return errNoInternet;
      return errUnexpected;
  }
}

bool _looksLikeNetwork(String text) {
  const markers = <String>[
    'SocketException',
    'ClientException',
    'Failed to fetch',
    'Failed host lookup',
    'Unable to resolve host',
    'Connection closed',
    'Connection refused',
    'Connection reset',
    'Connection timed out',
    'HandshakeException',
    'Network is unreachable',
    'NetworkException',
    'Internet connection',
  ];
  for (final m in markers) {
    if (text.contains(m)) return true;
  }
  return false;
}

/// `true` when [error] looks like a connectivity problem. The offline layer
/// uses this to fall back to the local cache and to keep writes queued.
bool isLikelyNetworkError(Object error) {
  if (error is AuthException) return _looksLikeNetwork(error.message);
  if (error is PostgrestException) return _looksLikeNetwork(error.message);
  return _looksLikeNetwork(error.toString());
}
