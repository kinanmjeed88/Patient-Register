import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/supabase_client.dart';
import '../data/auth_repository.dart';
import '../data/supabase_auth_repository.dart';

/// The app-wide auth repository (Supabase implementation).
/// Widget tests override it with `FakeAuthRepository`.
final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => SupabaseAuthRepository(ClinicSupabase.client),
);
