import 'package:equatable/equatable.dart';

import 'message_status.dart';

/// A message as the UI sees it. Built from local storage, never from raw
/// server events, so pending and confirmed messages share one type.
class ChatMessage extends Equatable {
  const ChatMessage({
    required this.clientId,
    required this.conversationId,
    required this.text,
    required this.isMine,
    required this.status,
    required this.time,
    this.serverId,
    this.seq,
    this.replyToId,
  });

  /// Stable key: our own uuid for messages we sent, the server id otherwise.
  final String clientId;
  final String? serverId;
  final String conversationId;

  /// Null until the server has stored the message.
  final int? seq;
  final String text;
  final bool isMine;
  final MessageStatus status;
  final DateTime time;
  final String? replyToId;

  bool get canRetry => status == MessageStatus.failed;

  @override
  List<Object?> get props => [
    clientId,
    serverId,
    conversationId,
    seq,
    text,
    isMine,
    status,
    time,
    replyToId,
  ];
}
