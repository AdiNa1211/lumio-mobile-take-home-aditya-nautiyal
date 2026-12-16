import 'dart:async';

import 'package:lumio_chat/lumio_homework_server.dart';

/// Wraps the real FakeChatServer and adds scripted faults, plus an optional
/// hand-driven connection for event-ordering tests.
class TestServer implements ChatServer {
  TestServer(this.inner, {this.manualConnection = false});

  final FakeChatServer inner;
  final bool manualConnection;

  /// The next N send() calls store the message, then throw.
  int loseNextSendReplies = 0;

  /// send() throws before reaching the server while true.
  bool failSends = false;

  /// The next N signIn() calls throw NetworkException.
  int failNextSignIns = 0;

  /// The next N refresh() calls throw NetworkException.
  int failNextRefreshes = 0;

  final List<ManualConnection> connections = [];
  final List<String> sentClientIds = [];

  ManualConnection get lastConnection => connections.last;

  @override
  String get myPhone => inner.myPhone;

  @override
  Future<Tokens> signIn() async {
    if (failNextSignIns > 0) {
      failNextSignIns--;
      throw const NetworkException('scripted sign-in failure');
    }
    return inner.signIn();
  }

  @override
  Future<Tokens> refresh(String refreshToken) async {
    if (failNextRefreshes > 0) {
      failNextRefreshes--;
      inner.stats.refreshCalls++;
      throw const NetworkException('scripted refresh failure');
    }
    return inner.refresh(refreshToken);
  }

  @override
  Future<ChatConnection> connect(String accessToken) async {
    if (!manualConnection) return inner.connect(accessToken);
    // Still validates the token and counts the connect.
    final real = await inner.connect(accessToken);
    real.close();
    final conn = ManualConnection();
    connections.add(conn);
    return conn;
  }

  @override
  Future<List<Conversation>> fetchConversations(String accessToken) =>
      inner.fetchConversations(accessToken);

  @override
  Future<ServerMessage> send(
    String accessToken,
    OutgoingMessage message,
  ) async {
    sentClientIds.add(message.clientId);
    if (failSends) throw const NetworkException('scripted send failure');
    final stored = await inner.send(accessToken, message);
    if (loseNextSendReplies > 0) {
      loseNextSendReplies--;
      throw const NetworkException('scripted lost reply');
    }
    return stored;
  }

  @override
  Future<List<ServerMessage>> fetchSince(
    String accessToken,
    String conversationId,
    int afterSeq, {
    int limit = 50,
  }) => inner.fetchSince(accessToken, conversationId, afterSeq, limit: limit);

  @override
  Future<List<ServerMessage>> fetchBefore(
    String accessToken,
    String conversationId,
    int beforeSeq, {
    int limit = 50,
  }) => inner.fetchBefore(accessToken, conversationId, beforeSeq, limit: limit);

  @override
  Future<List<ServerMessage>> fetchByIds(
    String accessToken,
    List<String> ids,
  ) => inner.fetchByIds(accessToken, ids);

  @override
  Future<ReceiptState> fetchReceipts(
    String accessToken,
    String conversationId,
  ) => inner.fetchReceipts(accessToken, conversationId);
}

/// A connection the test drives by hand.
class ManualConnection implements ChatConnection {
  final _ctrl = StreamController<ServerEvent>();
  final List<(String, int)> markReads = [];
  CloseReason? _reason;

  @override
  Stream<ServerEvent> get events => _ctrl.stream;

  @override
  CloseReason? get closeReason => _reason;

  void emit(ServerEvent e) => _ctrl.add(e);

  void drop(CloseReason reason) {
    _reason = reason;
    unawaited(_ctrl.close());
  }

  @override
  void markRead(String conversationId, int upToSeq) =>
      markReads.add((conversationId, upToSeq));

  @override
  void close() => drop(CloseReason.closedByClient);
}
