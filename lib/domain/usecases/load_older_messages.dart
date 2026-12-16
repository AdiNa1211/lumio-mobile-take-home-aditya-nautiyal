import '../repositories/chat_repository.dart';

class LoadOlderMessages {
  const LoadOlderMessages(this._repository);
  final ChatRepository _repository;

  static const pageSize = 50;

  /// Returns the new lowest seq of the window, or null if the fetch failed.
  Future<int?> call(String conversationId, int currentFromSeq) async {
    if (currentFromSeq <= 1) return 1;
    final from = currentFromSeq - pageSize < 1 ? 1 : currentFromSeq - pageSize;
    final ok = await _repository.ensureHistory(
      conversationId,
      from,
      currentFromSeq,
    );
    return ok ? from : null;
  }
}
