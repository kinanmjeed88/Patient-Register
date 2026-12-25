import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:clinic_app/app/section_widgets.dart';
import 'package:clinic_app/core/strings.dart';
import 'package:clinic_app/features/patients/data/patients_repository.dart';
import 'package:clinic_app/features/patients/providers/patients_providers.dart';

/// Patients tab (spec section 8): search (400ms debounce), 20-row pages with
/// load-more on scroll, active-only by default with an "include disabled"
/// filter, and a new-patient action.
class PatientsListScreen extends ConsumerStatefulWidget {
  const PatientsListScreen({super.key});

  @override
  ConsumerState<PatientsListScreen> createState() =>
      _PatientsListScreenState();
}

class _PatientsListScreenState extends ConsumerState<PatientsListScreen> {
  final List<PatientSummary> _items = [];
  final ScrollController _scrollController = ScrollController();
  Timer? _debounce;
  String _query = '';
  bool _includeInactive = false;
  int _offset = 0;
  bool _loading = false;
  bool _hasMore = true;
  Object? _error;
  int _loadGeneration = 0;
  void Function()? _unregisterReload;

  @override
  void initState() {
    super.initState();
    _unregisterReload = ref
        .read(patientsListReloadControllerProvider)
        .register(_reloadFromController);
    _load(reset: true);
  }

  @override
  void dispose() {
    _unregisterReload?.call();
    _debounce?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      if (!mounted) return;
      setState(() => _query = value);
      _load(reset: true);
    });
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 200 &&
        !_loading &&
        _hasMore) {
      _load();
    }
  }

  Future<void> _reloadFromController({bool reset = false}) =>
      _load(reset: reset, propagateErrors: true);

  Future<void> _load({
    bool reset = false,
    bool propagateErrors = false,
  }) async {
    // A reset is a new request, even if an older page request is still in
    // flight. The generation check prevents the older response from
    // overwriting the fresh one when the global refresh button is pressed.
    if (_loading && !reset) return;
    final generation = ++_loadGeneration;
    if (reset) {
      _offset = 0;
      _hasMore = true;
      _error = null;
    }
    setState(() => _loading = true);
    try {
      final page = await ref.read(patientsRepositoryProvider).list(
            query: _query,
            includeInactive: _includeInactive,
            offset: _offset,
            limit: 20,
          );
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        if (reset) _items.clear();
        _items.addAll(page);
        _offset += page.length;
        _hasMore = page.length == 20;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _error = e;
        _loading = false;
      });
      if (propagateErrors) rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    // Reload whenever a form saved/changed a patient.
    ref.listen(patientsListVersionProvider, (previous, next) {
      if (previous != next) _load(reset: true);
    });

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push('/patients/new'),
        icon: const Icon(Icons.person_add),
        label: Text(newPatient),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: TextField(
              onChanged: _onQueryChanged,
              decoration: InputDecoration(
                hintText: searchPatientsHint,
                prefixIcon: const Icon(Icons.search),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: FilterChip(
              label: Text(showInactive),
              selected: _includeInactive,
              onSelected: (value) {
                setState(() => _includeInactive = value);
                _load(reset: true);
              },
            ),
          ),
          Expanded(child: _buildBody()),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_error != null && _items.isEmpty) {
      return SectionError(
        error: _error!,
        onRetry: () => _load(reset: true),
      );
    }
    if (_items.isEmpty && _loading) {
      return const SectionLoading();
    }
    if (_items.isEmpty) {
      return EmptyBox(text: emptyList);
    }
    return RefreshIndicator(
      onRefresh: () => _load(reset: true),
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification.depth == 0) _onScroll();
          return false;
        },
        child: ListView.builder(
          controller: _scrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          itemCount: _items.length + (_hasMore ? 1 : 0),
          itemBuilder: (context, index) {
            if (index >= _items.length) {
              return const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            final patient = _items[index];
            return ListTile(
              leading: Icon(
                patient.isActive ? Icons.person : Icons.person_off_outlined,
              ),
              title: Text(patient.fullName),
              subtitle: Directionality(
                textDirection: TextDirection.ltr,
                child: Text(patient.phone),
              ),
              trailing: Text(
                patient.isActive ? activeLabel : inactiveLabel,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              onTap: () => context.push('/patients/${patient.id}'),
            );
          },
        ),
      ),
    );
  }
}
