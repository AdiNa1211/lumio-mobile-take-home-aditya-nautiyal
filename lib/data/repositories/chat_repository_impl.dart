import 'dart:async';

import 'package:clock/clock.dart';
import 'package:uuid/uuid.dart';

import '../../core/backoff.dart';
import '../../domain/entities/chat_message.dart';
import '../../domain/entities/connection_status.dart';
import '../../domain/entities/conversation_summary.dart';
import '../../domain/entities/message_status.dart';
import '../../domain/entities/session_status.dart';
import '../../domain/repositories/chat_repository.dart';
import '../../lumio_homework_server.dart';
import '../local/chat_local_data_source.dart';
import '../local/stored_models.dart';
import '../session/auth_session.dart';
import '../sync/outbox.dart';
import '../sync/sync_engine.dart';

/// The one place the UI talks to for chat data. Reads always come from
/// local storage; the sync engine and outbox keep that storage up to date.
class ChatRepositoryImpl implements ChatRepository {
  ChatRepositoryImpl({
    required ChatServer server,
    required ChatLocalDataSource store,
    required AuthSession session,
    Backoff? reconnectBackoff,
    Backoff Function()? retryBackoff,
    int maxSendAttempts = 5,
  }) : _store = store,
       _myPhone = server.myPhone {
    _engine = SyncEngine(
      server: server,
      session: session,
      store: store,
      onChanged: _notify,
      reconnectBackoff: reconnectBackoff,
      catchUpBackoff: retryBackoff,
    );
    _outbox = Outbox(
      server: server,
      session: session,
      store: store,
      engine: _engine,
      onChanged: _notify,
      maxAttempts: maxSendAttempts,
      backoff: retryBackoff,
    );
    _readySub = _engine.onReady.listen((_) => unawaited(_outbox.kick()));
    _sessionSub = session.statusChanges.listen(_onSession);
    _onSession(session.status);
  }

  final ChatLocalDataSource _store;
  final String _myPhone;
  late final SyncEngine _engine;
  late final Outbox _outbox;
  late final StreamSubscription<void> _readySub;
  late final StreamSubscription<SessionStatus> _sessionSub;
  final _changes = StreamController<String>.broadcast();
  final _uuid = const Uuid();

  void _onSession(SessionStatus s) {
    if (s == SessionStatus.signedIn) {
      _engine.start();
    } else {
      _engine.stop();
    }
  }

  void _notify(String conversationId) {
    if (!_changes.isClosed) _changes.add(conversationId);
  }

  @override
  ConnectionStatus get connectionStatus => _engine.status;

  @override
  Stream<ConnectionStatus> get connectionChanges => _engine.statusChanges;

  @override
  Stream<String> get changes => _changes.stream;

  @override
  Future<void> get firstSync => _engine.firstListSync;

  /// Call when connectivity returns so we don't sit out a long backoff.
  void reconnectNow() => _engine.reconnectNow();

  // ------------------------------------------------------------- reading

  @override
  Future<List<ConversationSummary>> conversations() async {
    final list = <ConversationSummary>[];
    for (final c in await _store.conversations()) {
      final s = await _summary(c);
      if (s != null) list.add(s);
    }
    list.sort((a, b) {
      final x = a.lastActivity, y = b.lastActivity;
      if (x == null && y == null) return a.id.compareTo(b.id);
      if (x == null) return 1;
      if (y == null) return -1;
      return y.compareTo(x);
    });
    return list;
  }

  @override
  Future<ConversationSummary?> conversation(String conversationId) async {
    final c = await _store.conversation(conversationId);
    return c == null ? null : _summary(c);
  }

  Future<ConversationSummary?> _summary(StoredConversation c) async {
    // Rows created by a receipt before the conversation list arrived.
    if (c.peerPhone.isEmpty) return null;
    final last = await _store.latestMessage(c.id);
    final int unread;
    if (c.syncedUpTo == 0) {
      unread = c.lastSeq - c.readUpTo;
    } else {
      final stored = await _store.countIncoming(c.id, c.readUpTo, _myPhone);
      final top = await _store.maxSeq(c.id) ?? 0;
      unread = stored + (c.lastSeq > top ? c.lastSeq - top : 0);
    }
    return ConversationSummary(
      id: c.id,
      peerPhone: c.peerPhone,
      unreadCount: unread < 0 ? 0 : unread,
      lastMessageText: last?.text,
      lastMessageIsMine: last?.senderPhone == _myPhone,
      lastMessageStatus: last == null ? null : _statusOf(last, c),
      lastActivity: last == null ? null : (last.sentAt ?? last.createdAt),
    );
  }

