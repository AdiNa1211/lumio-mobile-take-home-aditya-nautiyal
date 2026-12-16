import 'package:equatable/equatable.dart';

import '../../domain/entities/connection_status.dart';
import '../../domain/entities/conversation_summary.dart';

class ConversationItem extends Equatable {
  const ConversationItem({required this.summary, required this.title});

  final ConversationSummary summary;

  /// Contact name if we have one, otherwise the formatted number.
  final String title;

  @override
  List<Object?> get props => [summary, title];
}

class ConversationsState extends Equatable {
  const ConversationsState({
    this.items = const [],
    this.loaded = false,
    this.connection = ConnectionStatus.connecting,
  });

  final List<ConversationItem> items;
  final bool loaded;
  final ConnectionStatus connection;

  ConversationsState copyWith({
    List<ConversationItem>? items,
    bool? loaded,
    ConnectionStatus? connection,
  }) => ConversationsState(
    items: items ?? this.items,
    loaded: loaded ?? this.loaded,
    connection: connection ?? this.connection,
  );

  @override
  List<Object?> get props => [items, loaded, connection];
}
