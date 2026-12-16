import 'dart:async';

import '../../core/backoff.dart';
import '../../domain/entities/connection_status.dart';
import '../../lumio_homework_server.dart';
import '../local/chat_local_data_source.dart';
import '../local/stored_models.dart';
import '../session/auth_session.dart';

/// Keeps local storage in step with the server.
///
/// * Holds one live connection and reconnects with backoff when it drops.
/// * After every ReadyEvent: catch-up (fetchConversations, fetchSince for
///   each chat, fetchReceipts) and re-sends any read position the server
///   hasn't recorded.
/// * Writes every server message through [ingest], the single entry point
///   that dedupes by clientId and tracks gaps by seq.
class SyncEngine {
  SyncEngine({
    required ChatServer server,
    required AuthSession session,
    required ChatLocalDataSource store,
    required void Function(String conversationId) onChanged,
    Backoff? reconnectBackoff,
    Backoff Function()? catchUpBackoff,
  }) : _server = server,
       _session = session,
       _store = store,
       _onChanged = onChanged,
       _reconnect = reconnectBackoff ?? Backoff(),
       _catchUpBackoff = catchUpBackoff ?? Backoff.new;

  static const initialPageSize = 50;
  static const catchUpPageSize = 100;

  final ChatServer _server;
  final AuthSession _session;
  final ChatLocalDataSource _store;
  final void Function(String) _onChanged;
  final Backoff _reconnect;
  final Backoff Function() _catchUpBackoff;

  final _statusCtrl = StreamController<ConnectionStatus>.broadcast();
  final _readyCtrl = StreamController<void>.broadcast();
  final _listSynced = Completer<void>();
  Completer<void>? _wake;
  final Map<String, Future<void>> _tailSyncs = {};
  final Set<String> _tailRerun = {};

  ConnectionStatus _status = ConnectionStatus.stopped;
  ChatConnection? _conn;
  bool _ready = false;
  bool _running = false;
  int _generation = 0;
  Future<void> _eventChain = Future.value();

  ConnectionStatus get status => _status;
  Stream<ConnectionStatus> get statusChanges => _statusCtrl.stream;

  /// Fires after each ReadyEvent; the outbox uses it to resume.
  Stream<void> get onReady => _readyCtrl.stream;

  /// Completes once the server's conversation list has been saved locally.
  Future<void> get firstListSync => _listSynced.future;

  /// True between ReadyEvent and the connection closing.
  bool get isReady => _ready;

  void start() {
    if (_running) return;
    _running = true;
    unawaited(_connectLoop(++_generation));
  }

  void stop() {
    _running = false;
    _generation++;
    reconnectNow();
    _ready = false;
    _conn?.close();
    _conn = null;
    _setStatus(ConnectionStatus.stopped);
  }

  // ------------------------------------------------------- connection loop

  bool _alive(int gen) => _running && gen == _generation;

  Future<void> _connectLoop(int gen) async {
    while (_alive(gen)) {
      _setStatus(ConnectionStatus.connecting);
      var gotReady = false;
      try {
        final conn = await _session.run(_server.connect);
        if (!_alive(gen)) {
          conn.close();
          return;
        }
        _conn = conn;
        gotReady = await _pump(conn);
      } on SignedOutException {
        stop();
        return;
      } catch (_) {
        // Network or expired token: fall through to backoff and try again.
      }
      _conn = null;
      _ready = false;
      if (!_alive(gen)) return;
      if (gotReady) _reconnect.reset();
      _setStatus(ConnectionStatus.waitingToRetry);
      await _sleep(_reconnect.next());
    }
  }

  /// Backoff wait that [reconnectNow] can cut short.
  Future<void> _sleep(Duration d) {
    final wake = _wake = Completer<void>();
    final timer = Timer(d, () {
      if (!wake.isCompleted) wake.complete();
    });
    return wake.future.whenComplete(() {
      timer.cancel();
      if (identical(_wake, wake)) _wake = null;
    });
  }

