/// State of the live connection, shown as a banner.
enum ConnectionStatus {
  /// Trying to connect, or connected but still waiting for ReadyEvent.
  connecting,

  /// ReadyEvent received; live events flow.
  online,

  /// The last attempt failed; waiting before the next one.
  waitingToRetry,

  /// Signed out, nothing runs.
  stopped,
}
