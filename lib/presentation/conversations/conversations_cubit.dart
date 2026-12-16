import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../domain/repositories/chat_repository.dart';
import '../../domain/repositories/contacts_repository.dart';
import 'conversations_state.dart';

/// Reloads from the database on every change; a burst only costs one extra reload.
class ConversationsCubit extends Cubit<ConversationsState> {
  ConversationsCubit({
    required ChatRepository chat,
    required ContactsRepository contacts,
  }) : _chat = chat,
       _contacts = contacts,
       super(ConversationsState(connection: chat.connectionStatus)) {
    _subs = [
      chat.changes.listen((_) => refresh()),
      contacts.changes.listen((_) => refresh()),
      chat.connectionChanges.listen((s) => emit(state.copyWith(connection: s))),
    ];
    unawaited(
      chat.firstSync.then((_) {
        if (!isClosed) emit(state.copyWith(synced: true));
      }),
    );
    refresh();
  }

  final ChatRepository _chat;
  final ContactsRepository _contacts;
  late final List<StreamSubscription<void>> _subs;
  bool _loading = false;
  bool _dirty = false;

  Future<void> refresh() async {
    if (_loading) {
      _dirty = true;
      return;
    }
    _loading = true;
    try {
      do {
        _dirty = false;
        final list = await _chat.conversations();
        if (isClosed) return;
        emit(
          state.copyWith(
            loaded: true,
            items: [
              for (final s in list)
                ConversationItem(
                  summary: s,
                  title: _contacts.displayNameFor(s.peerPhone),
                ),
            ],
          ),
        );
      } while (_dirty);
    } finally {
      _loading = false;
    }
  }

  @override
  Future<void> close() async {
    for (final s in _subs) {
      await s.cancel();
    }
    return super.close();
  }
}
