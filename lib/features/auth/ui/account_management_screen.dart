import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:clinic_app/core/errors.dart';
import 'package:clinic_app/core/strings.dart';
import 'package:clinic_app/features/auth/data/auth_repository.dart';
import 'package:clinic_app/features/auth/providers/auth_providers.dart';

/// Admin-only account creation and secondary-account management. The Edge
/// Function, not this screen, is the authority for every privileged operation.
class AccountManagementScreen extends ConsumerStatefulWidget {
  const AccountManagementScreen({super.key});

  @override
  ConsumerState<AccountManagementScreen> createState() =>
      _AccountManagementScreenState();
}

class _AccountManagementScreenState
    extends ConsumerState<AccountManagementScreen> {
  final _formKey = GlobalKey<FormState>();
  final _accountsKey = GlobalKey<_SecondaryAccountsPanelState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  bool _editPatients = true;
  bool _deletePatients = false;
  bool _manageAppointments = false;
  bool _saving = false;
  bool _created = false;
  String? _error;

  AccountPermissions get _selectedPermissions => AccountPermissions(
        canEditPatients: _editPatients,
        canDeletePatients: _deletePatients,
        canManageAppointments: _manageAppointments,
      );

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
            permissions: _selectedPermissions,
          );
      if (!mounted) return;
      setState(() {
        _saving = false;
        _created = true;
      });
      unawaited(_accountsKey.currentState?.reload());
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
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                accountsTitle,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 20),
              _created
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
                        _editPatients = true;
                        _deletePatients = false;
                        _manageAppointments = false;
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
                      const SizedBox(height: 16),
                      SecondaryPermissionsEditor(
                        value: _selectedPermissions,
                        onChanged: (value) => setState(() {
                          _editPatients = value.canEditPatients;
                          _deletePatients = value.canDeletePatients;
                          _manageAppointments = value.canManageAppointments;
                        }),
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
              const Divider(height: 32),
              SecondaryAccountsPanel(key: _accountsKey),
            ],
          ),
        ),
      ),
    );
  }
}

/// Loads and displays only the safe account fields returned by the server.
class SecondaryAccountsPanel extends ConsumerStatefulWidget {
  const SecondaryAccountsPanel({super.key});

  @override
  ConsumerState<SecondaryAccountsPanel> createState() =>
      _SecondaryAccountsPanelState();
}

class _SecondaryAccountsPanelState
    extends ConsumerState<SecondaryAccountsPanel> {
  List<SecondaryAccount> _accounts = const [];
  bool _loading = false;
  String? _busyUserId;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ref.read(accountRoleProvider).canManageAccounts) {
        unawaited(reload());
      }
    });
  }

  Future<void> reload() async {
    if (!mounted || !ref.read(accountRoleProvider).canManageAccounts) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final accounts =
          await ref.read(authRepositoryProvider).listSecondaryAccounts();
      if (!mounted) return;
      setState(() {
        _accounts = accounts;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = mapErrorToArabic(error);
      });
    }
  }

  Future<void> _editPermissions(SecondaryAccount account) async {
    if (_busyUserId != null) return;
    final permissions = await showDialog<AccountPermissions>(
      context: context,
      builder: (dialogContext) =>
          _EditSecondaryPermissionsDialog(account: account),
    );
    if (permissions == null || !mounted) return;
    if (!ref.read(accountRoleProvider).canManageAccounts) {
      setState(() => _error = errNoPermission);
      return;
    }
    setState(() {
      _busyUserId = account.id;
      _error = null;
    });
    try {
      await ref.read(authRepositoryProvider).updateSecondaryAccountPermissions(
            userId: account.id,
            permissions: permissions,
          );
      if (!mounted) return;
      await reload();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(errPermissionsUpdated)),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = mapErrorToArabic(error));
    } finally {
      if (mounted) setState(() => _busyUserId = null);
    }
  }

  Future<void> _resetPassword(SecondaryAccount account) async {
    if (_busyUserId != null) return;
    final password = await showDialog<String>(
      context: context,
      builder: (dialogContext) =>
          _ResetSecondaryPasswordDialog(account: account),
    );
    if (password == null || !mounted) return;
    if (!ref.read(accountRoleProvider).canManageAccounts) {
      setState(() => _error = errNoPermission);
      return;
    }
    setState(() {
      _busyUserId = account.id;
      _error = null;
    });
    try {
      await ref.read(authRepositoryProvider).updateSecondaryAccountPassword(
            userId: account.id,
            newPassword: password,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(errPasswordChanged)),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = mapErrorToArabic(error));
    } finally {
      if (mounted) setState(() => _busyUserId = null);
    }
  }

  Future<void> _delete(SecondaryAccount account) async {
    if (_busyUserId != null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(deleteSecondaryAccount),
        content: Text('${account.email}\n\n$deleteSecondaryAccountConfirm'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(deleteSecondaryAccount),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    if (!ref.read(accountRoleProvider).canManageAccounts) {
      setState(() => _error = errNoPermission);
      return;
    }
    setState(() {
      _busyUserId = account.id;
      _error = null;
    });
    try {
      await ref.read(authRepositoryProvider).deleteSecondaryAccount(account.id);
      if (!mounted) return;
      await reload();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(errAccountDeleted)),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = mapErrorToArabic(error));
    } finally {
      if (mounted) setState(() => _busyUserId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(accountRoleProvider).canManageAccounts) {
      return Text(errNoPermission);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                secondaryAccountsListTitle,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            IconButton(
              tooltip: retry,
              icon: const Icon(Icons.refresh),
              onPressed: _loading ? null : reload,
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (_error != null) ...[
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
          const SizedBox(height: 8),
        ],
        if (_loading)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_accounts.isEmpty)
          Text(noSecondaryAccounts)
        else
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: _accounts.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final account = _accounts[index];
              final busy = _busyUserId == account.id;
              return ListTile(
                title: Text(
                  account.email.isEmpty ? account.id : account.email,
                  textDirection: TextDirection.ltr,
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(account.id, textDirection: TextDirection.ltr),
                    Text(_secondaryPermissionsSummary(account.permissions)),
                  ],
                ),
                trailing: busy
                    ? const SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : PopupMenuButton<String>(
                        tooltip: accountActions,
                        onSelected: (action) {
                          if (action == 'edit_permissions') {
                            unawaited(_editPermissions(account));
                          } else if (action == 'reset_password') {
                            unawaited(_resetPassword(account));
                          } else if (action == 'delete') {
                            unawaited(_delete(account));
                          }
                        },
                        itemBuilder: (context) => [
                          PopupMenuItem<String>(
                            value: 'edit_permissions',
                            child: Text(editAccountPermissions),
                          ),
                          PopupMenuItem<String>(
                            value: 'reset_password',
                            child: Text(changePasswordTitle),
                          ),
                          PopupMenuItem<String>(
                            value: 'delete',
                            child: Text(deleteSecondaryAccount),
                          ),
                        ],
                      ),
              );
            },
          ),
      ],
    );
  }
}

