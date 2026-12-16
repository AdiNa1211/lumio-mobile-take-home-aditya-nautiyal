import 'dart:async';
import 'dart:math';

import 'package:clock/clock.dart';
import 'package:fake_async/fake_async.dart';
import 'package:lumio_chat/core/backoff.dart';
import 'package:lumio_chat/data/local/in_memory_chat_local_data_source.dart';
import 'package:lumio_chat/data/repositories/chat_repository_impl.dart';
import 'package:lumio_chat/data/session/auth_session.dart';
import 'package:lumio_chat/domain/entities/chat_message.dart';
import 'package:lumio_chat/domain/entities/connection_status.dart';
import 'package:lumio_chat/lumio_homework_server.dart';

import 'test_server.dart';

/// Builds the real data layer on the quiet fake server, in fake time.
class Harness {
  Harness(
    this.async, {
    FakeServerConfig config = FakeServerConfig.quiet,
    bool manualConnection = false,
    InMemoryChatLocalDataSource? store,
    FakeChatServer? inner,
  }) : store = store ?? InMemoryChatLocalDataSource() {
    final real = inner ?? FakeChatServer(config: config, now: clock.now);
    server = TestServer(real, manualConnection: manualConnection);
    session = AuthSession(server: server, store: this.store);
  }

  final FakeAsync async;
  final InMemoryChatLocalDataSource store;
  late final TestServer server;
  late final AuthSession session;
  late ChatRepositoryImpl repo;

  FakeChatServer get inner => server.inner;

  /// Restores (or signs in), builds the repository and waits for Ready.
  void start({bool signIn = true}) {
    wait(session.restore());
    if (signIn && !session.isSignedIn) wait(session.signIn());
    repo = ChatRepositoryImpl(
      server: server,
      store: store,
      session: session,
      reconnectBackoff: Backoff(random: Random(1)),
      retryBackoff: () => Backoff(random: Random(2)),
    );
    elapse(const Duration(seconds: 1));
  }

  void elapse(Duration d) {
    // Small steps so zero-latency timers and microtasks interleave.
    final end = async.elapsed + d;
    while (async.elapsed < end) {
      async.elapse(const Duration(milliseconds: 10));
    }
  }

  /// Runs [f] to completion in fake time.
  T wait<T>(Future<T> f, {Duration max = const Duration(seconds: 60)}) {
    late T value;
    Object? error;
    var done = false;
    f.then(
      (v) {
        value = v;
        done = true;
      },
      onError: (Object e) {
        error = e;
        done = true;
      },
    );
    final end = async.elapsed + max;
    async.flushMicrotasks();
    while (!done && async.elapsed < end) {
      async.elapse(const Duration(milliseconds: 10));
    }
    if (!done) throw StateError('future did not complete in fake time');
    if (error != null) throw error!;
    return value;
  }

  List<ChatMessage> messages(String conv, {int fromSeq = 1}) =>
      wait(repo.messages(conv, fromSeq: fromSeq));

  bool get online => repo.connectionStatus == ConnectionStatus.online;

  void dispose() {
    unawaited(repo.dispose());
    inner.dispose();
    async.flushMicrotasks();
  }
}
