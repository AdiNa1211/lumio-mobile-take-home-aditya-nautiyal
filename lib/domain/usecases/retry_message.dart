import '../repositories/chat_repository.dart';

class RetryMessage {
  const RetryMessage(this._repository);
  final ChatRepository _repository;

  Future<void> call(String clientId) => _repository.retryMessage(clientId);
}
