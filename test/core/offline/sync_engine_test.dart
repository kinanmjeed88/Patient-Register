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

  test('business failure records an Arabic message and stops the run',
      () async {
    await store.enqueue(op('1', 'a'));
    await store.enqueue(op('2', 'a'));
    final engine = SyncEngine(store: store, handlers: {
      'a': (o) async {
        throw Exception('raw-never-shown');
      },
    });

    await engine.flush();

    final pending = await store.pendingOps();
    expect(pending.map((o) => o.id), ['1', '2']);
    expect(pending.first.attempts, 1);
    expect(pending.first.lastError, isNot(contains('raw-never-shown')));
    expect(pending.first.lastError, isNotEmpty);
    expect(engine.status.isOnline, isTrue);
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

  test('a 23P01 sync failure surfaces the fixed Arabic conflict message',
      () async {
    await store.enqueue(op('1', 'a'));
    final engine = SyncEngine(store: store, handlers: {
      'a': (o) async {
        throw PostgrestException(message: 'conflict_appointment', code: '23P01');
      },
    });

    await engine.flush();

    final pending = await store.pendingOps();
    expect(pending.single.lastError, errTimeBooked);
    expect(pending.single.attempts, 1);
  });
}
