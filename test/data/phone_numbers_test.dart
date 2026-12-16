import 'package:flutter_test/flutter_test.dart';
import 'package:lumio_chat/data/contacts/phone_numbers.dart';
import 'package:lumio_chat/data/repositories/contacts_repository_impl.dart';
import 'package:lumio_chat/lumio_homework_server.dart';

void main() {
  final phones = PhoneNumbers();

  group('PhoneNumbers.toE164 (home region UAE)', () {
    const cases = {
      '+971 50 555 0101': '+971505550101',
      '050 555 0101': '+971505550101',
      '00971505550102': '+971505550102',
      '+971-50-555-0102': '+971505550102',
      '(050) 5550101': '+971505550101',
      '0505550101': '+971505550101',
      '+971 (50) 555-0104': '+971505550104',
      '+971 0 50 555 0104': '+971505550104',
      '04 123 4567': '+97141234567',
      '+966 50 555 0104': '+966505550104',
      '+91 98123 45678': '+919812345678',
      '+44 7123 456789': '+447123456789',
      // Egyptian mobile saved in local format: only Egypt fits.
      '01005550103': '+201005550103',
    };
    cases.forEach((raw, expected) {
      test('$raw -> $expected', () => expect(phones.toE164(raw), expected));
    });

    test('rejects junk and numbers no region can claim', () {
      expect(phones.toE164(''), isNull);
      expect(phones.toE164('12345'), isNull);
      expect(phones.toE164('+971 12'), isNull);
    });
  });

  group('PhoneNumbers.format', () {
    test('groups known regions', () {
      expect(PhoneNumbers.format('+971505550105'), '+971 50 555 0105');
      expect(PhoneNumbers.format('+201005550103'), '+20 100 555 0103');
      expect(PhoneNumbers.format('+97141234567'), '+971 4 123 4567');
    });
    test('leaves unknown shapes alone', () {
      expect(PhoneNumbers.format('+15551234567'), '+15551234567');
    });
  });

  group('address book matching', () {
    late Map<String, String> index;
    setUpAll(() {
      final book = buildFakeAddressBook();
      index = buildPhoneIndex([for (final c in book) (c.name, c.numbers)]);
    });

    test('matches every peer that is in the book', () {
      expect(index['+971505550101'], 'Mariam Saeed');
      expect(index['+971505550102'], 'Omar Khalid');
      expect(index['+201005550103'], 'Nour Adel');
    });

    test('a Saudi number with the same digits does not steal a UAE peer', () {
      expect(index['+971505550104'], 'Yousef Ali');
      expect(index['+966505550104'], 'Yousef (Riyadh)');
    });

    test('a peer not in the book falls back to a formatted number', () async {
      final repo = ContactsRepositoryImpl(
        readContacts: () async => buildFakeAddressBook(),
        useIsolate: false,
      );
      await repo.load();
      expect(repo.displayNameFor('+971505550105'), '+971 50 555 0105');
      expect(repo.displayNameFor('+971505550101'), 'Mariam Saeed');
    });
  });
}