  @override
  Future<List<ChatMessage>> messages(
    String conversationId, {
    int fromSeq = 1,
  }) async {
    final c = await _store.conversation(conversationId);
    final rows = await _store.messages(conversationId, fromSeq);
    // Order by seq; unconfirmed rows have none yet and go last, by creation.
    rows.sort((a, b) {
      if (a.seq != null && b.seq != null) return a.seq!.compareTo(b.seq!);
      if (a.seq != null) return -1;
      if (b.seq != null) return 1;
      return a.createdAt.compareTo(b.createdAt);
    });
    return [for (final r in rows) _toEntity(r, c)];
  }

  ChatMessage _toEntity(StoredMessage r, StoredConversation? c) => ChatMessage(
    clientId: r.clientId,
    serverId: r.serverId,
    conversationId: r.conversationId,
    seq: r.seq,
    text: r.text,
    isMine: r.senderPhone == _myPhone,
    status: _statusOf(r, c),
    time: r.sentAt ?? r.createdAt,
    replyToId: r.replyToId,
  );

  /// Ticks come from the conversation's receipt counters, not from
  /// individual events, so a missed ReceiptEvent can't leave a stale tick.
  MessageStatus _statusOf(StoredMessage r, StoredConversation? c) {
    if (!r.isConfirmed) {
      return r.status == RowStatus.failed
          ? MessageStatus.failed
          : MessageStatus.pending;
    }
    final seq = r.seq!;
    if (c != null && seq <= c.peerReadUpTo) return MessageStatus.read;
    if (c != null && seq <= c.deliveredUpTo) return MessageStatus.delivered;
    return MessageStatus.sent;
  }

  @override
  Future<int> initialWindowStart(String conversationId) async {
    final c = await _store.conversation(conversationId);
    if (c != null && c.syncedUpTo == 0 && _engine.isReady) {
      try {
        await _engine.syncTail(conversationId);
      } catch (_) {
        // Shown empty for now; the next catch-up fills it.
      }
    }
    final top = await _store.maxSeq(conversationId);
    if (top == null) return 1;
    final start = top - SyncEngine.initialPageSize + 1;
    return start < 1 ? 1 : start;
  }

  @override
  Future<bool> ensureHistory(
    String conversationId,
    int fromSeq,
    int beforeSeq,
  ) => _engine.fetchOlder(conversationId, fromSeq, beforeSeq);

  // ------------------------------------------------------------- writing

  @override
  Future<void> sendMessage(String conversationId, String text) async {
    final now = clock.now().toUtc();
    await _store.insertPending(
      StoredMessage(
        clientId: _uuid.v4(),
        conversationId: conversationId,
        senderPhone: _myPhone,
        text: text,
        createdAt: now,
        status: RowStatus.pending,
      ),
    );
    _notify(conversationId);
    // the user is waiting on this one, so try the connection again now
    _engine.reconnectNow(resetBackoff: false);
    unawaited(_outbox.kickConversation(conversationId));
  }

  @override
  Future<void> retryMessage(String clientId) async {
    final row = await _store.messageByClientId(clientId);
    if (row == null || row.isConfirmed) return;
    await _store.setStatus(clientId, RowStatus.pending, attempts: 0);
    _notify(row.conversationId);
    unawaited(_outbox.kickConversation(row.conversationId));
  }

  @override
  Future<void> markRead(String conversationId, int upToSeq) async {
    final before = await _store.conversation(conversationId);
    if (before != null && upToSeq <= before.readUpTo) return;
    await _store.mergeConversation(
      StoredConversation(id: conversationId, peerPhone: '', readUpTo: upToSeq),
    );
    _engine.reportRead(conversationId, upToSeq);
    _notify(conversationId);
  }

  Future<void> dispose() async {
    // Not awaited: broadcast cancels finish at once, and their futures live
    // in the root zone, which would escape fake_async in tests.
    unawaited(_readySub.cancel());
    unawaited(_sessionSub.cancel());
    await _engine.dispose();
    await _changes.close();
  }
}
