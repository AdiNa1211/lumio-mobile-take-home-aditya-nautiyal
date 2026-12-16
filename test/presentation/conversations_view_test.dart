import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumio_chat/domain/entities/connection_status.dart';
import 'package:mocktail/mocktail.dart';
import 'package:lumio_chat/domain/entities/conversation_summary.dart';
import 'package:lumio_chat/domain/entities/message_status.dart';
import 'package:lumio_chat/presentation/conversations/conversations_cubit.dart';
import 'package:lumio_chat/presentation/conversations/conversations_page.dart';
import 'package:lumio_chat/presentation/conversations/conversations_state.dart';

class _MockConversationsCubit extends MockCubit<ConversationsState>
    implements ConversationsCubit {}

void main() {
  testWidgets('rows show name, preview, unread badge and banner', (
    tester,
  ) async {
    final cubit = _MockConversationsCubit();
    when(() => cubit.state).thenReturn(
      ConversationsState(
        loaded: true,
        connection: ConnectionStatus.connecting,
        items: [
          ConversationItem(
            title: 'Mariam Saeed',
            summary: ConversationSummary(
              id: 'c1',
              peerPhone: '+971505550101',
              unreadCount: 12,
              lastMessageText: 'Where are you?',
              lastActivity: DateTime.now(),
            ),
          ),
          ConversationItem(
            title: '+971 50 555 0105',
            summary: ConversationSummary(
              id: 'c5',
              peerPhone: '+971505550105',
              unreadCount: 0,
              lastMessageText: 'Ok',
              lastMessageIsMine: true,
              lastMessageStatus: MessageStatus.read,
              lastActivity: DateTime.now(),
            ),
          ),
        ],
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider<ConversationsCubit>.value(
          value: cubit,
          child: const ConversationsView(),
        ),
      ),
    );

    expect(find.text('Mariam Saeed'), findsOneWidget);
    expect(find.text('Where are you?'), findsOneWidget);
    expect(find.text('12'), findsOneWidget);
    expect(find.text('+971 50 555 0105'), findsOneWidget);
    expect(find.byKey(const Key('unread-badge')), findsOneWidget);
    expect(find.byIcon(Icons.done_all), findsOneWidget);
    expect(find.text('Connecting…'), findsOneWidget);
  });

  testWidgets('empty list shows a spinner until the server list arrives', (
    tester,
  ) async {
    final cubit = _MockConversationsCubit();
    when(() => cubit.state).thenReturn(
      const ConversationsState(
        loaded: true,
        connection: ConnectionStatus.online,
      ),
    );

    Widget app() => MaterialApp(
      key: UniqueKey(),
      home: BlocProvider<ConversationsCubit>.value(
        value: cubit,
        child: const ConversationsView(),
      ),
    );

    await tester.pumpWidget(app());
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('No conversations yet'), findsNothing);

    when(() => cubit.state).thenReturn(
      const ConversationsState(
        loaded: true,
        synced: true,
        connection: ConnectionStatus.online,
      ),
    );
    await tester.pumpWidget(app());
    expect(find.text('No conversations yet'), findsOneWidget);
  });
}
