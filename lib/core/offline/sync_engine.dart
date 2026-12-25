import 'dart:async';

import 'package:clinic_app/core/errors.dart'
    show AuthOperationException, isLikelyNetworkError, mapErrorToArabic;
import 'package:clinic_app/core/offline/offline_store.dart';

/// Handles one queued operation by replaying it against the remote store.
typedef PendingOpHandler = Future<void> Function(PendingOp op);

/// Replays the pending-write queue in FIFO order and tracks connectivity.
///
/// Write paths enqueue first (which also replays immediately), then flush is
/// retried on a timer and by the dashboard "sync now" button.
///
/// Failure handling (2026-12-19 fix — one bad op must never poison the
/// queue again):
///  * a **network** failure keeps the op queued and stops the run (order
///    matters: the patient before its appointment);
///  * a **business** failure (e.g. FK restrict 23503) **blocks** just that
///    op — the batch CONTINUES with the rest — and records an Arabic
///    message on it. The user can retry or discard the blocked ops from the
///    dashboard banner; enqueuing callers get the rejection immediately so
///    forms can roll back and show the mapped error.
class SyncEngine {
  SyncEngine({
    required this.store,
    required this.handlers,
    Duration? autoFlushInterval,
    this.onStatus,
    this.canHandle,
  }) {
    if (autoFlushInterval != null) {
      _timer = Timer.periodic(autoFlushInterval, (_) {
        if (_pending > 0 && _flushFuture == null) {
          unawaited(flush());
        }
      });
    }
  }

  final OfflineStore store;
  final Map<String, PendingOpHandler> handlers;
  final Future<bool> Function(PendingOp op)? canHandle;
  final void Function(SyncStatus status)? onStatus;

  Timer? _timer;
  Future<void>? _flushFuture;
  bool _flushRequested = false;
  bool _online = true;
  int _pending = 0;
  int _failed = 0;
  List<String> _failedKinds = const [];
  String? _lastError;

  /// Original error objects of blocked ops, keyed by op id (call-time only).
  final Map<String, Object> _rejectedErrors = {};

  SyncStatus get status => SyncStatus(
        isOnline: _online,
        pendingCount: _pending,
        failedCount: _failed,
        failedKinds: _failedKinds,
        lastError: _lastError,
      );

  void dispose() {
    _timer?.cancel();
    _timer = null;
  }

  /// Queues [op], replays the queue, and reports how the op ended up.
  Future<OpResult> enqueue(PendingOp op) async {
    await store.enqueue(op);
    await flush();
    for (final current in await store.pendingOps()) {
      if (current.id != op.id) continue;
      if (current.blocked) {
        return OpResult(OpSyncState.rejected,
            error: _rejectedErrors[op.id] ??
                StateError(current.lastError ?? 'rejected'));
      }
      return const OpResult(OpSyncState.queued);
    }
    return const OpResult(OpSyncState.synced);
  }

  /// Replays queued operations oldest-first. Safe to call concurrently:
  /// overlapping callers await the same run, and a request made while that
  /// run is active schedules one more pass for writes enqueued during it.
  Future<void> flush() {
    final running = _flushFuture;
    if (running != null) {
      _flushRequested = true;
      return running;
    }
    final future = _runFlush();
    _flushFuture = future;
    return future;
  }

  Future<void> _runFlush() async {
    try {
      do {
        _flushRequested = false;
        final completedWithoutNetworkFailure = await _flushOnce();
        // Do not immediately hammer a network that just failed. The next
        // timer/manual flush can retry after connectivity returns.
        if (!completedWithoutNetworkFailure) _flushRequested = false;
      } while (_flushRequested);
    } finally {
      _flushFuture = null;
      _notify();
    }
  }

  /// Runs one FIFO pass and returns whether a requested follow-up pass is
  /// safe. Network failures leave the queue intact and stop this pass.
  Future<bool> _flushOnce() async {
    var networkFailed = false;
    try {
      final ops = await store.pendingOps();
      for (final op in ops) {
        if (op.blocked) continue; // needs an explicit retry/discard
        try {
          // Authorize before looking up/dropping a handler. Otherwise an
          // unknown operation from a lower-privileged user could be silently
          // discarded instead of being kept as a blocked, visible failure.
          if (canHandle != null && !await canHandle!(op)) {
            throw const AuthOperationException('not_admin');
          }
          final handler = handlers[op.kind];
          if (handler == null) {
            // Unknown kind must never block the queue forever for an
            // authorized administrator. Unauthorized ops were blocked above.
            await store.removeOp(op.id);
            continue;
          }
          await handler(op);
          await store.removeOp(op.id);
          _online = true;
        } catch (error) {
          if (isLikelyNetworkError(error)) {
            _online = false;
            networkFailed = true;
            break; // order matters: everything behind waits for this one
          }
          // Business rejection: block just this op and keep the batch
          // moving so later writes still reach the server in order. A
          // non-network response also proves that connectivity is back.
          _online = true;
          _lastError = mapErrorToArabic(error);
          _rejectedErrors[op.id] = error;
          await store.updateOp(
            op.copyWith(
              attempts: op.attempts + 1,
              lastError: _lastError,
              blocked: true,
            ),
          );
        }
      }
      final remaining = await store.pendingOps();
      _pending = remaining.where((op) => !op.blocked).length;
      final blockedOps = remaining.where((op) => op.blocked).toList();
      _failed = blockedOps.length;
      _failedKinds = [for (final op in blockedOps) op.kind];
      // The rejection message belongs to the blocked ops: it clears only
      // once every rejected op has been retried or discarded. Restore the
      // stored message after an engine restart as well, so a blocked write
      // never becomes silent merely because a new SyncEngine was created.
      if (_failed == 0) {
        _lastError = null;
      } else if (_lastError == null) {
        for (final op in blockedOps) {
          final message = op.lastError;
          if (message != null) {
            _lastError = message;
            break;
          }
        }
      }
      return !networkFailed;
    } finally {
      _notify();
    }
  }

  /// Re-queues the blocked ops and tries them again (e.g. after the user
  /// removed the related data that caused the FK restrict).
  Future<void> retryFailed() async {
    for (final op in await store.pendingOps()) {
      if (!op.blocked) continue;
      await store.updateOp(op.copyWith(blocked: false));
    }
    await flush();
  }

  /// Drops the blocked ops permanently (user chose «تجاهل»).
  Future<void> discardFailed() async {
    for (final op in await store.pendingOps()) {
      if (!op.blocked) continue;
      _rejectedErrors.remove(op.id);
      await store.removeOp(op.id);
    }
    _lastError = null;
    await flush();
  }

  /// A remote read failed with a network error: data on screen is cached.
  void markReadFallback() {
    if (_online) {
      _online = false;
      _notify();
    }
  }

  /// A remote call succeeded: connectivity is back.
  void markOnline() {
    if (!_online || _pending > 0) {
      _online = true;
      _notify();
    }
  }

  void _notify() => onStatus?.call(status);
}
