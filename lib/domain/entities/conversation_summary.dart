import 'package:equatable/equatable.dart';

import 'message_status.dart';

/// One row of the conversations list.
class ConversationSummary extends Equatable {
  const ConversationSummary({
    required this.id,
    required this.peerPhone,
    required this.unreadCount,
    this.lastMessageText,
    this.lastMessageIsMine = false,
    this.lastMessageStatus,
    this.lastActivity,
  });

  final String id;

  /// E.164. The presentation layer turns it into a contact name.
  final String peerPhone;
  final int unreadCount;
  final String? lastMessageText;
  final bool lastMessageIsMine;
  final MessageStatus? lastMessageStatus;
  final DateTime? lastActivity;

  @override
  List<Object?> get props => [
    id,
    peerPhone,
    unreadCount,
    lastMessageText,
    lastMessageIsMine,
    lastMessageStatus,
    lastActivity,
  ];
}
