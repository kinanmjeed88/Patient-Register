// Offline persistence contracts (approved scope extension: offline mode).
//
// Two responsibilities:
//  * a write-back cache of raw JSON rows (last synced views + optimistic rows)
//  * a FIFO queue of pending writes replayed when connectivity returns.
// Nothing here is user-visible text; Arabic messages live in core/strings.dart.

/// Operation kinds accepted by the sync engine.
abstract final class OfflineOpKinds {
  static const String patientSave = 'patient_save';
  static const String patientSetActive = 'patient_set_active';
  static const String patientDelete = 'patient_delete';
  static const String appointmentCreate = 'appointment_create';
  static const String appointmentStatus = 'appointment_status';
  static const String reminderAck = 'reminder_ack';
  static const String remindersAckAll = 'reminders_ack_all';
  static const String recordSave = 'record_save';
  static const String recordDelete = 'record_delete';
  static const String prescriptionCreate = 'prescription_create';
  static const String vitalsSave = 'vitals_save';
  static const String suggestionRecord = 'suggestion_record';
}

/// Stable cache keys shared by every offline repository decorator so one
/// writer's optimistic rows are visible to the other readers.
abstract final class OfflineCacheKeys {
  static String patientsIndex() => 'patients.index';
  static String apptsByPatient(String patientId) => 'appts.byPatient.$patientId';
  static String apptDay(String dayKey) => 'appts.day.$dayKey';
  static String apptById(String id) => 'appts.byId.$id';
  static String recordsByPatient(String patientId) =>
      'records.byPatient.$patientId';
  static String recordsIndex() => 'records.index';
  static String rxByPatient(String patientId) => 'rx.byPatient.$patientId';
  static String dashStats() => 'dash.stats';
  static String dashStatusCounts() => 'dash.statusCounts';
  static String dashToday() => 'dash.today';
  static String vitals(String patientId) => 'vitals.$patientId';
  static String sugs(String scope) => 'sugs.$scope';
  static String apptsStatus(String status, String fromKey, String toKey) =>
      'appts.status.$status.$fromKey.$toKey';
}

/// A queued write operation, replayed in creation order by the sync engine.
class PendingOp {
  PendingOp({
    required this.id,
    required this.kind,
    required this.payload,
    required this.createdAt,
    this.attempts = 0,
    this.lastError,
  });

  factory PendingOp.fromJson(Map<String, dynamic> json) => PendingOp(
        id: json['id'] as String,
        kind: json['kind'] as String,
        payload: Map<String, dynamic>.from(json['payload'] as Map),
        createdAt: DateTime.parse(json['created_at'] as String),
        attempts: (json['attempts'] as num?)?.toInt() ?? 0,
        lastError: json['last_error'] as String?,
      );

  final String id;
  final String kind;
  final Map<String, dynamic> payload;

  /// UTC instant the user performed the action.
  final DateTime createdAt;

  /// Failed sync attempts so far (business failures only).
  final int attempts;

  /// Arabic, safe-to-show message of the last failed attempt (never raw).
  final String? lastError;

  PendingOp copyWith({int? attempts, String? lastError}) => PendingOp(
        id: id,
        kind: kind,
        payload: payload,
        createdAt: createdAt,
        attempts: attempts ?? this.attempts,
        lastError: lastError ?? this.lastError,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind,
        'payload': payload,
        'created_at': createdAt.toIso8601String(),
        'attempts': attempts,
        'last_error': lastError,
      };
}

/// Local cache + FIFO pending-write queue.
abstract interface class OfflineStore {
  /// Replaces the cached value of [key] (any JSON-encodable value).
  Future<void> putJson(String key, Object? value);

  /// Last cached value of [key], or `null` when never cached.
  Future<Object?> getJson(String key);

  Future<void> enqueue(PendingOp op);

  Future<void> removeOp(String opId);

  /// Replaces the stored copy of [op] (attempt bookkeeping).
  Future<void> updateOp(PendingOp op);

  /// Oldest-first ordering; the sync engine depends on it.
  Future<List<PendingOp>> pendingOps();
}

/// Snapshot the UI watches: connectivity belief + queue length.
class SyncStatus {
  const SyncStatus({
    required this.isOnline,
    required this.pendingCount,
    this.lastError,
  });

  final bool isOnline;
  final int pendingCount;

  /// Arabic message of the last failed sync (shown in the banner, if any).
  final String? lastError;

  /// The dashboard banner is visible whenever data may be stale.
  bool get showBanner => !isOnline || pendingCount > 0;
}
