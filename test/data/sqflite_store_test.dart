import 'package:flutter_test/flutter_test.dart';
import 'package:lumio_chat/data/local/sqflite_chat_local_data_source.dart';
import 'package:lumio_chat/data/local/stored_models.dart';
import 'package:lumio_chat/lumio_homework_server.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

ServerMessage _msg(int seq, {String? clientId, String sender = '+1'}) =>
    ServerMessage(
      id: 'm$seq',
      clientId: clientId ?? 'm$seq',
      conversationId: 'c1',
      seq: seq,
      senderPhone: sender,
      text: 'text $seq',
      sentAt: DateTime.utc(2026, 12, 16, 10, seq),
    );

/// Real SQL through sqflite's FFI backend, in memory. Real IO, so no
/// fake_async here; the sync tests use the in-memory store instead.
void main() {
  sqfliteFfiInit();
  late SqfliteChatLocalDataSource store;

  setUp(() async {
    // In-memory databases are shared per path; start each test clean.
    await databaseFactoryFfiNoIsolate.deleteDatabase(inMemoryDatabasePath);
    store = SqfliteChatLocalDataSource(
      inMemoryDatabasePath,
      factory: databaseFactoryFfiNoIsolate,
    );
    await store.init();
  });

  test(
    'a server echo confirms the pending row instead of duplicating',
    () async {
      await store.insertPending(
        StoredMessage(
          clientId: 'local-1',
          conversationId: 'c1',
          senderPhone: '+me',
          text: 'hi',
          createdAt: DateTime.utc(2026),
          status: RowStatus.pending,
        ),
      );
      await store.applyServerMessages([_msg(7, clientId: 'local-1')]);
      await store.applyServerMessages([_msg(7, clientId: 'local-1')]);

      final rows = await store.messages('c1', 1);
      expect(rows, hasLength(1));
      expect(rows.single.seq, 7);
      expect(rows.single.status, RowStatus.sent);
      expect(await store.pendingMessages(), isEmpty);
    },
  );

  test('a confirmed row is never turned back into failed', () async {
    await store.applyServerMessages([_msg(1, clientId: 'x')]);
    await store.setStatus('x', RowStatus.failed, attempts: 5);
    expect((await store.messageByClientId('x'))!.status, RowStatus.sent);
  });

  test('conversation counters only move up', () async {
    await store.mergeConversation(
      const StoredConversation(id: 'c1', peerPhone: '+1', peerReadUpTo: 9),
    );
    final c = await store.mergeConversation(
      const StoredConversation(id: 'c1', peerPhone: '', peerReadUpTo: 3),
    );
    expect(c.peerReadUpTo, 9);
    expect(c.deliveredUpTo, 9);
    expect(c.peerPhone, '+1');
  });

  test('contiguousFrom stops at the first gap', () async {
    await store.applyServerMessages([_msg(1), _msg(2), _msg(3), _msg(5)]);
    expect(await store.contiguousFrom('c1', 0), 3);
    expect(await store.countInRange('c1', 1, 6), 4);
  });

  test('tokens round-trip', () async {
    await store.writeTokens(const Tokens(access: 'a', refresh: 'r'));
    expect((await store.readTokens())!.refresh, 'r');
    await store.writeTokens(null);
    expect(await store.readTokens(), isNull);
  });
}
