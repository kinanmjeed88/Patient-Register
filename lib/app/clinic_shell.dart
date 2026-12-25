import 'dart:async';

import 'package:flutter/gestures.dart' show PointerDeviceKind;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:clinic_app/app/manual_refresh.dart';
import 'package:clinic_app/app/section_widgets.dart';
import 'package:clinic_app/core/errors.dart';
import 'package:clinic_app/core/layout.dart';
import 'package:clinic_app/core/settings.dart';
import 'package:clinic_app/core/sheet_image_picker.dart';
import 'package:clinic_app/core/strings.dart';
import 'package:clinic_app/features/auth/data/auth_repository.dart';
import 'package:clinic_app/features/auth/providers/auth_providers.dart';

/// Navigation host (spec section 8): NavigationBar on phones,
/// NavigationRail from 840dp up, logout in the top app bar.
class ClinicShell extends ConsumerWidget {
  const ClinicShell({super.key, required this.child, required this.location});

  final Widget child;
  final String location;

  int get _selectedIndex {
    if (location.startsWith('/patients')) return 1;
    if (location.startsWith('/appointments')) return 2;
    if (location.startsWith('/echo-studio')) return 3;
    return 0;
  }

  int _selectedIndexFor(AccountRole role) {
    final index = _selectedIndex;
    return !role.isAdmin && index == 3 ? 0 : index;
  }

  /// Echo Studio routes host the embedded studio WebView. Their Scaffold
  /// must not resize for the on-screen keyboard: resizing shrank the
  /// WebView (and with it the whole report sheet) to a tiny thumbnail
  /// while typing. With resizing disabled the keyboard floats over the
  /// WebView and the web content pans the focused field above the keys.
  /// Every other screen keeps the default resizing behaviour.
  bool get _isEchoRoute =>
      location.contains('echo-studio') || location.contains('import-echo');

  /// Refreshing is safe on read/list screens. Keep it away from forms and
  /// Echo, where reloading could overwrite text the user is still editing.
  bool get _supportsManualRefresh {
    if (_isEchoRoute || location == '/accounts') return false;
    if (location.endsWith('/new') || location.endsWith('/edit')) return false;
    // These routes pass the record/prescription through navigation extras or
    // edit it in a form, rather than reading it only from a data provider.
    if (location.contains('/records/') ||
        location.contains('/prescriptions/')) {
      return false;
    }
    return true;
  }

  /// Places the manual action at the opposite edge from the screen's usual
  /// end-aligned add-patient/add-appointment FAB.
  Widget _withManualRefresh(Widget body, bool show) {
    if (!show) return body;
    return Stack(
      children: [
        body,
        PositionedDirectional(
          start: 16,
          bottom: 16,
          child: const ManualRefreshButton(),
        ),
      ],
    );
  }

  /// Routes which mutate or manage data are unavailable unless the effective
  /// permissions explicitly allow them. Record/prescription detail routes
  /// remain available in read-only mode; their edit counterparts are blocked.
  bool _isRestrictedRoute(AccountPermissions permissions) {
    if (location == '/accounts' || _isEchoRoute) return true;
    if (location.startsWith('/patients/') && location.endsWith('/edit')) {
      return !permissions.canEditPatients;
    }
    if (location.startsWith('/appointments/') && location.endsWith('/edit')) {
      return !permissions.canManageAppointments;
    }
    if (location.endsWith('/edit')) return true;
    if (location.contains('/records/new')) return true;
    if (location.contains('/prescriptions/new')) return true;
    return false;
  }

  void _go(BuildContext context, int index) {
    if (index == 0) {
      context.go('/');
    } else if (index == 1) {
      context.go('/patients');
    } else if (index == 2) {
      context.go('/appointments');
    } else {
      // Echo Studio is a top-level route outside this shell. Push it (not
      // go) so the current tab stays underneath: the system back button
      // and the studio's own back arrow then return here instead of
      // leaving the app with no route below.
      context.push('/echo-studio');
    }
  }

