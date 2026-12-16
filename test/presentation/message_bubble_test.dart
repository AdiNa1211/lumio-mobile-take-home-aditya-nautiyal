import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lumio_chat/domain/entities/chat_message.dart';
import 'package:lumio_chat/domain/entities/message_status.dart';
import 'package:lumio_chat/presentation/chat/message_bubble.dart';

ChatMessage _mine(MessageStatus status) => ChatMessage(
  clientId: 'local-1',
  conversationId: 'c1',
  text: 'hello',
  isMine: true,
  status: status,
  time: DateTime(2026, 12, 16, 9, 30),
);

void main() {
  testWidgets('failed message offers tap to retry', (tester) async {
    var retried = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MessageBubble(
            message: _mine(MessageStatus.failed),
            onRetry: () => retried++,
          ),
        ),
      ),
    );
    expect(find.text('Not sent. Tap to retry'), findsOneWidget);
    await tester.tap(find.text('hello'));
    expect(retried, 1);
  });

  testWidgets('each status shows its own icon', (tester) async {
    for (final (status, label) in [
      (MessageStatus.pending, 'Sending'),
      (MessageStatus.sent, 'Sent'),
      (MessageStatus.delivered, 'Delivered'),
      (MessageStatus.read, 'Read'),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: MessageBubble(message: _mine(status))),
        ),
      );
      expect(find.bySemanticsLabel(label), findsOneWidget);
      expect(find.text('Not sent. Tap to retry'), findsNothing);
    }
  });
}
