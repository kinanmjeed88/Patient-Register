import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:clinic_app/core/offline/offline_providers.dart';
import 'package:clinic_app/features/suggestions/data/suggestions_repository.dart';

/// The app-wide suggestions dictionary (offline-first).
final suggestionsRepositoryProvider = Provider<SuggestionsRepository>(
  (ref) => ref.watch(offlineSuggestionsRepositoryProvider),
);
