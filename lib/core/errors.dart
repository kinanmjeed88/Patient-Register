import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:clinic_app/core/settings.dart';

// User-facing messages (spec section 9). Never show raw error text.
String get errUnexpected => tr('حدث خطأ غير متوقع. حاول مجدداً', 'Something went wrong. Please try again');
String get errNoInternet => tr('لا يوجد اتصال بالإنترنت', 'No internet connection');
String get errInvalidCredentials => tr('البريد أو كلمة المرور غير صحيحة', 'Invalid email or password');
String get errTimeBooked => tr('هذا الوقت محجوز مسبقاً', 'This time slot is already booked');
String get errNoPermission => tr('لا تملك صلاحية تنفيذ هذا الإجراء', 'You do not have permission for this action');
String get errHasRelatedData => tr('لا يمكن الحذف لوجود بيانات مرتبطة', 'Cannot delete: related data exists');
String get errAlreadyRegistered => tr('هذه البيانات مسجّلة مسبقاً', 'This data already exists');
String get errInvalidValue => tr('قيمة غير صالحة في أحد الحقول', 'Invalid value in one of the fields');
String get errAppointmentInPast => tr('لا يمكن الحجز في وقت ماضٍ', 'Cannot book in the past');
String get errInvalidTransition => tr('لا يمكن تغيير الحالة بهذا الشكل', 'Invalid status change');
String get errAppointmentClosed => tr('لا يمكن تعديل موعد منتهٍ', 'Cannot modify a closed appointment');
String get errPhoneInvalid => tr('رقم الهاتف غير صالح', 'Invalid phone number');
String get errPasswordMismatch => tr('كلمتا المرور غير متطابقتين', 'Passwords do not match');
String get errPasswordTooShort => tr('كلمة المرور يجب أن تكون 6 أحرف على الأقل', 'Password must be at least 6 characters');
String get errPasswordChanged => tr('تم تغيير كلمة المرور بنجاح', 'Password changed successfully');
String get errPasswordSame => tr('كلمة المرور الجديدة يجب أن تختلف عن الحالية', 'The new password must differ from the current one');
String get errReauthenticationRequired => tr('يتطلب تغيير كلمة المرور رمز إعادة تحقق. سنرسل رمزاً إلى بريدك', 'Changing your password requires a reauthentication code. We will send one to your email');
String get errReauthenticationCodeRequired => tr('أدخل رمز إعادة التحقق من بريدك', 'Enter the reauthentication code from your email');
String get errReauthenticationCodeSent => tr('تم إرسال رمز إعادة التحقق إلى بريدك', 'A reauthentication code was sent to your email');
String get errReauthenticationInvalid => tr('رمز إعادة التحقق غير صالح أو منتهي. اطلب رمزاً جديداً', 'The reauthentication code is invalid or expired. Request a new one');
String get errResetEmailSent => tr('تم إرسال رابط استعادة كلمة المرور إلى بريدك', 'Password reset link sent to your email');
String get errAccountCreated => tr('تم إنشاء الحساب الثانوي بنجاح', 'Secondary account created successfully');
String get errRoleUnavailable => tr('تعذّر التحقق من صلاحيات الحساب. سجّل الدخول مجدداً', 'Could not verify account permissions. Please sign in again');
String get errAccountNotFound => tr('الحساب غير موجود أو ليس حساباً ثانوياً', 'Account not found or not a secondary account');

/// Safe, machine-readable failures returned by auth/Edge Function operations.
/// Raw Supabase responses are never shown to the user.
class AuthOperationException implements Exception {
  const AuthOperationException(this.code);

  final String code;

  @override
  String toString() => 'AuthOperationException($code)';
}

/// Translates any error thrown by Supabase/network layers into a safe Arabic
/// message. Raw error text is never surfaced to the user.
String mapErrorToArabic(Object error) {
  if (error is AuthOperationException) {
    switch (error.code) {
      case 'email_exists':
        return errAlreadyRegistered;
      case 'invalid_email':
      case 'invalid_permissions':
        return errInvalidValue;
      case 'account_permission_denied':
      case 'not_admin':
        return errNoPermission;
      case 'weak_password':
        return errPasswordTooShort;
      case 'account_not_found':
        return errAccountNotFound;
      case 'not_signed_in':
        return errInvalidCredentials;
      case 'role_unavailable':
        return errRoleUnavailable;
      case 'password_mismatch':
        return errPasswordMismatch;
      case 'password_same':
        return errPasswordSame;
      case 'reauthentication_required':
        return errReauthenticationRequired;
      case 'reauthentication_code_required':
        return errReauthenticationCodeRequired;
      case 'reauthentication_code_sent':
        return errReauthenticationCodeSent;
      case 'reauthentication_invalid':
        return errReauthenticationInvalid;
      default:
        return errUnexpected;
    }
  }
  if (error is PostgrestException) return _fromPostgrest(error);
  if (error is AuthException) {
    // A network failure during sign-in throws AuthException too — never
    // blame the password for a connectivity or rate-limit problem.
    if (_looksLikeNetwork(error.message)) return errNoInternet;
    switch (error.code) {
      case 'invalid_credentials':
        return errInvalidCredentials;
      case 'weak_password':
        return errPasswordTooShort;
      case 'same_password':
        return errPasswordSame;
      case 'reauthentication_needed':
      case 'reauth_nonce_missing':
        return errReauthenticationRequired;
      case 'reauthentication_not_valid':
      case 'otp_expired':
        return errReauthenticationInvalid;
      default:
        if (error.message == 'Invalid login credentials') {
          return errInvalidCredentials;
        }
        return errUnexpected;
    }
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
        case 'account_permission_denied':
          return errNoPermission;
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
