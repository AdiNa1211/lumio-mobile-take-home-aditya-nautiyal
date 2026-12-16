part of 'chat_bloc.dart';

sealed class ChatEvent {
  const ChatEvent();
}

final class ChatStarted extends ChatEvent {
  const ChatStarted();
}

/// User scrolled up close to the oldest message we have.
final class ChatOlderRequested extends ChatEvent {
  const ChatOlderRequested();
}

final class ChatMessageSubmitted extends ChatEvent {
  const ChatMessageSubmitted(this.text);
  final String text;
}

final class ChatRetryTapped extends ChatEvent {
  const ChatRetryTapped(this.clientId);
  final String clientId;
}

/// Is the newest message on screen? We only send read receipts when it is.
final class ChatBottomVisibilityChanged extends ChatEvent {
  const ChatBottomVisibilityChanged({required this.atBottom});
  final bool atBottom;
}

/// Something in this chat changed in the database.
final class _ChatDataChanged extends ChatEvent {
  const _ChatDataChanged();
}

final class _ChatConnectionChanged extends ChatEvent {
  const _ChatConnectionChanged(this.status);
  final ConnectionStatus status;
}