  /// Skips the rest of the backoff wait, e.g. when the network comes back.
  void reconnectNow({bool resetBackoff = true}) {
    if (resetBackoff) _reconnect.reset();
    final wake = _wake;
    if (wake != null && !wake.isCompleted) wake.complete();
  }

  /// Listens until the stream closes. Returns whether Ready was seen.
  Future<bool> _pump(ChatConnection conn) {
    final done = Completer<bool>();
    var gotReady = false;
    conn.events.listen(
      (event) {
        if (event is ReadyEvent) gotReady = true;
        // Handle events one at a time so storage writes stay in order.
        _eventChain = _eventChain
            .then((_) => _handle(conn, event))
            .catchError((Object _) {});
      },
      onError: (Object _) {},
      onDone: () => done.complete(gotReady),
    );
    return done.future;
  }

  Future<void> _handle(ChatConnection conn, ServerEvent event) async {
    if (!identical(conn, _conn)) return;
    switch (event) {
      case ReadyEvent():
        _ready = true;
        _setStatus(ConnectionStatus.online);
        _readyCtrl.add(null);
        unawaited(_catchUpLoop(conn));
      case MessageEvent(:final message):
        await ingest([message]);
      case ReceiptEvent(:final conversationId, :final kind, :final upToSeq):
        await _store.mergeConversation(
          StoredConversation(
            id: conversationId,
            peerPhone: '',
            deliveredUpTo: upToSeq,
            peerReadUpTo: kind == ReceiptKind.read ? upToSeq : 0,
          ),
        );
        _onChanged(conversationId);
    }
  }

  // ---------------------------------------------------------------- ingest

  /// Stores server messages from any source (live, catch-up, send replies,
  /// history). Duplicates collapse on clientId; seq gaps trigger a
  /// fetchSince so missing messages are filled in.
  Future<void> ingest(
    List<ServerMessage> messages, {
    bool fillGaps = true,
  }) async {
    if (messages.isEmpty) return;
    await _store.applyServerMessages(messages);
    final newest = <String, int>{};
    for (final m in messages) {
      final s = newest[m.conversationId] ?? 0;
      if (m.seq > s) newest[m.conversationId] = m.seq;
    }
    for (final MapEntry(key: conv, value: seq) in newest.entries) {
      var c = await _store.mergeConversation(
        StoredConversation(id: conv, peerPhone: '', lastSeq: seq),
      );
      if (c.syncedUpTo > 0) {
        final upTo = await _store.contiguousFrom(conv, c.syncedUpTo);
        if (upTo > c.syncedUpTo) {
          c = await _store.mergeConversation(
            StoredConversation(id: conv, peerPhone: '', syncedUpTo: upTo),
          );
        }
      }
      if (fillGaps && _ready && c.lastSeq > c.syncedUpTo) _fillGap(conv);
      _onChanged(conv);
    }
  }

  void _fillGap(String conv) {
    if (_tailSyncs.containsKey(conv)) {
      _tailRerun.add(conv);
      return;
    }
    unawaited(syncTail(conv).catchError((Object _) {}));
  }

  // --------------------------------------------------------------- catch-up

  Future<void> _catchUpLoop(ChatConnection conn) async {
    final backoff = _catchUpBackoff();
    while (identical(conn, _conn) && _ready) {
      try {
        await _catchUp();
        return;
      } on SignedOutException {
        return;
      } catch (_) {
        await Future<void>.delayed(backoff.next());
      }
    }
  }

  Future<void> _catchUp() async {
    final remote = await _session.run(_server.fetchConversations);
    for (final r in remote) {
      await _store.mergeConversation(
        StoredConversation(
          id: r.id,
          peerPhone: r.peerPhone,
          lastSeq: r.lastSeq,
          readUpTo: r.readUpTo,
          reportedReadUpTo: r.readUpTo,
        ),
      );
      _onChanged(r.id);
    }
    if (!_listSynced.isCompleted) _listSynced.complete();
    await Future.wait(remote.map((r) => _catchUpConversation(r.id)));
  }

