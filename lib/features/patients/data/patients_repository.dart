/// Patient summary rows for lists/search (full CRUD lives in later phases).
class PatientSummary {
  const PatientSummary({
    required this.id,
    required this.fullName,
    required this.phone,
    this.isActive = true,
  });

  final String id;
  final String fullName;
  final String phone;
  final bool isActive;
}

abstract interface class PatientsRepository {
  /// Search by name or phone (spec section 9): active patients only,
  /// ordered by `full_name` then `id`, at most [limit] rows.
  Future<List<PatientSummary>> search({required String query, int limit = 20});
}
