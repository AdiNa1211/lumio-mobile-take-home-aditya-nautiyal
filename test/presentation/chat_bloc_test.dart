import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumio_chat/domain/entities/chat_message.dart';
import 'package:lumio_chat/domain/entities/connection_status.dart';
import 'package:lumio_chat/domain/entities/conversation_summary.dart';
import 'package:lumio_chat/domain/entities/message_status.dart';
import 'package:lumio_chat/domain/repositories/chat_repository.dart';
import 'package:lumio_chat/domain/repositories/contacts_repository.dart';
import 'package:lumio_chat/presentation/chat/chat_bloc.dart';
import 'package:mocktail/mocktail.dart';

class _MockChat extends Mock implements ChatRepository {}

class _MockContacts extends Mock implements ContactsRepository {}

ChatMessage _m(int? seq, {bool mine = false}) => ChatMessage(
  clientId: 'id$seq',
  conversationId: 'c2',
  seq: seq,
  text: 'm$seq',
  isMine: mine,
  status: seq == null ? MessageStatus.pending : MessageStatus.sent,
  time: DateTime(2026),
);

void main() {
  late _MockChat chat;
  late _MockContacts contacts;

  setUp(() {
    chat = _MockChat();
    contacts = _MockContacts();
    when(() => chat.changes).thenAnswer((_) => const Stream.empty());
    when(() => chat.connectionChanges).thenAnswer((_) => const Stream.empty());
    when(() => chat.connectionStatus).thenReturn(ConnectionStatus.online);
    when(() => contacts.changes).thenAnswer((_) => const Stream.empty());
    when(() => contacts.displayNameFor(any())).thenReturn('Omar Khalid');
    when(() => chat.initialWindowStart('c2')).thenAnswer((_) async => 1);
    when(() => chat.conversation('c2')).thenAnswer(
      (_) async => const ConversationSummary(
        id: 'c2',
        peerPhone: '+971505550102',
        unreadCount: 0,
      ),
    );
    when(() => chat.markRead(any(), any())).thenAnswer((_) async {});
  });

  ChatBloc build() =>
      ChatBloc(conversationId: 'c2', chat: chat, contacts: contacts);

  blocTest<ChatBloc, ChatState>(
    'loads the window and marks read only up to the first gap',
    setUp: () => when(() => chat.messages('c2', fromSeq: 1)).thenAnswer(
      (_) async => [_m(1), _m(2), _m(3), _m(5), _m(null, mine: true)],
    ),
    build: build,
    act: (b) => b.add(const ChatStarted()),
    wait: const Duration(milliseconds: 10),
    verify: (b) {
      expect(b.state.title, 'Omar Khalid');
      expect(b.state.messages, hasLength(5));
      verify(() => chat.markRead('c2', 3)).called(1);
    },
  );

  blocTest<ChatBloc, ChatState>(
    'does not mark read while scrolled up',
    setUp: () => when(
      () => chat.messages('c2', fromSeq: 1),
    ).thenAnswer((_) async => [_m(1), _m(2)]),
    build: build,
    act: (b) => b
      ..add(const ChatBottomVisibilityChanged(atBottom: false))
      ..add(const ChatStarted()),
    wait: const Duration(milliseconds: 10),
    verify: (_) => verifyNever(() => chat.markRead(any(), any())),
  );

  blocTest<ChatBloc, ChatState>(
    'loading older pages moves the window down by one page',
    setUp: () {
      when(() => chat.initialWindowStart('c2')).thenAnswer((_) async => 51);
      when(
        () => chat.messages('c2', fromSeq: any(named: 'fromSeq')),
      ).thenAnswer((_) async => [_m(51)]);
      when(() => chat.ensureHistory('c2', 1, 51)).thenAnswer((_) async => true);
    },
    build: build,
    act: (b) async {
      b.add(const ChatStarted());
      await Future<void>.delayed(const Duration(milliseconds: 5));
      b.add(const ChatOlderRequested());
    },
    wait: const Duration(milliseconds: 20),
    verify: (b) {
      expect(b.state.fromSeq, 1);
      expect(b.state.hasOlder, isFalse);
      verify(() => chat.ensureHistory('c2', 1, 51)).called(1);
    },
  );
}
