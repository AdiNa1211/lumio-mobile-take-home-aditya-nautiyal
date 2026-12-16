import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../lumio_homework_server.dart';
import 'chat_local_data_source.dart';
import 'stored_models.dart';

/// SQLite store. Plain sqflite, no code generation, so every query is
/// visible here. Upserts use update-then-insert inside a transaction
/// because older Android SQLite versions lack ON CONFLICT DO UPDATE.
class SqfliteChatLocalDataSource implements ChatLocalDataSource {
  SqfliteChatLocalDataSource(this._path, {DatabaseFactory? factory})
    : _factory = factory ?? databaseFactory;

  final String _path;
  final DatabaseFactory _factory;
  late final Database _db;

  @override
  Future<void> init() async {
    _db = await _factory.openDatabase(
      _path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) async {
          await db.execute('''
            CREATE TABLE messages(
              client_id TEXT PRIMARY KEY,
              server_id TEXT,
              conversation_id TEXT NOT NULL,
              seq INTEGER,
              sender TEXT NOT NULL,
              text TEXT NOT NULL,
              reply_to TEXT,
              sent_at INTEGER,
              created_at INTEGER NOT NULL,
              status TEXT NOT NULL,
              attempts INTEGER NOT NULL DEFAULT 0
            )''');
          await db.execute(
            'CREATE INDEX idx_msg_conv_seq ON messages(conversation_id, seq)',
          );
          await db.execute('CREATE INDEX idx_msg_status ON messages(status)');
          await db.execute('''
            CREATE TABLE conversations(
              id TEXT PRIMARY KEY,
              peer_phone TEXT NOT NULL,
              last_seq INTEGER NOT NULL,
              read_up_to INTEGER NOT NULL,
              reported_read_up_to INTEGER NOT NULL,
              delivered_up_to INTEGER NOT NULL,
              peer_read_up_to INTEGER NOT NULL,
              synced_up_to INTEGER NOT NULL
            )''');
          await db.execute(
            'CREATE TABLE kv(key TEXT PRIMARY KEY, value TEXT NOT NULL)',
          );
        },
      ),
    );
  }

  // ------------------------------------------------------------- session

  @override
  Future<Tokens?> readTokens() async {
    final rows = await _db.query('kv', where: 'key = ?', whereArgs: ['tokens']);
    if (rows.isEmpty) return null;
    final json = jsonDecode(rows.first['value']! as String);
    return Tokens.fromJson((json as Map).cast<String, Object?>());
  }

  @override
  Future<void> writeTokens(Tokens? tokens) async {
    if (tokens == null) {
      await _db.delete('kv', where: 'key = ?', whereArgs: ['tokens']);
      return;
    }
    await _db.insert('kv', {
      'key': 'tokens',
      'value': jsonEncode(tokens.toJson()),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  // -------------------------------------------------------- conversations

  @override
  Future<List<StoredConversation>> conversations() async =>
      (await _db.query('conversations')).map(_conv).toList();

  @override
  Future<StoredConversation?> conversation(String id) async {
    final rows = await _db.query(
      'conversations',
      where: 'id = ?',
      whereArgs: [id],
    );
    return rows.isEmpty ? null : _conv(rows.first);
  }

  @override
  Future<StoredConversation> mergeConversation(StoredConversation p) =>
      _db.transaction((txn) async {
        final rows = await txn.query(
          'conversations',
          where: 'id = ?',
          whereArgs: [p.id],
        );
        final merged = rows.isEmpty ? p : _conv(rows.first).merge(p);
        await txn.insert(
          'conversations',
          _convRow(merged),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        return merged;
      });

  // ------------------------------------------------------------- messages

  @override
  Future<void> insertPending(StoredMessage m) async {
    await _db.insert(
      'messages',
      _msgRow(m),
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  @override
  Future<void> applyServerMessages(List<ServerMessage> messages) async {
    if (messages.isEmpty) return;
    await _db.transaction((txn) async {
      for (final m in messages) {
        final updated = await txn.update(
          'messages',
          {
            'server_id': m.id,
            'seq': m.seq,
            'sent_at': m.sentAt.millisecondsSinceEpoch,
            'reply_to': m.replyToId,
            'status': RowStatus.sent.name,
          },
          where: 'client_id = ?',
          whereArgs: [m.clientId],
        );
        if (updated == 0) {
          await txn.insert('messages', _msgRow(StoredMessage.fromServer(m)));
        }
      }
    });
  }

  @override
  Future<StoredMessage?> messageByClientId(String clientId) async {
    final rows = await _db.query(
      'messages',
      where: 'client_id = ?',
      whereArgs: [clientId],
    );
    return rows.isEmpty ? null : _msg(rows.first);
  }

  @override
  Future<List<StoredMessage>> pendingMessages() async => (await _db.query(
    'messages',
    where: 'status = ? AND seq IS NULL',
    whereArgs: [RowStatus.pending.name],
    orderBy: 'created_at ASC',
  )).map(_msg).toList();

  @override
  Future<void> setStatus(
    String clientId,
    RowStatus status, {
    int? attempts,
  }) async {
    await _db.update(
      'messages',
      {'status': status.name, 'attempts': ?attempts},
      where: 'client_id = ? AND seq IS NULL',
      whereArgs: [clientId],
    );
  }

  @override
  Future<List<StoredMessage>> messages(
    String conversationId,
    int fromSeq,
  ) async => (await _db.query(
    'messages',
    where: 'conversation_id = ? AND (seq IS NULL OR seq >= ?)',
    whereArgs: [conversationId, fromSeq],
  )).map(_msg).toList();

  Future<int?> _int(String sql, List<Object?> args) async {
    final rows = await _db.rawQuery(sql, args);
    return rows.first.values.first as int?;
  }

  @override
  Future<int?> maxSeq(String conversationId) => _int(
    'SELECT MAX(seq) FROM messages WHERE conversation_id = ?',
    [conversationId],
  );

  @override
  Future<int?> minSeq(String conversationId) => _int(
    'SELECT MIN(seq) FROM messages WHERE conversation_id = ?',
    [conversationId],
  );

  @override
  Future<int> countInRange(
    String conversationId,
    int fromSeq,
    int beforeSeq,
  ) async =>
      await _int(
        'SELECT COUNT(*) FROM messages '
        'WHERE conversation_id = ? AND seq >= ? AND seq < ?',
        [conversationId, fromSeq, beforeSeq],
      ) ??
      0;

  @override
  Future<int> contiguousFrom(String conversationId, int afterSeq) async {
    final rows = await _db.rawQuery(
      'SELECT seq FROM messages WHERE conversation_id = ? AND seq > ? '
      'ORDER BY seq ASC',
      [conversationId, afterSeq],
    );
    var s = afterSeq;
    for (final r in rows) {
      if (r['seq'] != s + 1) break;
      s++;
    }
    return s;
  }

  @override
  Future<StoredMessage?> latestMessage(String conversationId) async {
    final pending = await _db.query(
      'messages',
      where: 'conversation_id = ? AND seq IS NULL',
      whereArgs: [conversationId],
      orderBy: 'created_at DESC',
      limit: 1,
    );
    if (pending.isNotEmpty) return _msg(pending.first);
    final confirmed = await _db.query(
      'messages',
      where: 'conversation_id = ? AND seq IS NOT NULL',
      whereArgs: [conversationId],
      orderBy: 'seq DESC',
      limit: 1,
    );
    return confirmed.isEmpty ? null : _msg(confirmed.first);
  }

  @override
  Future<int> countIncoming(
    String conversationId,
    int afterSeq,
    String myPhone,
  ) async =>
      await _int(
        'SELECT COUNT(*) FROM messages '
        'WHERE conversation_id = ? AND seq > ? AND sender != ?',
        [conversationId, afterSeq, myPhone],
      ) ??
      0;

  // -------------------------------------------------------------- mapping

  static StoredConversation _conv(Map<String, Object?> r) => StoredConversation(
    id: r['id']! as String,
    peerPhone: r['peer_phone']! as String,
    lastSeq: r['last_seq']! as int,
    readUpTo: r['read_up_to']! as int,
    reportedReadUpTo: r['reported_read_up_to']! as int,
    deliveredUpTo: r['delivered_up_to']! as int,
    peerReadUpTo: r['peer_read_up_to']! as int,
    syncedUpTo: r['synced_up_to']! as int,
  );

  static Map<String, Object?> _convRow(StoredConversation c) => {
    'id': c.id,
    'peer_phone': c.peerPhone,
    'last_seq': c.lastSeq,
    'read_up_to': c.readUpTo,
    'reported_read_up_to': c.reportedReadUpTo,
    'delivered_up_to': c.deliveredUpTo,
    'peer_read_up_to': c.peerReadUpTo,
    'synced_up_to': c.syncedUpTo,
  };

  static StoredMessage _msg(Map<String, Object?> r) {
    final sentAt = r['sent_at'] as int?;
    return StoredMessage(
      clientId: r['client_id']! as String,
      serverId: r['server_id'] as String?,
      conversationId: r['conversation_id']! as String,
      seq: r['seq'] as int?,
      senderPhone: r['sender']! as String,
      text: r['text']! as String,
      replyToId: r['reply_to'] as String?,
      sentAt: sentAt == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(sentAt, isUtc: true),
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        r['created_at']! as int,
        isUtc: true,
      ),
      status: RowStatus.values.byName(r['status']! as String),
      attempts: r['attempts']! as int,
    );
  }

  static Map<String, Object?> _msgRow(StoredMessage m) => {
    'client_id': m.clientId,
    'server_id': m.serverId,
    'conversation_id': m.conversationId,
    'seq': m.seq,
    'sender': m.senderPhone,
    'text': m.text,
    'reply_to': m.replyToId,
    'sent_at': m.sentAt?.millisecondsSinceEpoch,
    'created_at': m.createdAt.millisecondsSinceEpoch,
    'status': m.status.name,
    'attempts': m.attempts,
  };
}
