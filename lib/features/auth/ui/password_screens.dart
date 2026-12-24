import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:clinic_app/core/errors.dart';
import 'package:clinic_app/core/strings.dart';
import 'package:clinic_app/core/supabase_client.dart';
import 'package:clinic_app/features/auth/data/auth_repository.dart';
import 'package:clinic_app/features/auth/providers/auth_providers.dart';

String? _newPasswordValidator(String? value) {
  final password = value ?? '';
  if (password.isEmpty) return passwordRequired;
  if (password.length < 6) return errPasswordTooShort;
  return null;
}

String? _confirmationValidator(String? value, String password) {
  if (value == null || value.isEmpty) return passwordRequired;
  if (value != password) return errPasswordMismatch;
  return null;
}

class _PasswordField extends StatelessWidget {
  const _PasswordField({
    required this.controller,
    required this.label,
    required this.validator,
    this.autofillHint,
  });

  final TextEditingController controller;
  final String label;
  final String? Function(String?) validator;
  final String? autofillHint;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      obscureText: true,
      textDirection: TextDirection.ltr,
      autofillHints: autofillHint == null ? const [] : [autofillHint!],
      decoration: InputDecoration(labelText: label),
      validator: validator,
    );
  }
}

/// Admins can change their own password after verifying the current one.
/// Secondary accounts use the recovery screen instead; this route is closed
/// to them even when opened directly.
class ChangePasswordScreen extends ConsumerStatefulWidget {
  const ChangePasswordScreen({super.key});

