import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:clinic_app/core/supabase_client.dart';
import 'package:clinic_app/features/auth/data/auth_repository.dart';
import 'package:clinic_app/features/auth/data/supabase_auth_repository.dart';

/// The app-wide auth repository (Supabase implementation).
/// Widget tests override it with `FakeAuthRepository`.
final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => SupabaseAuthRepository(ClinicSupabase.client),
);
