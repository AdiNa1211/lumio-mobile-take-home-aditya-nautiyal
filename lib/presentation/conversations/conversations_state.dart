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
    this.synced = false,
    this.connection = ConnectionStatus.connecting,
  });

  final List<ConversationItem> items;
  final bool loaded;

  /// The server's list has arrived once, so an empty list really is empty.
  final bool synced;

  final ConnectionStatus connection;

  ConversationsState copyWith({
    List<ConversationItem>? items,
    bool? loaded,
    bool? synced,
    ConnectionStatus? connection,
  }) => ConversationsState(
    items: items ?? this.items,
    loaded: loaded ?? this.loaded,
    synced: synced ?? this.synced,
    connection: connection ?? this.connection,
  );

  @override
  List<Object?> get props => [items, loaded, synced, connection];
}
