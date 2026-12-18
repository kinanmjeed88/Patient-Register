import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:clinic_app/core/errors.dart';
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
    return 0;
  }

  void _go(BuildContext context, int index) {
    if (index == 0) {
      context.go('/');
    } else if (index == 1) {
      context.go('/patients');
    } else {
      context.go('/appointments');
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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wide = MediaQuery.sizeOf(context).width >= 840;

    final appBar = AppBar(
      title: const Text(appTitle),
      actions: [
        IconButton(
          icon: const Icon(Icons.logout),
          tooltip: logout,
          onPressed: () => _logout(context, ref),
        ),
      ],
    );

    if (wide) {
      return Scaffold(
        appBar: appBar,
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: _selectedIndex,
              onDestinationSelected: (i) => _go(context, i),
              labelType: NavigationRailLabelType.all,
              destinations: const [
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
              ],
            ),
            const VerticalDivider(width: 1),
            Expanded(child: child),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: appBar,
      body: child,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (i) => _go(context, i),
        destinations: const [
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
        ],
      ),
    );
  }
}
