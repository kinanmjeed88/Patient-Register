import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'package:clinic_app/core/errors.dart' show errTimeBooked;
import 'package:clinic_app/core/offline/offline_store.dart';
import 'package:clinic_app/core/offline/sync_engine.dart';

import 'offline_stubs.dart';

void main() {
  late InMemoryOfflineStore store;

  PendingOp op(String id, String kind, {Map<String, dynamic>? payload}) =>
      PendingOp(
        id: id,
        kind: kind,
        payload: payload ?? {'x': id},
        createdAt: DateTime.utc(2026, 12, 19),
      );

  setUp(() => store = InMemoryOfflineStore());

  test('flush replays ops in FIFO order and clears them', () async {
    await store.enqueue(op('1', 'a'));
    await store.enqueue(op('2', 'a'));
    await store.enqueue(op('3', 'a'));
    final seen = <String>[];
    final engine = SyncEngine(store: store, handlers: {
      'a': (o) async => seen.add(o.id),
    });

    await engine.flush();

    expect(seen, ['1', '2', '3']);
    expect(await store.pendingOps(), isEmpty);
    expect(engine.status.isOnline, isTrue);
    expect(engine.status.pendingCount, 0);
  });

  test('network failure keeps the op and everything after it queued',
      () async {
    await store.enqueue(op('1', 'a'));
    await store.enqueue(op('2', 'a'));
    final engine = SyncEngine(store: store, handlers: {
      'a': (o) async {
        if (o.id == '1') throwNetwork();
      },
    });

    await engine.flush();

    expect((await store.pendingOps()).map((o) => o.id), ['1', '2']);
    expect(engine.status.isOnline, isFalse);
    expect(engine.status.pendingCount, 2);
  });

  test('a business failure blocks the op and lets the batch continue',
      () async {
    await store.enqueue(op('1', 'a'));
    await store.enqueue(op('2', 'a'));
    await store.enqueue(op('3', 'a'));
    final seen = <String>[];
    final engine = SyncEngine(store: store, handlers: {
      'a': (o) async {
        if (o.id == '1') throw Exception('raw-never-shown');
        seen.add(o.id);
      },
    });

    await engine.flush();

    final pending = await store.pendingOps();
    // Op 1 is blocked; ops 2 and 3 still synced in order — one bad op
    // must never poison the queue again.
    expect(seen, ['2', '3']);
    expect(pending.map((o) => o.id), ['1']);
    expect(pending.single.blocked, isTrue);
    expect(pending.single.attempts, 1);
    expect(pending.single.lastError, isNot(contains('raw-never-shown')));
    expect(pending.single.lastError, isNotEmpty);
    expect(engine.status.isOnline, isTrue);
    expect(engine.status.pendingCount, 0);
    expect(engine.status.failedCount, 1);
    expect(engine.status.failedKinds, ['a']); // identifies the stuck op
  });

  test('blocked ops are skipped by later flushes but stay queued', () async {
    await store.enqueue(op('1', 'a'));
    await store.enqueue(op('2', 'a'));
    final seen = <String>[];
    final engine = SyncEngine(store: store, handlers: {
      'a': (o) async {
        if (o.id == '1') throw Exception('still-bad');
        seen.add(o.id);
      },
    });
    await engine.flush();
    expect(seen, ['2']);

    await engine.flush(); // second run must not touch the blocked op

    final pending = await store.pendingOps();
    expect(pending.single.id, '1');
    expect(pending.single.attempts, 1); // not retried automatically
    expect(seen, ['2']);
  });

  test('retryFailed re-queues blocked ops and can clear them', () async {
    await store.enqueue(op('1', 'a'));
    var bad = true;
    final seen = <String>[];
    final engine = SyncEngine(store: store, handlers: {
      'a': (o) async {
        if (bad) {
          bad = false;
          throw Exception('transient-reject');
        }
        seen.add(o.id);
      },
    });
    await engine.flush();
    expect(engine.status.failedCount, 1);

    await engine.retryFailed();

    expect(seen, ['1']);
    expect(await store.pendingOps(), isEmpty);
    expect(engine.status.failedCount, 0);
  });

  test('discardFailed drops blocked ops and clears the last error', () async {
    await store.enqueue(op('1', 'a'));
    await store.enqueue(op('2', 'a'));
    final engine = SyncEngine(store: store, handlers: {
      'a': (o) async {
        if (o.id == '1') throw Exception('rejected');
      },
    });
    await engine.flush();
    expect(engine.status.failedCount, 1);
    expect(engine.status.lastError, isNotNull);

    await engine.discardFailed();

    expect(await store.pendingOps(), isEmpty);
    expect(engine.status.failedCount, 0);
    expect(engine.status.failedKinds, isEmpty);
    expect(engine.status.lastError, isNull);
  });

  test('enqueue reports the fate of the op it queued', () async {
    var bad = true;
    final engine = SyncEngine(store: store, handlers: {
      'a': (o) async {
        if (bad) {
          bad = false;
          throw Exception('rejected-now');
        }
      },
    });

    final rejected = await engine.enqueue(op('1', 'a'));
    expect(rejected.state, OpSyncState.rejected);
    expect(rejected.error, isA<Exception>());

    final synced = await engine.enqueue(op('2', 'a'));
    expect(synced.state, OpSyncState.synced);
    final pending = await store.pendingOps();
    // The rejected op waits (blocked) for retry or discard — never silently
    // dropped — while the synced one left the queue.
    expect(pending.map((o) => o.id), ['1']);
    expect(pending.single.blocked, isTrue);
  });

  test('successful replay after a network failure clears the queue',
      () async {
    final stub = StubPatients();
    await store.enqueue(op('1', 'passthrough'));
    var fail = true;
    final engine = SyncEngine(store: store, handlers: {
      'passthrough': (o) async {
        if (fail) throwNetwork();
      },
    });
    await engine.flush();
    expect(engine.status.isOnline, isFalse);

    fail = false;
    await engine.flush();
    expect(await store.pendingOps(), isEmpty);
    expect(engine.status.isOnline, isTrue);
    expect(stub.saved, isEmpty);
  });

  test('unknown op kinds are dropped instead of blocking the queue', () async {
    await store.enqueue(op('1', 'mystery'));
    await store.enqueue(op('2', 'a'));
    final seen = <String>[];
    final engine = SyncEngine(store: store, handlers: {
      'a': (o) async => seen.add(o.id),
    });

    await engine.flush();

    expect(seen, ['2']);
    expect(await store.pendingOps(), isEmpty);
  });

  test('a 23P01 sync failure records the fixed Arabic conflict message',
      () async {
    await store.enqueue(op('1', 'a'));
    await store.enqueue(op('2', 'a'));
    final engine = SyncEngine(store: store, handlers: {
      'a': (o) async {
        if (o.id == '1') {
          throw PostgrestException(message: 'conflict_appointment', code: '23P01');
        }
      },
    });

    await engine.flush();

    final pending = await store.pendingOps();
    expect(pending.single.id, '1');
    expect(pending.single.blocked, isTrue);
    expect(pending.single.lastError, errTimeBooked);
    expect(pending.single.attempts, 1);
    expect(engine.status.lastError, errTimeBooked);
  });

  test('concurrent flush callers wait for the active run', () async {
    await store.enqueue(op('1', 'a'));
    final started = Completer<void>();
    final release = Completer<void>();
    var handled = 0;
    final engine = SyncEngine(store: store, handlers: {
      'a': (o) async {
        handled += 1;
        started.complete();
        await release.future;
      },
    });

    final first = engine.flush();
    await started.future;
    final second = engine.flush();
    var secondCompleted = false;
    second.then((_) => secondCompleted = true);
    await Future<void>.delayed(Duration.zero);

    expect(secondCompleted, isFalse);
    release.complete();
    await Future.wait([first, second]);
    expect(handled, 1);
    expect(store.ops, isEmpty);
  });

  test('a write enqueued during a flush is replayed before callers finish',
      () async {
    await store.enqueue(op('1', 'a'));
    final started = Completer<void>();
    final release = Completer<void>();
    final seen = <String>[];
    final engine = SyncEngine(store: store, handlers: {
      'a': (o) async {
        seen.add(o.id);
        if (o.id == '1') {
          started.complete();
          await release.future;
        }
      },
    });

    final first = engine.flush();
    await started.future;
    final enqueued = engine.enqueue(op('2', 'a'));
    release.complete();
    final result = await enqueued;
    await first;

    expect(result.state, OpSyncState.synced);
    expect(seen, ['1', '2']);
    expect(store.ops, isEmpty);
  });
}
