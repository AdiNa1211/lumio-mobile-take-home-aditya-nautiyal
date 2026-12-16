import 'dart:async';
import 'dart:isolate';

import '../../domain/repositories/contacts_repository.dart';
import '../../lumio_homework_server.dart';
import '../contacts/phone_numbers.dart';

typedef ReadContacts = Future<List<DeviceContact>> Function();

/// Track B1: contact names.
///
/// Reading the book and normalising 10,000 contacts happens off the UI
/// isolate. The UI thread only does O(1) map lookups afterwards.
class ContactsRepositoryImpl implements ContactsRepository {
  ContactsRepositoryImpl({ReadContacts? readContacts, this.useIsolate = true})
    : _read = readContacts ?? readFakeAddressBook;

  final ReadContacts _read;

  /// Tests turn this off to stay inside fake time.
  final bool useIsolate;

  final _changes = StreamController<void>.broadcast();
  Map<String, String> _index = const {};
  Future<void>? _loading;

  @override
  Stream<void> get changes => _changes.stream;

  @override
  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    final contacts = await _read();
    // Plain records are cheap to copy into the isolate.
    final input = [for (final c in contacts) (c.name, c.numbers)];
    _index = useIsolate
        ? await Isolate.run(() => buildPhoneIndex(input))
        : buildPhoneIndex(input);
    _changes.add(null);
  }

  @override
  String displayNameFor(String e164) =>
      _index[e164] ?? PhoneNumbers.format(e164);
}
