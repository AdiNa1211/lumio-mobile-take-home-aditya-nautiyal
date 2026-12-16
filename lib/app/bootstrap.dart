import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../data/local/sqflite_chat_local_data_source.dart';
import '../data/repositories/chat_repository_impl.dart';
import '../data/repositories/contacts_repository_impl.dart';
import '../data/session/auth_session.dart';
import '../lumio_homework_server.dart';
import 'app.dart';

/// Builds everything; pass --dart-define=LUMIO_PRESET=calm to turn off chaos.
Future<LumioApp> bootstrap() async {
  final dir = await getApplicationDocumentsDirectory();
  const preset = String.fromEnvironment('LUMIO_PRESET', defaultValue: 'chaos');
  final server = FakeChatServer(
    config: preset == 'calm' ? FakeServerConfig.calm : FakeServerConfig.chaos,
    stateFile: File(p.join(dir.path, 'fake_server_$preset.json')),
  );
  final store = SqfliteChatLocalDataSource(
    p.join(dir.path, 'lumio_$preset.db'),
  );
  await store.init();
  final session = AuthSession(server: server, store: store);
  await session.restore();
  final chat = ChatRepositoryImpl(
    server: server,
    store: store,
    session: session,
  );
  final contacts = ContactsRepositoryImpl();
  unawaited(contacts.load());
  return LumioApp(
    server: server,
    session: session,
    chat: chat,
    contacts: contacts,
  );
}
