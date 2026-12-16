import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumio_chat/domain/entities/connection_status.dart';
import 'package:lumio_chat/domain/entities/message_status.dart';
import 'package:lumio_chat/domain/entities/session_status.dart';
import 'package:lumio_chat/lumio_homework_server.dart';

import '../helpers/harness.dart';

void main() {
  group('SyncEngine', () {
    test('firstSync completes only after the list is fetched', () {
      fakeAsync((async) {
        final h = Harness(async, manualConnection: true)..start();
        var synced = false;
        h.repo.firstSync.then((_) => synced = true);
        h.elapse(const Duration(seconds: 1));
        expect(synced, isFalse);

        h.server.lastConnection.emit(const ReadyEvent());
        h.elapse(const Duration(seconds: 1));
        expect(synced, isTrue);
        h.dispose();
      });
    });

    test('duplicate and out-of-order events: each message once, by seq', () {
      fakeAsync((async) {
        final h = Harness(async, manualConnection: true)..start();
        final conn = h.server.lastConnection;
        conn.emit(const ReadyEvent());
        h.elapse(const Duration(seconds: 1));
        expect(h.messages('c5'), hasLength(6));

        final m1 = h.inner.peerSends('c5', 'one');
        final m2 = h.inner.peerSends('c5', 'two');
        final m3 = h.inner.peerSends('c5', 'three');
        for (final m in [m3, m1, m3, m2, m1, m2]) {
          conn.emit(MessageEvent(m));
        }
        h.elapse(const Duration(seconds: 1));

        final msgs = h.messages('c5');
        expect(msgs.map((m) => m.seq), [1, 2, 3, 4, 5, 6, 7, 8, 9]);
        expect(msgs.skip(6).map((m) => m.text), ['one', 'two', 'three']);
        h.dispose();
      });
    });

    test('a seq gap triggers fetchSince for the missing message', () {
      fakeAsync((async) {
        final h = Harness(async, manualConnection: true)..start();
        final conn = h.server.lastConnection;
        conn.emit(const ReadyEvent());
        h.elapse(const Duration(seconds: 1));

        h.inner.peerSends('c5', 'never pushed');
        final m2 = h.inner.peerSends('c5', 'pushed');
        conn.emit(MessageEvent(m2));
        h.elapse(const Duration(seconds: 1));

        expect(h.messages('c5').skip(6).map((m) => m.text), [
          'never pushed',
          'pushed',
        ]);
        h.dispose();
      });
    });

    test('catch-up after reconnect fills messages and a missed receipt', () {
      fakeAsync((async) {
        final h = Harness(async)..start();
        expect(h.online, isTrue);

        h.wait(h.repo.sendMessage('c2', 'are you there?'));
        h.elapse(const Duration(milliseconds: 100));
        final sent = h.messages('c2').last;
        expect(sent.seq, isNotNull);
        expect(sent.status, MessageStatus.sent);

        // Offline before any receipt is pushed. The peer reads and replies
        // meanwhile; none of it reaches us live.
        h.inner.online = false;
        h.elapse(const Duration(milliseconds: 50));
        expect(h.repo.connectionStatus, isNot(ConnectionStatus.online));
        h.inner.peerSends('c2', 'yes, just saw this');
        h.elapse(const Duration(seconds: 20));
        expect(h.messages('c2').last.text, 'are you there?');

        h.inner.online = true;
        h.elapse(const Duration(seconds: 40));
        expect(h.online, isTrue);

        final msgs = h.messages('c2');
        expect(msgs.last.text, 'yes, just saw this');
        final mine = msgs.singleWhere((m) => m.clientId == sent.clientId);
        expect(mine.status, MessageStatus.read);
        expect(msgs.map((m) => m.clientId).toSet(), hasLength(msgs.length));
        h.dispose();
      });
    });

    test('markRead goes out only after ReadyEvent and is caught up later', () {
      fakeAsync((async) {
        final h = Harness(async, manualConnection: true)..start();
        final conn = h.server.lastConnection;
        h.wait(h.repo.markRead('c2', 40));
        expect(conn.markReads, isEmpty);

        conn.emit(const ReadyEvent());
        h.elapse(const Duration(seconds: 1));
        // Catch-up sees the server is behind and re-sends the position.
        expect(conn.markReads, contains(('c2', 40)));
        h.dispose();
      });
    });

    test('real server: read position arrives, no dropped emits', () {
      fakeAsync((async) {
        final h = Harness(async)..start();
        h.wait(h.repo.markRead('c2', 40));
        h.elapse(const Duration(seconds: 1));
        final tokens = h.wait(h.store.readTokens());
        final convs = h.wait(h.inner.fetchConversations(tokens!.access));
        expect(convs.singleWhere((c) => c.id == 'c2').readUpTo, 40);
        expect(h.inner.stats.droppedEmits, 0);
        h.dispose();
      });
    });

    test('expired token mid-connection: one refresh, then back online', () {
      fakeAsync((async) {
        final h = Harness(async)..start();
        h.inner.expireAccessTokenNow();
        h.elapse(const Duration(seconds: 10));
        expect(h.online, isTrue);
        expect(h.inner.stats.refreshCalls, 1);
        expect(h.session.status, SessionStatus.signedIn);
        h.dispose();
      });
    });

    test('revoked refresh token signs out and stops syncing', () {
      fakeAsync((async) {
        final h = Harness(async)..start();
        h.inner.revokeRefreshToken();
        h.inner.expireAccessTokenNow();
        h.elapse(const Duration(seconds: 10));
        expect(h.session.status, SessionStatus.revoked);
        expect(h.repo.connectionStatus, ConnectionStatus.stopped);
        h.dispose();
      });
    });

    test('a 5,000 message chat loads one page, older pages on demand', () {
      fakeAsync((async) {
        final h = Harness(async)..start();
        expect(h.wait(h.repo.initialWindowStart('c1')), 4951);
        expect(h.messages('c1', fromSeq: 4951), hasLength(50));
        expect(h.wait(h.repo.ensureHistory('c1', 4901, 4951)), isTrue);
        final page = h.messages('c1', fromSeq: 4901);
        expect(page.first.seq, 4901);
        expect(page, hasLength(100));
        h.dispose();
      });
    });
  });
}
