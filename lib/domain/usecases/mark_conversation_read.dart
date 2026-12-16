import '../repositories/chat_repository.dart';

class MarkConversationRead {
  const MarkConversationRead(this._repository);
  final ChatRepository _repository;

  Future<void> call(String conversationId, int upToSeq) =>
      _repository.markRead(conversationId, upToSeq);
}