  Future<void> _catchUpConversation(String conv) async {
    await syncTail(conv);
    // Receipts are only pushed live, so fetch them: ticks stay right even if
    // a ReceiptEvent was lost while we were away.
    final receipts = await _session.run((t) => _server.fetchReceipts(t, conv));
    final c = await _store.mergeConversation(
      StoredConversation(
        id: conv,
        peerPhone: '',
        deliveredUpTo: receipts.deliveredUpTo,
        peerReadUpTo: receipts.readUpTo,
      ),
    );
    if (c.readUpTo > c.reportedReadUpTo) reportRead(conv, c.readUpTo);
    _onChanged(conv);
  }

  /// Fetches everything after the synced tail. A chat never loaded before
  /// gets its newest page first, so a 5,000 message chat costs one page.
  /// Calls for the same chat share one run.
  Future<void> syncTail(String conv) {
    final running = _tailSyncs[conv];
    if (running != null) return running;
    // Block body on purpose: an arrow would return the removed Future and
    // whenComplete would wait on itself forever.
    final run = _syncTail(conv).whenComplete(() {
      _tailSyncs.remove(conv);
    });
    _tailSyncs[conv] = run;
    return run.then((_) {
      if (_tailRerun.remove(conv) && _ready) _fillGap(conv);
    });
  }

  Future<void> _syncTail(String conv) async {
    var c = await _store.conversation(conv);
    if (c == null) return;
    if (c.syncedUpTo == 0) {
      final page = await _session.run(
        (t) => _server.fetchBefore(
          t,
          conv,
          c!.lastSeq + 1,
          limit: initialPageSize,
        ),
      );
      if (page.isEmpty) return;
      await ingest(page, fillGaps: false);
      // fetchBefore is newest first, so page.first has the top seq.
      final top = await _store.contiguousFrom(conv, page.first.seq);
      c = await _store.mergeConversation(
        StoredConversation(id: conv, peerPhone: '', syncedUpTo: top),
      );
    }
    while (true) {
      final from = c!.syncedUpTo;
      final page = await _session.run(
        (t) => _server.fetchSince(t, conv, from, limit: catchUpPageSize),
      );
      await ingest(page, fillGaps: false);
      c = await _store.conversation(conv);
      if (page.length < catchUpPageSize || c!.syncedUpTo <= from) break;
    }
  }

  // ------------------------------------------------------------ history

  /// Loads older messages in [fromSeq, beforeSeq). Returns false on failure.
  Future<bool> fetchOlder(String conv, int fromSeq, int beforeSeq) async {
    final want = beforeSeq - fromSeq;
    if (want <= 0) return true;
    final have = await _store.countInRange(conv, fromSeq, beforeSeq);
    if (have >= want) return true;
    try {
      final page = await _session.run(
        (t) => _server.fetchBefore(t, conv, beforeSeq, limit: want),
      );
      await ingest(page, fillGaps: false);
      return true;
    } on SignedOutException {
      return false;
    } catch (e) {
      if (isRetryable(e)) return false;
      rethrow;
    }
  }

  // ------------------------------------------------------------- receipts

  /// Fire-and-forget. Sent only after ReadyEvent; anything sent while not
  /// ready is caught up on the next Ready instead.
  void reportRead(String conv, int upToSeq) {
    final conn = _conn;
    if (_ready && conn != null) conn.markRead(conv, upToSeq);
  }

  void _setStatus(ConnectionStatus s) {
    if (_status == s) return;
    _status = s;
    _statusCtrl.add(s);
  }

  Future<void> dispose() async {
    stop();
    await _statusCtrl.close();
    await _readyCtrl.close();
  }
}
