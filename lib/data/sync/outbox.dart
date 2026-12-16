import 'dart:async';

import '../../core/backoff.dart';
import '../../lumio_homework_server.dart';
import '../local/chat_local_data_source.dart';
import '../local/stored_models.dart';
import '../session/auth_session.dart';
import 'sync_engine.dart';

/// Sends locally saved messages. One lane per conversation keeps send order
/// within a chat; separate chats don't block each other.
///
/// Retries reuse the row's clientId, so the server stores each message once
/// even when a reply is lost after the server saved it.
class Outbox {
  Outbox({
    required ChatServer server,
    required AuthSession session,
    required ChatLocalDataSource store,
    required SyncEngine engine,
    required void Function(String conversationId) onChanged,
    this.maxAttempts = 5,
    Backoff Function()? backoff,
  }) : _server = server,
       _session = session,
       _store = store,
       _engine = engine,
       _onChanged = onChanged,
       _backoff = backoff ?? (() => Backoff(base: const Duration(seconds: 1)));

  /// Attempts while online before a message shows as failed.
  final int maxAttempts;

  final ChatServer _server;
  final AuthSession _session;
  final ChatLocalDataSource _store;
  final SyncEngine _engine;
  final void Function(String) _onChanged;
  final Backoff Function() _backoff;

  final Set<String> _activeLanes = {};
  final Set<String> _rerun = {};
  final Map<String, Completer<void>> _sleeping = {};

  /// Starts a lane for every chat with pending messages.
  Future<void> kick() async {
    // lanes still waiting out a retry from before the reconnect go now
    for (final c in _sleeping.values.toList()) {
      if (!c.isCompleted) c.complete();
    }
    final pending = await _store.pendingMessages();
    for (final conv in pending.map((m) => m.conversationId).toSet()) {
      unawaited(kickConversation(conv));
    }
  }

  Future<void> kickConversation(String conv) async {
    if (!_activeLanes.add(conv)) {
      _rerun.add(conv);
      return;
    }
    try {
      do {
        _rerun.remove(conv);
        final queue = (await _store.pendingMessages())
            .where((m) => m.conversationId == conv)
            .toList();
        for (final m in queue) {
          // Offline: leave it pending. The next ReadyEvent kicks us again.
          if (!_engine.isReady) return;
          if (!await _sendOne(m)) return;
        }
      } while (_rerun.contains(conv));
    } finally {
      _activeLanes.remove(conv);
    }
  }

  /// Returns false when the lane should stop (offline or signed out).
  Future<bool> _sendOne(StoredMessage m) async {
    final backoff = _backoff();
    var attempts = m.attempts;
    while (true) {
      // The echo may have confirmed it while we waited.
      final row = await _store.messageByClientId(m.clientId);
      if (row == null || row.isConfirmed || row.status != RowStatus.pending) {
        return true;
      }
      if (!_engine.isReady) return false;
      try {
        final stored = await _session.run(
          (t) => _server.send(
            t,
            OutgoingMessage(
              clientId: m.clientId,
              conversationId: m.conversationId,
              text: m.text,
              replyToId: m.replyToId,
            ),
          ),
        );
        await _engine.ingest([stored]);
        return true;
      } on SignedOutException {
        return false;
      } catch (e) {
        attempts++;
        final retry = isRetryable(e) && attempts < maxAttempts;
        await _store.setStatus(
          m.clientId,
          retry ? RowStatus.pending : RowStatus.failed,
          attempts: attempts,
        );
        _onChanged(m.conversationId);
        if (!retry) return true;
        await _sleep(m.conversationId, backoff.next());
      }
    }
  }

  Future<void> _sleep(String conv, Duration d) {
    final wake = _sleeping[conv] = Completer<void>();
    final timer = Timer(d, () {
      if (!wake.isCompleted) wake.complete();
    });
    return wake.future.whenComplete(() {
      timer.cancel();
      if (identical(_sleeping[conv], wake)) _sleeping.remove(conv);
    });
  }
}
