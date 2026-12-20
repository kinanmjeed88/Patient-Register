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
  static const String appointmentUpdate = 'appointment_update';
  static const String appointmentDelete = 'appointment_delete';
  static const String reminderAck = 'reminder_ack';
  static const String remindersAckAll = 'reminders_ack_all';
  static const String recordSave = 'record_save';
  static const String recordDelete = 'record_delete';
  static const String prescriptionCreate = 'prescription_create';
  static const String prescriptionUpdate = 'prescription_update';
  static const String prescriptionDelete = 'prescription_delete';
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
  static String echoImportsByPatient(String patientId) =>
      'echo.imported.$patientId';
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
    this.blocked = false,
  });

  factory PendingOp.fromJson(Map<String, dynamic> json) => PendingOp(
        id: json['id'] as String,
        kind: json['kind'] as String,
        payload: Map<String, dynamic>.from(json['payload'] as Map),
        createdAt: DateTime.parse(json['created_at'] as String),
        attempts: (json['attempts'] as num?)?.toInt() ?? 0,
        lastError: json['last_error'] as String?,
        blocked: json['blocked'] as bool? ?? false,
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

  /// A business failure (e.g. FK restrict) blocks the op: it stays queued
  /// but is skipped by automatic syncs until the user retries or discards
  /// it — one bad op must never poison the whole queue again.
  final bool blocked;

  PendingOp copyWith({int? attempts, String? lastError, bool? blocked}) =>
      PendingOp(
        id: id,
        kind: kind,
        payload: payload,
        createdAt: createdAt,
        attempts: attempts ?? this.attempts,
        lastError: lastError ?? this.lastError,
        blocked: blocked ?? this.blocked,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind,
        'payload': payload,
        'created_at': createdAt.toIso8601String(),
        'attempts': attempts,
        'last_error': lastError,
        'blocked': blocked,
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
    this.failedCount = 0,
    this.failedKinds = const [],
    this.lastError,
  });

  final bool isOnline;
  final int pendingCount;

  /// Ops rejected by a business rule: skipped until retried or discarded.
  final int failedCount;

  /// Kinds of the rejected ops (one entry per rejected op), so the recovery
  /// dialog can tell the user exactly what is stuck.
  final List<String> failedKinds;

  /// Arabic message of the last failed sync (shown in the banner, if any).
  final String? lastError;

  /// The dashboard banner is visible whenever data may be stale.
  bool get showBanner => !isOnline || pendingCount > 0 || failedCount > 0;
}

/// Fate of one enqueued operation after the engine's immediate attempt.
enum OpSyncState {
  /// The remote accepted it; the op left the queue.
  synced,

  /// Network trouble: the op waits in the queue for the next flush.
  queued,

  /// A business rule rejected it (e.g. FK restrict); the op is blocked and
  /// the caller must roll its optimistic patch back and surface the error.
  rejected,
}

class OpResult {
  const OpResult(this.state, {this.error});

  final OpSyncState state;

  /// The original error object of a [OpSyncState.rejected] result (raw;
  /// callers map it through `mapErrorToArabic` before showing anything).
  final Object? error;
}

/// Reads [keys] before an optimistic patch so the patch can be undone.
Future<Map<String, Object?>> cacheSnapshot(
  OfflineStore store,
  List<String> keys,
) async {
  return {for (final key in keys) key: await store.getJson(key)};
}

/// Restores [before] and surfaces the remote rejection: call after
/// `engine.enqueue` when the optimistic patch must be undone on rejection.
Future<void> throwIfRejected(
  OpResult result,
  OfflineStore store,
  Map<String, Object?> before,
) async {
  if (result.state != OpSyncState.rejected) return;
  for (final entry in before.entries) {
    await store.putJson(entry.key, entry.value);
  }
  throw result.error!;
}