  void _backToSafeRoute(BuildContext context) {
    if (location.startsWith('/patients') && location != '/patients') {
      context.go('/patients');
    } else {
      context.go('/');
    }
  }

  Future<void> _logout(BuildContext context, WidgetRef ref) async {
    try {
      await ref.read(authRepositoryProvider).signOut();
      // The router redirects to /login once the session disappears.
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(mapErrorToArabic(e))));
    }
  }

  /// Settings sheet: theme mode (light / dark / system) and UI language.
  Future<void> _openSettings(BuildContext context, WidgetRef ref) {
    if (!ref.read(accountRoleProvider).isAdmin) {
      return Future<void>.value();
    }
    return showModalBottomSheet<void>(
      context: context,
      // No swipe-to-dismiss: diagonal mouse drags on the sheet-image
      // sliders (Windows) used to be stolen by the dismiss gesture.
      // The sheet has an explicit close button instead.
      enableDrag: false,
      builder: (sheetContext) {
        return Consumer(
          builder: (context, ref, _) {
            final themeMode = ref.watch(themeModeProvider);
            final localeCode = ref.watch(localeProvider);
            final sheetImage = ref.watch(sheetImageProvider);
            final sheetImageScale = ref.watch(sheetImageScaleProvider);
            final sheetImagePosX = ref.watch(sheetImagePosXProvider);
            final sheetImagePosY = ref.watch(sheetImagePosYProvider);

            Future<void> pickNewSheetImage() async {
              final bytes = await ref.read(sheetImagePickerProvider)();
              if (bytes == null) return;
              if (!isSupportedSheetImage(bytes) ||
                  bytes.length > maxSheetImageBytes) {
                if (!sheetContext.mounted) return;
                ScaffoldMessenger.of(sheetContext).showSnackBar(
                  SnackBar(content: Text(sheetImageInvalid)),
                );
                return;
              }
              await applySheetImage(bytes);
              ref.read(sheetImageProvider.notifier).state = bytes;
            }

            Future<void> clearChosenSheetImage() async {
              await applySheetImage(null);
              ref.read(sheetImageProvider.notifier).state = null;
            }

            void setSheetImageScale(double value) {
              ref.read(sheetImageScaleProvider.notifier).state = value;
              unawaited(applySheetImagePlacement(scale: value));
            }

            void setSheetImagePosX(double value) {
              ref.read(sheetImagePosXProvider.notifier).state = value;
              unawaited(applySheetImagePlacement(posX: value));
            }

            void setSheetImagePosY(double value) {
              ref.read(sheetImagePosYProvider.notifier).state = value;
              unawaited(applySheetImagePlacement(posY: value));
            }

            Widget placementSliderRow(
                String label, String valueText, Slider slider) {
              return Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(label),
                        const Spacer(),
                        Text(
                          valueText,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                    // Physical left-to-right: 0% at the left edge, so
                    // dragging right always moves the thumb (in the RTL
                    // Arabic UI the position sliders used to start pinned
                    // to the right edge and feel unmovable).
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: slider,
                    ),
                  ],
                ),
              );
            }
            return SafeArea(
              child: ScrollConfiguration(
                behavior: ScrollConfiguration.of(context).copyWith(
                  dragDevices: {
                    PointerDeviceKind.touch,
                    PointerDeviceKind.stylus,
                    PointerDeviceKind.invertedStylus,
                    PointerDeviceKind.trackpad,
                  },
                ),
                child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              settingsTitle,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                          IconButton(
                            tooltip: close,
                            icon: const Icon(Icons.close),
                            onPressed: () =>
                                Navigator.of(sheetContext).pop(),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: SegmentedButton<ThemeMode>(
                        segments: [
                          ButtonSegment(
                            value: ThemeMode.light,
                            icon: const Icon(Icons.light_mode),
                            label: Text(lightMode),
                          ),
                          ButtonSegment(
                            value: ThemeMode.dark,
                            icon: const Icon(Icons.dark_mode),
                            label: Text(darkMode),
                          ),
                          ButtonSegment(
                            value: ThemeMode.system,
                            icon: const Icon(Icons.settings_suggest),
                            label: Text(systemMode),
                          ),
                        ],
                        selected: {themeMode},
                        onSelectionChanged: (selection) {
                          final value = selection.first;
                          unawaited(applySetting(themeMode: value));
                          ref.read(themeModeProvider.notifier).state = value;
                        },
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                      child: Text(
                        languageHeading,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: SegmentedButton<String>(
                        segments: [
                          ButtonSegment(
                            value: 'ar',
                            label: Text(arabicLanguage),
                          ),
                          ButtonSegment(
                            value: 'en',
                            label: Text(englishLanguage),
                          ),
                        ],
                        selected: {localeCode},
                        onSelectionChanged: (selection) {
                          final value = selection.first;
                          unawaited(applySetting(localeCode: value));
                          ref.read(localeProvider.notifier).state = value;
                        },
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                      child: Text(
                        sheetImageSettingsTitle,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          OutlinedButton.icon(
                            onPressed: pickNewSheetImage,
                            icon: const Icon(Icons.image_outlined),
                            label: Text(chooseSheetImage),
                          ),
                          if (sheetImage != null)
                            TextButton.icon(
                              onPressed: clearChosenSheetImage,
                              icon: const Icon(Icons.delete_outline),
                              label: Text(removeSheetImage),
                            ),
                        ],
                      ),
                    ),
                    if (sheetImage != null) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                        child: Container(
                          width: 200,
                          height: 96,
                          decoration: BoxDecoration(
                            border: Border.all(
                              color:
                                  Theme.of(context).colorScheme.outlineVariant,
                            ),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: ClipRect(
                            child: Align(
                              alignment: Alignment(
                                sheetImagePosX * 2 - 1,
                                sheetImagePosY * 2 - 1,
                              ),
                              child: Image.memory(
                                sheetImage,
                                width: 64 * sheetImageScale,
                                height: 48 * sheetImageScale,
                                fit: BoxFit.contain,
                                errorBuilder: (ctx, err, st) => const Icon(
                                  Icons.broken_image_outlined,
                                  size: 40,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      placementSliderRow(
                        sheetImageSizeLabel,
                        '${(sheetImageScale * 100).round()}%',
                        Slider(
                          value: sheetImageScale,
                          min: minSheetImageScale,
                          max: maxSheetImageScale,
                          divisions: 55,
                          onChanged: setSheetImageScale,
                        ),
                      ),
                      placementSliderRow(
                        sheetImagePosXLabel,
                        '${(sheetImagePosX * 100).round()}%',
                        Slider(
                          value: sheetImagePosX,
                          min: 0,
                          max: 1,
                          divisions: 20,
                          onChanged: setSheetImagePosX,
                        ),
                      ),
                      placementSliderRow(
                        sheetImagePosYLabel,
                        '${(sheetImagePosY * 100).round()}%',
                        Slider(
                          value: sheetImagePosY,
                          min: 0,
                          max: 1,
                          divisions: 20,
                          onChanged: setSheetImagePosY,
                        ),
                      ),
                    ],
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: Text(
                        sheetImageSettingsHint,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wide = MediaQuery.sizeOf(context).width >= 840;
    final router = GoRouter.maybeOf(context);
    final canPopRoute = router?.canPop() ?? location != '/';
    final authState = ref.watch(authUiStateProvider);
    final role = authState.role;
    final isAdmin = role.isAdmin;
    final roleLoading = authState.roleLoading;
    final roleUnavailable = !roleLoading && role == AccountRole.unknown;
    final restrictedRoute = !role.isAdmin &&
        _isRestrictedRoute(authState.effectivePermissions);
    final showManualRefresh = !roleLoading &&
        !roleUnavailable &&
        !restrictedRoute &&
        _supportsManualRefresh;
    final content = roleLoading
        ? const SectionLoading()
        : roleUnavailable
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(errRoleUnavailable, textAlign: TextAlign.center),
                      TextButton(
                        onPressed: () => ref.read(refreshAuthStateProvider),
                        child: Text(retry),
                      ),
                    ],
                  ),
                ),
              )
            : restrictedRoute
                ? Center(child: Text(errNoPermission))
                : child;

    final canReturnToPreviousPage = location != '/';
    final appBar = AppBar(
      leading: canReturnToPreviousPage
          ? IconButton(
              tooltip: back,
              icon: const Icon(Icons.arrow_back),
              onPressed: () {
                if (context.canPop()) {
                  context.pop();
                } else {
                  if (location.startsWith('/patients') &&
                      location != '/patients') {
                    context.go('/patients');
                  } else {
                    context.go('/');
                  }
                }
              },
            )
          : null,
      title: Text(appTitle),
      actions: [
        if (isAdmin) ...[
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: settingsTitle,
            onPressed: () => _openSettings(context, ref),
          ),
          IconButton(
            icon: const Icon(Icons.manage_accounts_outlined),
            tooltip: accountsTitle,
            onPressed: () => context.push('/accounts'),
          ),
        ],
        if (isAdmin)
          IconButton(
            icon: const Icon(Icons.lock_outline),
            tooltip: changePasswordTitle,
            onPressed: () => context.push('/change-password'),
          ),
        IconButton(
          icon: const Icon(Icons.logout),
          tooltip: logout,
          onPressed: () => _logout(context, ref),
        ),
      ],
    );

    if (wide) {
      return PopScope<void>(
        canPop: canPopRoute,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _backToSafeRoute(context);
        },
        child: Scaffold(
        appBar: appBar,
        resizeToAvoidBottomInset: !_isEchoRoute,
        // The refresh action is overlaid at the start edge; screen actions
        // remain at the opposite edge.
        body: Row(
            children: [
              NavigationRail(
                selectedIndex: _selectedIndexFor(role),
                onDestinationSelected: (i) => _go(context, i),
                labelType: NavigationRailLabelType.all,
                destinations: [
                  NavigationRailDestination(
                    icon: Icon(Icons.home_outlined),
                    selectedIcon: Icon(Icons.home),
                    label: Text(navHome),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.people_outline),
                    selectedIcon: Icon(Icons.people),
                    label: Text(navPatients),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.event_outlined),
                    selectedIcon: Icon(Icons.event),
                    label: Text(navAppointments),
                  ),
                  if (isAdmin)
                    NavigationRailDestination(
                      icon: Icon(Icons.monitor_heart_outlined),
                      selectedIcon: Icon(Icons.monitor_heart),
                      label: Text(navEcho),
                    ),
                ],
              ),
              const VerticalDivider(width: 1),
              Expanded(
                child: _withManualRefresh(
                  CenteredContent(child: content),
                  showManualRefresh,
                ),
              ),
          ],
        ),
        ),
      );
    }

    return PopScope<void>(
      canPop: canPopRoute,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _backToSafeRoute(context);
      },
      child: Scaffold(
      appBar: appBar,
      resizeToAvoidBottomInset: !_isEchoRoute,
      body: _withManualRefresh(
        CenteredContent(child: content),
        showManualRefresh,
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndexFor(role),
        onDestinationSelected: (i) => _go(context, i),
        destinations: [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: navHome,
          ),
          NavigationDestination(
            icon: Icon(Icons.people_outline),
            selectedIcon: Icon(Icons.people),
            label: navPatients,
          ),
          NavigationDestination(
            icon: Icon(Icons.event_outlined),
            selectedIcon: Icon(Icons.event),
            label: navAppointments,
          ),
          if (isAdmin)
            NavigationDestination(
              icon: Icon(Icons.monitor_heart_outlined),
              selectedIcon: Icon(Icons.monitor_heart),
              label: navEcho,
            ),
        ],
      ),
      ),
    );
  }
}