  @override
  ConsumerState<ChangePasswordScreen> createState() =>
      _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends ConsumerState<ChangePasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirmation = TextEditingController();
  final _reauthentication = TextEditingController();
  bool _saving = false;
  bool _reauthenticationRequired = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirmation.dispose();
    _reauthentication.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _error = null);
    if (!ref.read(accountRoleProvider).isAdmin) {
      setState(() => _error = errNoPermission);
      return;
    }
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_next.text != _confirmation.text) {
      setState(() => _error = errPasswordMismatch);
      return;
    }
    if (_reauthenticationRequired && _reauthentication.text.trim().isEmpty) {
      setState(() => _error = errReauthenticationCodeRequired);
      return;
    }
    setState(() => _saving = true);
    try {
      final repository = ref.read(authRepositoryProvider);
      await repository.changePassword(
        currentPassword: _current.text,
        reauthenticationCode: _reauthenticationRequired
            ? _reauthentication.text.trim()
            : null,
        newPassword: _next.text,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(errPasswordChanged)),
      );
      context.pop();
    } catch (error) {
      if (!mounted) return;
      if (error is AuthOperationException &&
          error.code == 'reauthentication_required') {
        await _requestReauthentication();
        return;
      }
      setState(() {
        _saving = false;
        _error = mapErrorToArabic(error);
        if (error is AuthOperationException &&
            error.code == 'reauthentication_invalid') {
          _reauthenticationRequired = true;
        }
      });
    }
  }

  Future<void> _requestReauthentication() async {
    setState(() => _saving = true);
    try {
      await ref.read(authRepositoryProvider).requestPasswordReauthentication();
      if (!mounted) return;
      setState(() {
        _saving = false;
        _reauthenticationRequired = true;
        _error = errReauthenticationCodeSent;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = mapErrorToArabic(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authUiStateProvider);
    if (authState.roleLoading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }
    if (!authState.role.isAdmin) {
      return Scaffold(
        appBar: AppBar(title: Text(changePasswordTitle)),
        body: Center(child: Text(errNoPermission)),
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(changePasswordTitle)),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _PasswordField(
                    controller: _current,
                    label: currentPasswordLabel,
                    autofillHint: AutofillHints.password,
                    validator: (value) =>
                        value == null || value.isEmpty ? passwordRequired : null,
                  ),
                  const SizedBox(height: 12),
                  _PasswordField(
                    controller: _next,
                    label: newPasswordLabel,
                    autofillHint: AutofillHints.newPassword,
                    validator: _newPasswordValidator,
                  ),
                  const SizedBox(height: 12),
                  _PasswordField(
                    controller: _confirmation,
                    label: confirmPasswordLabel,
                    validator: (value) =>
                        _confirmationValidator(value, _next.text),
                  ),
                  if (_reauthenticationRequired) ...[
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _reauthentication,
                      keyboardType: TextInputType.text,
                      autofillHints: const [AutofillHints.oneTimeCode],
                      decoration: InputDecoration(
                        labelText: reauthenticationCodeLabel,
                      ),
                    ),
                    TextButton(
                      onPressed: _saving ? null : _requestReauthentication,
                      child: Text(sendReauthenticationCodeAction),
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: _saving ? null : _save,
                    child: _saving
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(changePasswordAction),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Public (signed-out) entry point for Supabase's recovery email.
class ForgotPasswordScreen extends ConsumerStatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  ConsumerState<ForgotPasswordScreen> createState() =>
      _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends ConsumerState<ForgotPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  bool _sending = false;
  bool _sent = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => _error = null);
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _sending = true);
    try {
      await ref.read(authRepositoryProvider).sendPasswordReset(_email.text);
      if (!mounted) return;
      setState(() {
        _sending = false;
        _sent = true;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = mapErrorToArabic(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(resetPasswordTitle)),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: _sent
                ? Column(
                    children: [
                      Text(
                        errResetEmailSent,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 20),
                      FilledButton(
                        onPressed: () => context.go('/login'),
                        child: Text(signInAction),
                      ),
                    ],
                  )
                : Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          resetPasswordHint,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 20),
                        TextFormField(
                          controller: _email,
                          keyboardType: TextInputType.emailAddress,
                          textDirection: TextDirection.ltr,
                          autofillHints: const [AutofillHints.email],
                          decoration: InputDecoration(labelText: emailLabel),
                          validator: (value) =>
                              value == null || value.trim().isEmpty
                                  ? emailRequired
                                  : null,
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 12),
                          Text(
                            _error!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ],
                        const SizedBox(height: 20),
                        FilledButton(
                          onPressed: _sending ? null : _send,
                          child: _sending
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2),
                                )
                              : Text(sendResetLinkAction),
                        ),
                        const SizedBox(height: 8),
                        TextButton(
                          onPressed: () => context.go('/login'),
                          child: Text(signInAction),
                        ),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// Destination of the custom-scheme recovery link. Supabase emits
/// passwordRecovery here; the new password is applied to that recovery session.
class ResetPasswordScreen extends ConsumerStatefulWidget {
  const ResetPasswordScreen({super.key});

  @override
  ConsumerState<ResetPasswordScreen> createState() =>
      _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends ConsumerState<ResetPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _next = TextEditingController();
  final _confirmation = TextEditingController();
  final _reauthentication = TextEditingController();
  StreamSubscription<bool>? _recoverySubscription;
  bool _saving = false;
  bool _updated = false;
  bool _reauthenticationRequired = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _recoverySubscription = ClinicSupabase.recoveryEvents.listen((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    unawaited(_recoverySubscription?.cancel());
    _next.dispose();
    _confirmation.dispose();
    _reauthentication.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _error = null);
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_next.text != _confirmation.text) {
      setState(() => _error = errPasswordMismatch);
      return;
    }
    if (_reauthenticationRequired && _reauthentication.text.trim().isEmpty) {
      setState(() => _error = errReauthenticationCodeRequired);
      return;
    }
    setState(() => _saving = true);
    try {
      final repository = ref.read(authRepositoryProvider);
      await repository.changePassword(
        reauthenticationCode: _reauthenticationRequired
            ? _reauthentication.text.trim()
            : null,
        newPassword: _next.text,
      );
      ClinicSupabase.markPasswordRecoveryHandled();
      if (!mounted) return;
      setState(() {
        _saving = false;
        _updated = true;
      });
    } catch (error) {
      if (!mounted) return;
      if (error is AuthOperationException &&
          error.code == 'reauthentication_required') {
        await _requestReauthentication();
        return;
      }
      setState(() {
        _saving = false;
        _error = mapErrorToArabic(error);
        if (error is AuthOperationException &&
            error.code == 'reauthentication_invalid') {
          _reauthenticationRequired = true;
        }
      });
    }
  }

  Future<void> _requestReauthentication() async {
    setState(() => _saving = true);
    try {
      await ref.read(authRepositoryProvider).requestPasswordReauthentication();
      if (!mounted) return;
      setState(() {
        _saving = false;
        _reauthenticationRequired = true;
        _error = errReauthenticationCodeSent;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = mapErrorToArabic(error);
      });
    }
  }

  Future<void> _finish() async {
    ClinicSupabase.markPasswordRecoveryHandled();
    await ref.read(authRepositoryProvider).signOut();
    if (mounted) context.go('/login');
  }

  @override
  Widget build(BuildContext context) {
    final signedIn = ref.read(authRepositoryProvider).isSignedIn &&
        ClinicSupabase.passwordRecoverySessionValid;
    return Scaffold(
      appBar: AppBar(title: Text(resetPasswordTitle)),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: !signedIn && !_updated
                ? Column(
                    children: [
                      Text(
                        passwordRecoveryInvalid,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 20),
                      FilledButton(
                        onPressed: () {
                          ClinicSupabase.markPasswordRecoveryHandled();
                          context.go('/forgot-password');
                        },
                        child: Text(sendResetLinkAction),
                      ),
                    ],
                  )
                : _updated
                    ? Column(
                        children: [
                          Text(
                            errPasswordChanged,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 20),
                          FilledButton(
                            onPressed: _finish,
                            child: Text(signInAction),
                          ),
                        ],
                      )
                    : Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _PasswordField(
                              controller: _next,
                              label: newPasswordLabel,
                              autofillHint: AutofillHints.newPassword,
                              validator: _newPasswordValidator,
                            ),
                            const SizedBox(height: 12),
                            _PasswordField(
                              controller: _confirmation,
                              label: confirmPasswordLabel,
                              validator: (value) =>
                                  _confirmationValidator(value, _next.text),
                            ),
                            if (_reauthenticationRequired) ...[
                              const SizedBox(height: 12),
                              TextFormField(
                                controller: _reauthentication,
                                autofillHints: const [
                                  AutofillHints.oneTimeCode,
                                ],
                                decoration: InputDecoration(
                                  labelText: reauthenticationCodeLabel,
                                ),
                              ),
                              TextButton(
                                onPressed: _saving
                                    ? null
                                    : _requestReauthentication,
                                child: Text(sendReauthenticationCodeAction),
                              ),
                            ],
                            if (_error != null) ...[
                              const SizedBox(height: 12),
                              Text(
                                _error!,
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                            ],
                            const SizedBox(height: 20),
                            FilledButton(
                              onPressed: _saving ? null : _save,
                              child: _saving
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child:
                                          CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  : Text(changePasswordAction),
                            ),
                          ],
                        ),
                      ),
          ),
        ),
      ),
    );
  }
}
