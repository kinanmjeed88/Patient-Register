import 'package:clinic_app/core/errors.dart' show isLikelyNetworkError;
import 'package:clinic_app/core/offline/offline_store.dart';
import 'package:clinic_app/core/offline/sync_engine.dart';
import 'package:clinic_app/core/offline/uuid_gen.dart';
import 'package:clinic_app/features/dashboard/data/dashboard_repository.dart';

/// Offline-first decorator for [DashboardRepository].
///
/// Stats fall back to the last synced numbers (never fabricated); today's
/// list falls back to its cache (empty when never synced). Reminder
/// acknowledgements are queued and applied optimistically.
class OfflineDashboardRepository implements DashboardRepository {
  OfflineDashboardRepository(this._remote, this._store, this._engine);

  final DashboardRepository _remote;
  final OfflineStore _store;
  final SyncEngine _engine;

  @override
  Future<DashboardStats> fetchStats() async {
    try {
      final stats = await _remote.fetchStats();
      await _store.putJson(OfflineCacheKeys.dashStats(), stats.toJson());
      _engine.markOnline();
      return stats;
    } catch (error) {
      if (!isLikelyNetworkError(error)) rethrow;
      _engine.markReadFallback();
      final raw = await _store.getJson(OfflineCacheKeys.dashStats());
      if (raw is Map) {
        return DashboardStats.fromJson(Map<String, dynamic>.from(raw));
      }
      // Never fabricate numbers from an empty cache.
      rethrow;
    }
  }

  @override
  Future<List<TodayAppointment>> fetchTodayAppointments() async {
    try {
      final rows = await _remote.fetchTodayAppointments();
      await _store.putJson(
        OfflineCacheKeys.dashToday(),
        [for (final r in rows) r.toJson()],
      );
      _engine.markOnline();
      return rows;
    } catch (error) {
      if (!isLikelyNetworkError(error)) rethrow;
      _engine.markReadFallback();
      return _todayFromCache();
    }
  }

  Future<List<TodayAppointment>> _todayFromCache() async {
    final raw = await _store.getJson(OfflineCacheKeys.dashToday());
    if (raw is List) {
      return [
        for (final e in raw)
          TodayAppointment.fromJson(Map<String, dynamic>.from(e as Map)),
      ];
    }
    return const [];
  }

  Future<void> _patchToday(String id, Map<String, Object?> patch) async {
    final rows = await _todayFromCache();
    var changed = false;
    final patched = <TodayAppointment>[];
    for (final row in rows) {
      if (row.id == id) {
        changed = true;
        patched.add(TodayAppointment(
          id: row.id,
          appointmentTime: row.appointmentTime,
          status: (patch['status'] as String?) ?? row.status,
          reminderAcknowledged:
              (patch['reminder_acknowledged'] as bool?) ?? row.reminderAcknowledged,
          patientId: row.patientId,
          patientName: row.patientName,
          patientPhone: row.patientPhone,
        ));
      } else {
        patched.add(row);
      }
    }
    if (changed) {
      await _store.putJson(
        OfflineCacheKeys.dashToday(),
        [for (final r in patched) r.toJson()],
      );
    }
  }

  @override
  Future<Map<String, AppointmentStatusCounts>> fetchStatusCounts() async {
    try {
      final counts = await _remote.fetchStatusCounts();
      await _store.putJson(
        OfflineCacheKeys.dashStatusCounts(),
        {for (final e in counts.entries) e.key: e.value.toJson()},
      );
      _engine.markOnline();
      return counts;
    } catch (error) {
      if (!isLikelyNetworkError(error)) rethrow;
      _engine.markReadFallback();
      final raw = await _store.getJson(OfflineCacheKeys.dashStatusCounts());
      if (raw is Map) {
        return {
          for (final e in raw.entries)
            e.key as String: AppointmentStatusCounts.fromJson(
              Map<String, dynamic>.from(e.value as Map),
            ),
        };
      }
      rethrow;
    }
  }

  @override
  Future<void> acknowledgeReminder(String appointmentId) async {
    final before =
        await cacheSnapshot(_store, [OfflineCacheKeys.dashToday()]);
    await _patchToday(appointmentId, {'reminder_acknowledged': true});
    final result = await _engine.enqueue(PendingOp(
      id: newUuidV4(),
      kind: OfflineOpKinds.reminderAck,
      payload: {'appointmentId': appointmentId},
      createdAt: DateTime.now().toUtc(),
    ));
    await throwIfRejected(result, _store, before);
  }

  @override
  Future<void> acknowledgeAllReminders() async {
    final rows = await _todayFromCache();
    final before =
        await cacheSnapshot(_store, [OfflineCacheKeys.dashToday()]);
    final patched = [
      for (final row in rows)
        if (row.countsAsVisitor && !row.reminderAcknowledged)
          TodayAppointment(
            id: row.id,
            appointmentTime: row.appointmentTime,
            status: row.status,
            reminderAcknowledged: true,
            patientId: row.patientId,
            patientName: row.patientName,
            patientPhone: row.patientPhone,
          )
        else
          row,
    ];
    await _store.putJson(
      OfflineCacheKeys.dashToday(),
      [for (final r in patched) r.toJson()],
    );

    final result = await _engine.enqueue(PendingOp(
      id: newUuidV4(),
      kind: OfflineOpKinds.remindersAckAll,
      payload: const {},
      createdAt: DateTime.now().toUtc(),
    ));
    await throwIfRejected(result, _store, before);
  }
}
