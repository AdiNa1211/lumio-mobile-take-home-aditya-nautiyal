import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../data/repositories/chat_repository_impl.dart';
import '../data/repositories/contacts_repository_impl.dart';
import '../data/session/auth_session.dart';
import '../domain/entities/session_status.dart';
import '../domain/repositories/chat_repository.dart';
import '../domain/repositories/contacts_repository.dart';
import '../domain/repositories/session_repository.dart';
import '../lumio_homework_server.dart';
import '../presentation/conversations/conversations_page.dart';
import '../presentation/debug/debug_cubit.dart';
import '../presentation/debug/debug_panel.dart';
import '../presentation/session/session_cubit.dart';
import '../presentation/session/sign_in_page.dart';

/// Hands the repositories to the widget tree as their domain interfaces.
class LumioApp extends StatelessWidget {
  const LumioApp({
    required this.server,
    required this.session,
    required this.chat,
    required this.contacts,
    super.key,
  });

  final FakeChatServer server;
  final AuthSession session;
  final ChatRepositoryImpl chat;
  final ContactsRepositoryImpl contacts;

  @override
  Widget build(BuildContext context) {
    return MultiRepositoryProvider(
      providers: [
        RepositoryProvider<SessionRepository>.value(value: session),
        RepositoryProvider<ChatRepository>.value(value: chat),
        RepositoryProvider<ContactsRepository>.value(value: contacts),
      ],
      child: MultiBlocProvider(
        providers: [
          BlocProvider(create: (_) => SessionCubit(session)),
          BlocProvider(
            create: (_) => DebugCubit(server, onBackOnline: chat.reconnectNow),
          ),
        ],
        child: const _AppView(),
      ),
    );
  }
}

class _AppView extends StatefulWidget {
  const _AppView();

  @override
  State<_AppView> createState() => _AppViewState();
}

class _AppViewState extends State<_AppView> {
  final _navigatorKey = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Lumio',
      navigatorKey: _navigatorKey,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.teal),
      darkTheme: ThemeData(
        colorSchemeSeed: Colors.teal,
        brightness: Brightness.dark,
      ),
      builder: (context, child) {
        // hide the panel while typing, else the screen gets the keyboard gap twice
        final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
        return Column(
          children: [
            // the panel handles the bottom safe area, so the screen shouldn't
            Expanded(
              child: MediaQuery.removePadding(
                context: context,
                removeBottom: true,
                child: child!,
              ),
            ),
            if (!typing) const DebugPanel(),
          ],
        );
      },
      home: BlocConsumer<SessionCubit, SessionState>(
        listenWhen: (a, b) => a.status != b.status,
        // if we get signed out from inside a chat, go back to the first screen
        listener: (_, _) =>
            _navigatorKey.currentState?.popUntil((r) => r.isFirst),
        buildWhen: (a, b) => a.status != b.status,
        builder: (context, state) => switch (state.status) {
          SessionStatus.signedIn => const ConversationsPage(),
          SessionStatus.unknown => const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          ),
          SessionStatus.signedOut ||
          SessionStatus.revoked => const SignInPage(),
        },
      ),
    );
  }
}
