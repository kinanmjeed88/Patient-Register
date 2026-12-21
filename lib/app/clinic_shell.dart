import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:clinic_app/core/errors.dart';
import 'package:clinic_app/core/layout.dart';
import 'package:clinic_app/core/settings.dart';
import 'package:clinic_app/core/strings.dart';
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

  /// Echo Studio routes host the embedded studio WebView. Their Scaffold
  /// must not resize for the on-screen keyboard: resizing shrank the
  /// WebView (and with it the whole report sheet) to a tiny thumbnail
  /// while typing. With resizing disabled the keyboard floats over the
  /// WebView and the web content pans the focused field above the keys.
  /// Every other screen keeps the default resizing behaviour.
  bool get _isEchoRoute =>
      location.contains('echo-studio') || location.contains('import-echo');

  void _go(BuildContext context, int index) {
    if (index == 0) {
      context.go('/');
    } else if (index == 1) {
      context.go('/patients');
    } else if (index == 2) {
      context.go('/appointments');
    } else {
      context.go('/echo-studio');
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
    return showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) {
        return Consumer(
          builder: (context, ref, _) {
            final themeMode = ref.watch(themeModeProvider);
            final localeCode = ref.watch(localeProvider);
            return SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: Text(
                      settingsTitle,
                      style: Theme.of(context).textTheme.titleMedium,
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
                  const SizedBox(height: 24),
                ],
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
        IconButton(
          icon: const Icon(Icons.settings),
          tooltip: settingsTitle,
          onPressed: () => _openSettings(context, ref),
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
        floatingActionButton: FloatingActionButton.small(
          tooltip: echoStandaloneAction,
          onPressed: () => context.push('/echo-studio'),
          child: const Icon(Icons.monitor_heart_outlined),
        ),
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: _selectedIndex,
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
                NavigationRailDestination(
                  icon: Icon(Icons.monitor_heart_outlined),
                  selectedIcon: Icon(Icons.monitor_heart),
                  label: Text(navEcho),
                ),
              ],
            ),
            const VerticalDivider(width: 1),
            Expanded(child: CenteredContent(child: child)),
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
      floatingActionButton: FloatingActionButton.small(
        tooltip: echoStandaloneAction,
        onPressed: () => context.push('/echo-studio'),
        child: const Icon(Icons.monitor_heart_outlined),
      ),
      body: CenteredContent(child: child),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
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
