import '../../lumio_homework_server.dart';
import 'stored_models.dart';

/// Local storage contract. Every write is a targeted, idempotent operation
/// so concurrent writers (live events, outbox, catch-up) can't undo each
/// other: a confirmed row is never turned back into pending or failed.
abstract interface class ChatLocalDataSource {
  Future<void> init();

  // Session
  Future<Tokens?> readTokens();
  Future<void> writeTokens(Tokens? tokens);

  // Conversations
  Future<List<StoredConversation>> conversations();
  Future<StoredConversation?> conversation(String id);

  /// Inserts or max-merges (see [StoredConversation.merge]).
  Future<StoredConversation> mergeConversation(StoredConversation patch);

  // Messages
  Future<void> insertPending(StoredMessage message);

  /// Upserts by clientId. A pending row for the same clientId becomes sent:
  /// this is where duplicates and echoes of our own messages collapse.
  Future<void> applyServerMessages(List<ServerMessage> messages);

  Future<StoredMessage?> messageByClientId(String clientId);

  /// Unconfirmed rows with status pending, oldest first.
  Future<List<StoredMessage>> pendingMessages();

  /// Only touches unconfirmed rows.
  Future<void> setStatus(String clientId, RowStatus status, {int? attempts});

  /// Rows with seq >= [fromSeq] plus all unconfirmed rows.
  Future<List<StoredMessage>> messages(String conversationId, int fromSeq);

  Future<int?> maxSeq(String conversationId);
  Future<int?> minSeq(String conversationId);
  Future<int> countInRange(String conversationId, int fromSeq, int beforeSeq);

  /// Highest s such that every seq in (afterSeq, s] is stored.
  Future<int> contiguousFrom(String conversationId, int afterSeq);

  /// Newest row: latest unconfirmed one if any, else highest seq.
  Future<StoredMessage?> latestMessage(String conversationId);

  /// Confirmed messages not from [myPhone] with seq > [afterSeq].
  Future<int> countIncoming(
    String conversationId,
    int afterSeq,
    String myPhone,
  );
}
