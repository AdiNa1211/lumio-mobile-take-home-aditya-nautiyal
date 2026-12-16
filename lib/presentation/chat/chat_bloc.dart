import 'dart:async';

import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../domain/entities/chat_message.dart';
import '../../domain/entities/connection_status.dart';
import '../../domain/repositories/chat_repository.dart';
import '../../domain/repositories/contacts_repository.dart';
import '../../domain/usecases/load_older_messages.dart';
import '../../domain/usecases/mark_conversation_read.dart';
import '../../domain/usecases/retry_message.dart';
import '../../domain/usecases/send_message.dart';

part 'chat_event.dart';
part 'chat_state.dart';

class ChatBloc extends Bloc<ChatEvent, ChatState> {
  ChatBloc({
    required String conversationId,
    required ChatRepository chat,
    required ContactsRepository contacts,
  }) : _chat = chat,
       _contacts = contacts,
       _send = SendMessage(chat),
       _retry = RetryMessage(chat),
       _loadOlder = LoadOlderMessages(chat),
       _markRead = MarkConversationRead(chat),
       super(
         ChatState(
           conversationId: conversationId,
           connection: chat.connectionStatus,
         ),
       ) {
    on<ChatStarted>(_onStarted);
    // restartable so an old, slow reload can't overwrite newer data
    on<_ChatDataChanged>(_onDataChanged, transformer: restartable());
    // droppable so fast scrolling doesn't fire ten page loads
    on<ChatOlderRequested>(_onOlderRequested, transformer: droppable());
    on<ChatMessageSubmitted>(_onSubmitted, transformer: sequential());
    on<ChatRetryTapped>(_onRetry);
    on<ChatBottomVisibilityChanged>(_onBottomVisibility);
    on<_ChatConnectionChanged>(
      (e, emit) => emit(state.copyWith(connection: e.status)),
    );
  }

  final ChatRepository _chat;
  final ContactsRepository _contacts;
  final SendMessage _send;
  final RetryMessage _retry;
  final LoadOlderMessages _loadOlder;
  final MarkConversationRead _markRead;
  final List<StreamSubscription<void>> _subs = [];
  bool _atBottom = true;
  int _reportedRead = 0;

  String get _id => state.conversationId;

  Future<void> _onStarted(ChatStarted e, Emitter<ChatState> emit) async {
    _subs
      ..add(
        _chat.changes
            .where((id) => id == _id)
            .listen((_) => add(const _ChatDataChanged())),
      )
      ..add(
        _chat.connectionChanges.listen((s) => add(_ChatConnectionChanged(s))),
      )
      ..add(_contacts.changes.listen((_) => add(const _ChatDataChanged())));
    final from = await _chat.initialWindowStart(_id);
    emit(state.copyWith(fromSeq: from));
    await _reload(emit);
  }

  Future<void> _onDataChanged(
    _ChatDataChanged e,
    Emitter<ChatState> emit,
  ) async {
    if (state.fromSeq == null) return;
    await _reload(emit);
  }

  Future<void> _reload(Emitter<ChatState> emit) async {
    final summary = await _chat.conversation(_id);
    var from = state.fromSeq ?? 1;
    // chat was empty when we opened it and has synced since
    if (state.messages.isEmpty && from == 1) {
      from = await _chat.initialWindowStart(_id);
    }
    final messages = await _chat.messages(_id, fromSeq: from);
    if (emit.isDone) return;
    emit(
      state.copyWith(
        title: summary == null
            ? state.title
            : _contacts.displayNameFor(summary.peerPhone),
        messages: messages,
        fromSeq: from,
        loading: false,
      ),
    );
    await _reportReadIfVisible();
  }

  Future<void> _onOlderRequested(
    ChatOlderRequested e,
    Emitter<ChatState> emit,
  ) async {
    final from = state.fromSeq;
    if (from == null || from <= 1 || state.loadingOlder) return;
    emit(state.copyWith(loadingOlder: true, olderFailed: false));
    final newFrom = await _loadOlder(_id, from);
    if (newFrom == null) {
      emit(state.copyWith(loadingOlder: false, olderFailed: true));
      return;
    }
    final messages = await _chat.messages(_id, fromSeq: newFrom);
    emit(
      state.copyWith(messages: messages, fromSeq: newFrom, loadingOlder: false),
    );
  }

  Future<void> _onSubmitted(ChatMessageSubmitted e, Emitter<ChatState> emit) =>
      _send(_id, e.text);

  Future<void> _onRetry(ChatRetryTapped e, Emitter<ChatState> emit) =>
      _retry(e.clientId);

  Future<void> _onBottomVisibility(
    ChatBottomVisibilityChanged e,
    Emitter<ChatState> emit,
  ) async {
    _atBottom = e.atBottom;
    await _reportReadIfVisible();
  }

  /// Mark read only up to the first gap, so a missing message isn't marked seen.
  Future<void> _reportReadIfVisible() async {
    if (!_atBottom) return;
    int? seen;
    for (final m in state.messages) {
      final seq = m.seq;
      if (seq == null) continue;
      if (seen != null && seq != seen + 1) break;
      seen = seq;
    }
    if (seen == null || seen <= _reportedRead) return;
    _reportedRead = seen;
    await _markRead(_id, seen);
  }

  @override
  Future<void> close() async {
    for (final s in _subs) {
      await s.cancel();
    }
    return super.close();
  }
}