String _secondaryPermissionsSummary(AccountPermissions permissions) {
  final labels = <String>[
    if (permissions.canEditPatients) permissionEditPatient,
    if (permissions.canDeletePatients) permissionDeletePatient,
    if (permissions.canManageAppointments) permissionManageAppointments,
  ];
  return labels.isEmpty ? noAdditionalPermissions : labels.join(' · ');
}

/// Independent permission switches shared by account creation and editing.
class SecondaryPermissionsEditor extends StatelessWidget {
  const SecondaryPermissionsEditor({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final AccountPermissions value;
  final ValueChanged<AccountPermissions> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          secondaryPermissionsTitle,
          style: Theme.of(context).textTheme.titleSmall,
        ),
        CheckboxListTile(
          dense: true,
          value: value.canEditPatients,
          onChanged: (checked) => onChanged(
            value.copyWith(canEditPatients: checked ?? false),
          ),
          title: Text(permissionEditPatient),
          subtitle: Text(permissionEditPatientHint),
          controlAffinity: ListTileControlAffinity.leading,
        ),
        CheckboxListTile(
          dense: true,
          value: value.canDeletePatients,
          onChanged: (checked) => onChanged(
            value.copyWith(canDeletePatients: checked ?? false),
          ),
          title: Text(permissionDeletePatient),
          subtitle: Text(permissionDeletePatientHint),
          controlAffinity: ListTileControlAffinity.leading,
        ),
        CheckboxListTile(
          dense: true,
          value: value.canManageAppointments,
          onChanged: (checked) => onChanged(
            value.copyWith(canManageAppointments: checked ?? false),
          ),
          title: Text(permissionManageAppointments),
          subtitle: Text(permissionManageAppointmentsHint),
          controlAffinity: ListTileControlAffinity.leading,
        ),
      ],
    );
  }
}

class _EditSecondaryPermissionsDialog extends StatefulWidget {
  const _EditSecondaryPermissionsDialog({required this.account});

  final SecondaryAccount account;

  @override
  State<_EditSecondaryPermissionsDialog> createState() =>
      _EditSecondaryPermissionsDialogState();
}

class _EditSecondaryPermissionsDialogState
    extends State<_EditSecondaryPermissionsDialog> {
  late AccountPermissions _permissions;

  @override
  void initState() {
    super.initState();
    _permissions = widget.account.permissions;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(editAccountPermissions),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.account.email, textDirection: TextDirection.ltr),
            const SizedBox(height: 12),
            SecondaryPermissionsEditor(
              value: _permissions,
              onChanged: (value) => setState(() => _permissions = value),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_permissions),
          child: Text(savePermissionsAction),
        ),
      ],
    );
  }
}

class _ResetSecondaryPasswordDialog extends StatefulWidget {
  const _ResetSecondaryPasswordDialog({required this.account});

  final SecondaryAccount account;

  @override
  State<_ResetSecondaryPasswordDialog> createState() =>
      _ResetSecondaryPasswordDialogState();
}

class _ResetSecondaryPasswordDialogState
    extends State<_ResetSecondaryPasswordDialog> {
  final _formKey = GlobalKey<FormState>();
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_password.text.length < 6) {
      setState(() => _error = errPasswordTooShort);
      return;
    }
    if (_password.text != _confirmation.text) {
      setState(() => _error = errPasswordMismatch);
      return;
    }
    Navigator.of(context).pop(_password.text);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(changePasswordTitle),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.account.email, textDirection: TextDirection.ltr),
              const SizedBox(height: 16),
              TextFormField(
                controller: _password,
                obscureText: true,
                textDirection: TextDirection.ltr,
                autofillHints: const [AutofillHints.newPassword],
                decoration: InputDecoration(labelText: newPasswordLabel),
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
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(cancel),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(changePasswordAction),
        ),
      ],
    );
  }
}
