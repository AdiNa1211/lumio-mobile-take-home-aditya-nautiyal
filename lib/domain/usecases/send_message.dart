import '../repositories/chat_repository.dart';

class SendMessage {
  const SendMessage(this._repository);
  final ChatRepository _repository;

  /// Blank text is ignored; whitespace around it is trimmed.
  Future<void> call(String conversationId, String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    await _repository.sendMessage(conversationId, trimmed);
  }
}
