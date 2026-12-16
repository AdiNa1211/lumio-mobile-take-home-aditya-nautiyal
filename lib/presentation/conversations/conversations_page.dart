import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../domain/entities/connection_status.dart';
import '../../domain/repositories/chat_repository.dart';
import '../../domain/repositories/contacts_repository.dart';
import '../chat/chat_page.dart';
import '../widgets/connection_banner.dart';
import 'conversation_tile.dart';
import 'conversations_cubit.dart';
import 'conversations_state.dart';

class ConversationsPage extends StatelessWidget {
  const ConversationsPage({super.key});

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) => ConversationsCubit(
      chat: context.read<ChatRepository>(),
      contacts: context.read<ContactsRepository>(),
    ),
    child: const ConversationsView(),
  );
}

class ConversationsView extends StatelessWidget {
  const ConversationsView({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Chats')),
      body: BlocBuilder<ConversationsCubit, ConversationsState>(
        builder: (context, state) => Column(
          children: [
            ConnectionBanner(status: state.connection),
            Expanded(
              child: state.items.isEmpty
                  ? Center(
                      child:
                          state.loaded &&
                              state.connection == ConnectionStatus.online
                          ? const Text('No conversations yet')
                          : const CircularProgressIndicator(),
                    )
                  : ListView.separated(
                      itemCount: state.items.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, i) {
                        final item = state.items[i];
                        return ConversationTile(
                          key: ValueKey(item.summary.id),
                          item: item,
                          onTap: () => Navigator.of(
                            context,
                          ).push(ChatPage.route(item.summary.id)),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
