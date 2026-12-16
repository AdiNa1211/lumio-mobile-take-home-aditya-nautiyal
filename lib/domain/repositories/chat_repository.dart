import '../entities/chat_message.dart';
import '../entities/connection_status.dart';
import '../entities/conversation_summary.dart';

abstract interface class ChatRepository {
  ConnectionStatus get connectionStatus;
  Stream<ConnectionStatus> get connectionChanges;

  /// Emits a conversation id whenever anything in it changed locally.
  Stream<String> get changes;

  /// Completes once the conversation list has come from the server at least once.
  Future<void> get firstSync;

  Future<List<ConversationSummary>> conversations();
  Future<ConversationSummary?> conversation(String conversationId);

  /// Messages with seq >= [fromSeq], plus every unconfirmed message,
  /// ordered by seq with unconfirmed ones last.
  Future<List<ChatMessage>> messages(String conversationId, {int fromSeq});

  /// Lowest seq to show when a chat opens: the newest page.
  Future<int> initialWindowStart(String conversationId);

  /// Makes sure seqs in [fromSeq, beforeSeq) are stored locally, fetching a
  /// page from the server if needed. Returns false if the network failed.
  Future<bool> ensureHistory(String conversationId, int fromSeq, int beforeSeq);

  /// Saves the message locally first, then sends it in the background.
  Future<void> sendMessage(String conversationId, String text);

  /// Re-queues a failed message with the same clientId.
  Future<void> retryMessage(String clientId);

  /// Records that the user has seen everything up to [upToSeq].
  Future<void> markRead(String conversationId, int upToSeq);
}
