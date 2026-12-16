part of 'chat_bloc.dart';

class ChatState extends Equatable {
  const ChatState({
    required this.conversationId,
    this.title = '',
    this.messages = const [],
    this.fromSeq,
    this.loading = true,
    this.loadingOlder = false,
    this.olderFailed = false,
    this.connection = ConnectionStatus.connecting,
  });

  final String conversationId;
  final String title;

  /// Oldest first. The list is reversed on screen so new ones sit at the bottom.
  final List<ChatMessage> messages;

  /// Lowest seq we've loaded so far. Null before the first load.
  final int? fromSeq;
  final bool loading;
  final bool loadingOlder;
  final bool olderFailed;
  final ConnectionStatus connection;

  bool get hasOlder => (fromSeq ?? 1) > 1;

  ChatState copyWith({
    String? title,
    List<ChatMessage>? messages,
    int? fromSeq,
    bool? loading,
    bool? loadingOlder,
    bool? olderFailed,
    ConnectionStatus? connection,
  }) => ChatState(
    conversationId: conversationId,
    title: title ?? this.title,
    messages: messages ?? this.messages,
    fromSeq: fromSeq ?? this.fromSeq,
    loading: loading ?? this.loading,
    loadingOlder: loadingOlder ?? this.loadingOlder,
    olderFailed: olderFailed ?? this.olderFailed,
    connection: connection ?? this.connection,
  );

  @override
  List<Object?> get props => [
    conversationId,
    title,
    messages,
    fromSeq,
    loading,
    loadingOlder,
    olderFailed,
    connection,
  ];
}
