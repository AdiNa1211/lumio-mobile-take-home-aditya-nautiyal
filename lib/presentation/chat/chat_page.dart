import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../domain/entities/connection_status.dart';
import '../../domain/repositories/chat_repository.dart';
import '../../domain/repositories/contacts_repository.dart';
import '../widgets/connection_banner.dart';
import 'chat_bloc.dart';
import 'composer.dart';
import 'message_bubble.dart';

class ChatPage extends StatelessWidget {
  const ChatPage({required this.conversationId, super.key});

  final String conversationId;

  static Route<void> route(String conversationId) => MaterialPageRoute(
    builder: (_) => ChatPage(conversationId: conversationId),
  );

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) => ChatBloc(
      conversationId: conversationId,
      chat: context.read<ChatRepository>(),
      contacts: context.read<ContactsRepository>(),
    )..add(const ChatStarted()),
    child: const ChatView(),
  );
}

class ChatView extends StatefulWidget {
  const ChatView({super.key});

  @override
  State<ChatView> createState() => _ChatViewState();
}

class _ChatViewState extends State<ChatView> {
  final _scroll = ScrollController();
  bool _atBottom = true;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  // list is reversed, so offset 0 means we're at the newest message
  void _onScroll() {
    final pos = _scroll.position;
    final atBottom = pos.pixels <= 48;
    if (atBottom != _atBottom) {
      _atBottom = atBottom;
      context.read<ChatBloc>().add(
        ChatBottomVisibilityChanged(atBottom: atBottom),
      );
    }
    if (pos.pixels >= pos.maxScrollExtent - 400) {
      context.read<ChatBloc>().add(const ChatOlderRequested());
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: BlocSelector<ChatBloc, ChatState, String>(
          selector: (s) => s.title,
          builder: (_, title) => Text(title),
        ),
      ),
      body: Column(
        children: [
          BlocSelector<ChatBloc, ChatState, ConnectionStatus>(
            selector: (s) => s.connection,
            builder: (_, status) => ConnectionBanner(status: status),
          ),
          Expanded(
            child: BlocBuilder<ChatBloc, ChatState>(
              builder: (context, state) {
                if (state.loading && state.messages.isEmpty) {
                  return const Center(child: CircularProgressIndicator());
                }
                final msgs = state.messages;
                final extra = state.hasOlder ? 1 : 0;
                return ListView.builder(
                  controller: _scroll,
                  reverse: true,
                  itemCount: msgs.length + extra,
                  itemBuilder: (context, i) {
                    if (i == msgs.length) {
                      return _OlderLoader(
                        failed: state.olderFailed,
                        onRetry: () => context.read<ChatBloc>().add(
                          const ChatOlderRequested(),
                        ),
                      );
                    }
                    final m = msgs[msgs.length - 1 - i];
                    return MessageBubble(
                      key: ValueKey(m.clientId),
                      message: m,
                      onRetry: () => context.read<ChatBloc>().add(
                        ChatRetryTapped(m.clientId),
                      ),
                    );
                  },
                );
              },
            ),
          ),
          Composer(
            onSend: (text) {
              context.read<ChatBloc>().add(ChatMessageSubmitted(text));
              if (_scroll.hasClients) _scroll.jumpTo(0);
            },
          ),
        ],
      ),
    );
  }
}

class _OlderLoader extends StatelessWidget {
  const _OlderLoader({required this.failed, required this.onRetry});

  final bool failed;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(12),
    child: Center(
      child: failed
          ? TextButton(
              onPressed: onRetry,
              child: const Text("Couldn't load older messages. Retry"),
            )
          : const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
    ),
  );
}
