import '../../lumio_homework_server.dart';
import 'chat_local_data_source.dart';
import 'stored_models.dart';

/// Same contract as the SQLite store, in memory. Used by unit tests (real
/// file IO doesn't run under fake_async) and handy for demos.
class InMemoryChatLocalDataSource implements ChatLocalDataSource {
  final Map<String, StoredMessage> _rows = {};
  final Map<String, StoredConversation> _convs = {};
  Tokens? _tokens;

  @override
  Future<void> init() async {}

  @override
  Future<Tokens?> readTokens() async => _tokens;

  @override
  Future<void> writeTokens(Tokens? tokens) async => _tokens = tokens;

  @override
  Future<List<StoredConversation>> conversations() async =>
      _convs.values.toList();

  @override
  Future<StoredConversation?> conversation(String id) async => _convs[id];

  @override
  Future<StoredConversation> mergeConversation(StoredConversation p) async {
    final existing = _convs[p.id];
    return _convs[p.id] = existing == null ? p : existing.merge(p);
  }

  @override
  Future<void> insertPending(StoredMessage message) async {
    _rows.putIfAbsent(message.clientId, () => message);
  }

  @override
  Future<void> applyServerMessages(List<ServerMessage> messages) async {
    for (final m in messages) {
      final existing = _rows[m.clientId];
      _rows[m.clientId] = existing == null
          ? StoredMessage.fromServer(m)
          : existing.confirmedBy(m);
    }
  }

  @override
  Future<StoredMessage?> messageByClientId(String clientId) async =>
      _rows[clientId];

  @override
  Future<List<StoredMessage>> pendingMessages() async =>
      _rows.values.where((r) => r.status == RowStatus.pending).toList()
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

  @override
  Future<void> setStatus(
    String clientId,
    RowStatus status, {
    int? attempts,
  }) async {
    final row = _rows[clientId];
    if (row == null || row.isConfirmed) return;
    _rows[clientId] = row.copyWith(status: status, attempts: attempts);
  }

  Iterable<StoredMessage> _inConv(String id) =>
      _rows.values.where((r) => r.conversationId == id);

  @override
  Future<List<StoredMessage>> messages(
    String conversationId,
    int fromSeq,
  ) async => _inConv(
    conversationId,
  ).where((r) => r.seq == null || r.seq! >= fromSeq).toList();

  @override
  Future<int?> maxSeq(String conversationId) async {
    int? best;
    for (final r in _inConv(conversationId)) {
      if (r.seq != null && (best == null || r.seq! > best)) best = r.seq;
    }
    return best;
  }

  @override
  Future<int?> minSeq(String conversationId) async {
    int? best;
    for (final r in _inConv(conversationId)) {
      if (r.seq != null && (best == null || r.seq! < best)) best = r.seq;
    }
    return best;
  }

  @override
  Future<int> countInRange(
    String conversationId,
    int fromSeq,
    int beforeSeq,
  ) async => _inConv(conversationId)
      .where((r) => r.seq != null && r.seq! >= fromSeq && r.seq! < beforeSeq)
      .length;

  @override
  Future<int> contiguousFrom(String conversationId, int afterSeq) async {
    final seqs = _inConv(conversationId).map((r) => r.seq).nonNulls.toSet();
    var s = afterSeq;
    while (seqs.contains(s + 1)) {
      s++;
    }
    return s;
  }

  @override
  Future<StoredMessage?> latestMessage(String conversationId) async {
    StoredMessage? confirmed;
    StoredMessage? unconfirmed;
    for (final r in _inConv(conversationId)) {
      if (r.isConfirmed) {
        if (confirmed == null || r.seq! > confirmed.seq!) confirmed = r;
      } else if (unconfirmed == null ||
          r.createdAt.isAfter(unconfirmed.createdAt)) {
        unconfirmed = r;
      }
    }
    return unconfirmed ?? confirmed;
  }

  @override
  Future<int> countIncoming(
    String conversationId,
    int afterSeq,
    String myPhone,
  ) async => _inConv(conversationId)
      .where(
        (r) => r.seq != null && r.seq! > afterSeq && r.senderPhone != myPhone,
      )
      .length;
}
