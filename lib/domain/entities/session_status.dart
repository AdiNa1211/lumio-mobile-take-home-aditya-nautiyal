/// Whether the user has a session. Only an invalid refresh token ends one.
enum SessionStatus {
  /// Restoring tokens from disk at launch.
  unknown,
  signedIn,

  /// Never signed in on this device.
  signedOut,

  /// Signed out because the server rejected the refresh token.
  revoked,
}
