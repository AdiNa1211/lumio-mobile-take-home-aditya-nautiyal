import '../../lumio_homework_server.dart';

/// Outbox state of a row. Messages from the server are always [sent].
enum RowStatus { pending, failed, sent }

/// One message row in local storage.
class StoredMessage {
  const StoredMessage({
    required this.clientId,
    required this.conversationId,
    required this.senderPhone,
    required this.text,
    required this.createdAt,
    required this.status,
    this.serverId,
    this.seq,
    this.sentAt,
    this.replyToId,
    this.attempts = 0,
  });

  factory StoredMessage.fromServer(ServerMessage m, {DateTime? createdAt}) =>
      StoredMessage(
        clientId: m.clientId,
        serverId: m.id,
        conversationId: m.conversationId,
        seq: m.seq,
        senderPhone: m.senderPhone,
        text: m.text,
        replyToId: m.replyToId,
        sentAt: m.sentAt,
        createdAt: createdAt ?? m.sentAt,
        status: RowStatus.sent,
      );

  final String clientId;
  final String? serverId;
  final String conversationId;
  final int? seq;
  final String senderPhone;
  final String text;
  final String? replyToId;

  /// Server time, set once confirmed. Only for display.
  final DateTime? sentAt;

  /// Local time the row was created. Orders unconfirmed rows only.
  final DateTime createdAt;
  final RowStatus status;
  final int attempts;

  bool get isConfirmed => seq != null;

  /// Copy with the server's fields; local createdAt and text stay.
  StoredMessage confirmedBy(ServerMessage m) => StoredMessage(
    clientId: clientId,
    serverId: m.id,
    conversationId: conversationId,
    seq: m.seq,
    senderPhone: senderPhone,
    text: text,
    replyToId: m.replyToId,
    sentAt: m.sentAt,
    createdAt: createdAt,
    status: RowStatus.sent,
    attempts: attempts,
  );

  StoredMessage copyWith({RowStatus? status, int? attempts}) => StoredMessage(
    clientId: clientId,
    serverId: serverId,
    conversationId: conversationId,
    seq: seq,
    senderPhone: senderPhone,
    text: text,
    replyToId: replyToId,
    sentAt: sentAt,
    createdAt: createdAt,
    status: status ?? this.status,
    attempts: attempts ?? this.attempts,
  );
}

/// Per-conversation sync state. Every counter only moves up.
class StoredConversation {
  const StoredConversation({
    required this.id,
    required this.peerPhone,
    this.lastSeq = 0,
    this.readUpTo = 0,
    this.reportedReadUpTo = 0,
    this.deliveredUpTo = 0,
    this.peerReadUpTo = 0,
    this.syncedUpTo = 0,
  });

  final String id;
  final String peerPhone;

  /// Highest seq known to exist on the server.
  final int lastSeq;

  /// How far the user has read, locally (may be ahead of the server).
  final int readUpTo;

  /// How far the server says we have read.
  final int reportedReadUpTo;

  /// Receipts for MY messages: the peer got / read up to this seq.
  final int deliveredUpTo;
  final int peerReadUpTo;

  /// Every seq from the oldest loaded page up to here is stored.
  /// 0 means the conversation has never been loaded.
  final int syncedUpTo;

  /// Field-wise max, so late or duplicate updates can never move anything
  /// backwards.
  StoredConversation merge(StoredConversation o) => StoredConversation(
    id: id,
    peerPhone: o.peerPhone.isNotEmpty ? o.peerPhone : peerPhone,
    lastSeq: _max(lastSeq, o.lastSeq),
    readUpTo: _max(readUpTo, o.readUpTo),
    reportedReadUpTo: _max(reportedReadUpTo, o.reportedReadUpTo),
    deliveredUpTo: _max(
      _max(deliveredUpTo, o.deliveredUpTo),
      _max(peerReadUpTo, o.peerReadUpTo),
    ),
    peerReadUpTo: _max(peerReadUpTo, o.peerReadUpTo),
    syncedUpTo: _max(syncedUpTo, o.syncedUpTo),
  );

  static int _max(int a, int b) => a > b ? a : b;
}
