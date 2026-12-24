import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:clinic_app/core/errors.dart';
import 'package:clinic_app/core/strings.dart';
import 'package:clinic_app/features/auth/data/auth_repository.dart';
import 'package:clinic_app/features/auth/providers/auth_providers.dart';

/// Admin-only account creation. The Edge Function, not this screen, is the
/// authority that verifies the caller and assigns the secondary role.
class AccountManagementScreen extends ConsumerStatefulWidget {
  const AccountManagementScreen({super.key});

  @override
  ConsumerState<AccountManagementScreen> createState() =>
      _AccountManagementScreenState();
}

class _AccountManagementScreenState
    extends ConsumerState<AccountManagementScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  bool _saving = false;
  bool _created = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    setState(() => _error = null);
    final role = ref.read(accountRoleProvider);
    if (!role.canManageAccounts) {
      setState(() => _error = errNoPermission);
      return;
    }
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_password.text.length < 6) {
      setState(() => _error = errPasswordTooShort);
      return;
    }
    if (_password.text != _confirmation.text) {
      setState(() => _error = errPasswordMismatch);
      return;
    }
    setState(() => _saving = true);
    try {
      await ref.read(authRepositoryProvider).createSecondaryAccount(
            email: _email.text,
            password: _password.text,
          );
      if (!mounted) return;
      setState(() {
        _saving = false;
        _created = true;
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
    final role = ref.watch(accountRoleProvider);
    if (!role.canManageAccounts) {
      return Center(child: Text(errNoPermission));
    }
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: _created
              ? Column(
                  children: [
                    Text(
                      errAccountCreated,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () => setState(() {
                        _created = false;
                        _email.clear();
                        _password.clear();
                        _confirmation.clear();
                      }),
                      child: Text(addSecondaryAccount),
                    ),
                  ],
                )
              : Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        accountsTitle,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        secondaryPermissionsHint,
                        style: Theme.of(context).textTheme.bodyMedium,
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
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _password,
                        obscureText: true,
                        textDirection: TextDirection.ltr,
                        autofillHints: const [AutofillHints.newPassword],
                        decoration: InputDecoration(labelText: passwordLabel),
                        validator: (value) => value == null || value.isEmpty
                            ? passwordRequired
                            : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _confirmation,
                        obscureText: true,
                        textDirection: TextDirection.ltr,
                        decoration:
                            InputDecoration(labelText: confirmPasswordLabel),
                        validator: (value) => value == null || value.isEmpty
                            ? passwordRequired
                            : null,
                      ),
                      const SizedBox(height: 12),
                      Chip(
                        label: Text(secondaryRoleLabel),
                        avatar: const Icon(Icons.admin_panel_settings_outlined),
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
                        onPressed: _saving ? null : _create,
                        child: _saving
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : Text(createAccountAction),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}
