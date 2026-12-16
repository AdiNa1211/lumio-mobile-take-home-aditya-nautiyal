abstract interface class ContactsRepository {
  /// Fires once the address book has been read and indexed.
  Stream<void> get changes;

  /// Reads and indexes the address book off the UI thread.
  Future<void> load();

  /// Address-book name for an E.164 number, or the number formatted nicely.
  String displayNameFor(String e164);
}
