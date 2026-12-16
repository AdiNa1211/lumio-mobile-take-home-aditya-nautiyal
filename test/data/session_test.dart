import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumio_chat/data/session/auth_session.dart';
import 'package:lumio_chat/domain/entities/session_status.dart';
import 'package:lumio_chat/lumio_homework_server.dart';

import '../helpers/harness.dart';

void main() {
  group('AuthSession', () {
    test('two calls hitting AuthExpired at once share exactly one refresh', () {
      fakeAsync((async) {
        final h = Harness(async);
        h.wait(h.session.restore());
        h.wait(h.session.signIn());
        h.inner.expireAccessTokenNow();

        final a = h.session.run(h.server.fetchConversations);
        final b = h.session.run((t) => h.server.fetchReceipts(t, 'c2'));
        final results = h.wait(Future.wait<Object>([a, b]));

        expect(h.inner.stats.refreshCalls, 1);
        expect(h.inner.stats.invalidRefreshes, 0);
        expect(results[0] as List<Conversation>, hasLength(5));
        expect(h.session.status, SessionStatus.signedIn);
        h.inner.dispose();
      });
    });

    test('sign-in retries a flaky network call instead of failing', () {
      fakeAsync((async) {
        final h = Harness(async);
        h.wait(h.session.restore());
        h.server.failNextSignIns = 2;
        h.wait(h.session.signIn());
        expect(h.session.status, SessionStatus.signedIn);
        h.inner.dispose();
      });
    });

    test('a call that starts after the refresh reuses the new token', () {
      fakeAsync((async) {
        final h = Harness(async);
        h.wait(h.session.restore());
        h.wait(h.session.signIn());
        h.inner.expireAccessTokenNow();
        h.wait(h.session.run(h.server.fetchConversations));
        h.wait(h.session.run(h.server.fetchConversations));
        expect(h.inner.stats.refreshCalls, 1);
        h.inner.dispose();
      });
    });

    test('a network failure during refresh keeps the session', () {
      fakeAsync((async) {
        final h = Harness(async);
        h.wait(h.session.restore());
        h.wait(h.session.signIn());
        h.inner.expireAccessTokenNow();
        h.server.failNextRefreshes = 1;

        expect(
          () => h.wait(h.session.run(h.server.fetchConversations)),
          throwsA(isA<NetworkException>()),
        );
        expect(h.session.status, SessionStatus.signedIn);

        // The refresh token was not rotated, so the next try works.
        final convs = h.wait(h.session.run(h.server.fetchConversations));
        expect(convs, hasLength(5));
        expect(h.inner.stats.invalidRefreshes, 0);
        h.inner.dispose();
      });
    });

    test('only InvalidRefreshException signs the user out', () {
      fakeAsync((async) {
        final h = Harness(async);
        h.wait(h.session.restore());
        h.wait(h.session.signIn());
        h.inner.revokeRefreshToken();
        h.inner.expireAccessTokenNow();

        expect(
          () => h.wait(h.session.run(h.server.fetchConversations)),
          throwsA(isA<SignedOutException>()),
        );
        expect(h.session.status, SessionStatus.revoked);
        expect(h.wait(h.store.readTokens()), isNull);
        h.inner.dispose();
      });
    });
  });
}
