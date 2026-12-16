import '../entities/session_status.dart';

abstract interface class SessionRepository {
  SessionStatus get status;
  Stream<SessionStatus> get statusChanges;

  /// Loads saved tokens. Call once at launch.
  Future<void> restore();

  /// Throws on network failure; the caller shows the error and lets the
  /// user try again.
  Future<void> signIn();
}
