import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumio_chat/data/local/in_memory_chat_local_data_source.dart';
import 'package:lumio_chat/domain/entities/message_status.dart';
import 'package:lumio_chat/lumio_homework_server.dart';

import '../helpers/harness.dart';

void main() {
  group('Outbox', () {
    test('lost send reply: retried with the same clientId, stored once', () {
      fakeAsync((async) {
        // Manual connection means no echo, so only the retry can confirm it.
        final h = Harness(async, manualConnection: true)..start();
        h.server.lastConnection.emit(const ReadyEvent());
        h.elapse(const Duration(seconds: 1));
        h.server.loseNextSendReplies = 1;

        h.wait(h.repo.sendMessage('c5', 'hello'));
        h.elapse(const Duration(seconds: 5));

        final mine = h.messages('c5').where((m) => m.text == 'hello');
        expect(mine, hasLength(1));
        expect(mine.single.seq, isNotNull);
        expect(mine.single.status, isNot(MessageStatus.pending));
        expect(h.server.sentClientIds, hasLength(2));
        expect(h.server.sentClientIds.toSet(), hasLength(1));
        expect(h.inner.stats.storedFromMe, 1);
        expect(h.inner.stats.idempotentResends, 1);
        expect(h.inner.stats.suspectedDuplicates, 0);
        h.dispose();
      });
    });

    test('lost reply but the live echo arrives: shown once, confirmed', () {
      fakeAsync((async) {
        final h = Harness(async)..start();
        h.server.loseNextSendReplies = 1;
        h.wait(h.repo.sendMessage('c5', 'echo me'));
        h.elapse(const Duration(seconds: 5));

        final mine = h.messages('c5').where((m) => m.text == 'echo me');
        expect(mine, hasLength(1));
        expect(mine.single.seq, isNotNull);
        expect(h.inner.stats.storedFromMe, 1);
        expect(h.inner.stats.suspectedDuplicates, 0);
        h.dispose();
      });
    });

    test('back online after a long outage: sends go out right away', () {
      fakeAsync((async) {
        final h = Harness(async)..start();
        h.inner.online = false;
        h.wait(h.repo.sendMessage('c4', 'one'));
        h.wait(h.repo.sendMessage('c4', 'two'));
        // long enough for the reconnect backoff to reach its 30 s cap
        h.elapse(const Duration(seconds: 90));

        h.inner.online = true;
        h.repo.reconnectNow();
        h.elapse(const Duration(seconds: 2));

        final mine = h.messages('c4').where((m) => m.isMine);
        expect(mine.map((m) => m.text), containsAll(['one', 'two']));
        expect(mine.every((m) => m.status != MessageStatus.pending), isTrue);
        h.dispose();
      });
    });

    test('sending while waiting to reconnect tries the connection now', () {
      fakeAsync((async) {
        final h = Harness(async)..start();
        h.inner.online = false;
        h.elapse(const Duration(seconds: 90));
        h.inner.online = true; // no reconnectNow: the send should do it

        h.wait(h.repo.sendMessage('c4', 'hello?'));
        h.elapse(const Duration(seconds: 2));

        expect(h.messages('c4').last.status, isNot(MessageStatus.pending));
        h.dispose();
      });
    });

    test('a message saved offline survives an app restart and sends once', () {
      fakeAsync((async) {
        final store = InMemoryChatLocalDataSource();
        final first = Harness(async, store: store)..start();
        first.inner.online = false;
        first.wait(first.repo.sendMessage('c4', 'sent from the lift'));
        first.elapse(const Duration(seconds: 10));
        expect(first.messages('c4').last.status, MessageStatus.pending);

        // "Kill" the app: drop the repository, keep storage and server.
        first.wait(first.repo.dispose());
        first.inner.online = true;

        final second = Harness(async, store: store, inner: first.inner)
          ..start();
        second.elapse(const Duration(seconds: 5));

        final mine = second
            .messages('c4')
            .where((m) => m.text == 'sent from the lift');
        expect(mine, hasLength(1));
        expect(mine.single.seq, isNotNull);
        expect(second.inner.stats.storedFromMe, 1);
        second.dispose();
      });
    });

    test('fails after max attempts, then tap-to-retry sends it', () {
      fakeAsync((async) {
        final h = Harness(async)..start();
        h.server.failSends = true;
        h.wait(h.repo.sendMessage('c3', 'try me'));
        h.elapse(const Duration(seconds: 60));

        final failed = h.messages('c3').last;
        expect(failed.status, MessageStatus.failed);

        h.server.failSends = false;
        h.wait(h.repo.retryMessage(failed.clientId));
        h.elapse(const Duration(seconds: 2));

        final after = h.messages('c3').where((m) => m.text == 'try me');
        expect(after.single.clientId, failed.clientId);
        expect(after.single.seq, isNotNull);
        expect(h.inner.stats.storedFromMe, 1);
        h.dispose();
      });
    });
  });
}
