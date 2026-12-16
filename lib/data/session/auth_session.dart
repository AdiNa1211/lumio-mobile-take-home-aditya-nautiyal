import 'dart:async';

import '../../core/backoff.dart';
import '../../domain/entities/session_status.dart';
import '../../domain/repositories/session_repository.dart';
import '../../lumio_homework_server.dart';
import '../local/chat_local_data_source.dart';

/// Thrown to callers once the session has ended. Stops retry loops.
class SignedOutException implements Exception {
  const SignedOutException();
  @override
  String toString() => 'SignedOutException';
}

/// Errors worth retrying later. AuthExpired is here because it can still
/// escape [AuthSession.run] if a token expires again right after a refresh.
bool isRetryable(Object e) =>
    e is NetworkException || e is AuthExpiredException;

/// Owns the tokens. Every authenticated server call goes through [run].
///
/// On AuthExpiredException it refreshes once and retries. Concurrent callers
/// share a single in-flight refresh ("single flight"), because refresh tokens
/// rotate: a second refresh with the same token would be rejected and sign
/// the user out.
class AuthSession implements SessionRepository {
  AuthSession({required ChatServer server, required ChatLocalDataSource store})
    : _server = server,
      _store = store;

  final ChatServer _server;
  final ChatLocalDataSource _store;
  final _statusCtrl = StreamController<SessionStatus>.broadcast();

  Tokens? _tokens;
  Future<Tokens>? _inFlightRefresh;
  SessionStatus _status = SessionStatus.unknown;

  @override
  SessionStatus get status => _status;
  @override
  Stream<SessionStatus> get statusChanges => _statusCtrl.stream;
  bool get isSignedIn => _tokens != null;

  @override
  Future<void> restore() async {
    _tokens = await _store.readTokens();
    _setStatus(
      _tokens != null ? SessionStatus.signedIn : SessionStatus.signedOut,
    );
  }

  /// Tries a few times so one flaky call under chaos doesn't show an error.
  @override
  Future<void> signIn({int attempts = 4}) async {
    final backoff = Backoff();
    late Tokens tokens;
    for (var i = 1; ; i++) {
      try {
        tokens = await _server.signIn();
        break;
      } on NetworkException {
        if (i >= attempts) rethrow;
        await Future<void>.delayed(backoff.next());
      }
    }
    await _store.writeTokens(tokens);
    _tokens = tokens;
    _setStatus(SessionStatus.signedIn);
  }

  /// Runs [call] with the current access token, refreshing on expiry.
  Future<T> run<T>(Future<T> Function(String accessToken) call) async {
    final tokens = _tokens;
    if (tokens == null) throw const SignedOutException();
    try {
      return await call(tokens.access);
    } on AuthExpiredException {
      final fresh = await _refreshAfter(tokens);
      return call(fresh.access);
    }
  }

  /// Refreshes unless someone already did since [stale] was read.
  Future<Tokens> _refreshAfter(Tokens stale) {
    final current = _tokens;
    if (current == null) throw const SignedOutException();
    if (current.access != stale.access) return Future.value(current);
    return _inFlightRefresh ??= _refresh(current).whenComplete(() {
      _inFlightRefresh = null;
    });
  }

  Future<Tokens> _refresh(Tokens current) async {
    try {
      final fresh = await _server.refresh(current.refresh);
      // Save before use: the old refresh token is already dead on the server.
      await _store.writeTokens(fresh);
      _tokens = fresh;
      return fresh;
    } on InvalidRefreshException {
      await _store.writeTokens(null);
      _tokens = null;
      _setStatus(SessionStatus.revoked);
      throw const SignedOutException();
    }
    // NetworkException falls through: tokens are kept, callers retry later.
  }

  void _setStatus(SessionStatus s) {
    if (_status == s) return;
    _status = s;
    _statusCtrl.add(s);
  }

  Future<void> dispose() => _statusCtrl.close();
}
