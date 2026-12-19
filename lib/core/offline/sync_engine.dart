import 'dart:async';

import 'package:clinic_app/core/errors.dart'
    show isLikelyNetworkError, mapErrorToArabic;
import 'package:clinic_app/core/offline/offline_store.dart';

/// Handles one queued operation by replaying it against the remote store.
typedef PendingOpHandler = Future<void> Function(PendingOp op);

/// Replays the pending-write queue in FIFO order and tracks connectivity.
///
/// Write paths enqueue first, then call [flush] (also retried on a timer and
/// by the dashboard "sync now" button). A network failure keeps the op queued
/// and everything after it (order matters: patient before its appointment); a
/// business failure records an Arabic message and also stops the run so the
/// queue never reorders.
class SyncEngine {
  SyncEngine({
    required this.store,
    required this.handlers,
    Duration? autoFlushInterval,
    void Function(SyncStatus status)? onStatus,
  }) : _onStatus = onStatus {
    if (autoFlushInterval != null) {
      _timer = Timer.periodic(autoFlushInterval, (_) {
        if (_pending > 0 && !_flushing) {
          unawaited(flush());
        }
      });
    }
  }

  final OfflineStore store;
  final Map<String, PendingOpHandler> handlers;
  final void Function(SyncStatus status)? _onStatus;

  Timer? _timer;
  bool _flushing = false;
  bool _online = true;
  int _pending = 0;
  String? _lastError;

  SyncStatus get status => SyncStatus(
        isOnline: _online,
        pendingCount: _pending,
        lastError: _lastError,
      );

  void dispose() {
    _timer?.cancel();
    _timer = null;
  }

  /// Queues [op] and replays the whole queue immediately.
  Future<void> enqueue(PendingOp op) async {
    await store.enqueue(op);
    await flush();
  }

  /// Replays queued operations oldest-first. Safe to call concurrently:
  /// overlapping calls return while a run is in progress.
  Future<void> flush() async {
    if (_flushing) return;
    _flushing = true;
    try {
      final ops = await store.pendingOps();
      _pending = ops.length;
      for (final op in ops) {
        final handler = handlers[op.kind];
        if (handler == null) {
          // Unknown kind must never block the queue forever.
          await store.removeOp(op.id);
          continue;
        }
        try {
          await handler(op);
          await store.removeOp(op.id);
          _online = true;
          _lastError = null;
        } catch (error) {
          if (isLikelyNetworkError(error)) {
            _online = false;
            break;
          }
          _lastError = mapErrorToArabic(error);
          await store.updateOp(
            op.copyWith(attempts: op.attempts + 1, lastError: _lastError),
          );
          break;
        }
      }
      _pending = (await store.pendingOps()).length;
    } finally {
      _flushing = false;
      _notify();
    }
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

  void _notify() => _onStatus?.call(status);
}
