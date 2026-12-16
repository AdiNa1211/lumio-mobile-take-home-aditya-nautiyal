import 'dart:math';

/// Exponential backoff with jitter: about base, 2x, 4x ... capped at [max].
/// Jitter keeps many clients from retrying in lockstep.
class Backoff {
  Backoff({
    this.base = const Duration(milliseconds: 500),
    this.max = const Duration(seconds: 30),
    Random? random,
  }) : _random = random ?? Random();

  final Duration base;
  final Duration max;
  final Random _random;
  int _attempt = 0;

  int get attempt => _attempt;

  /// Delay for the next retry; each call doubles the ceiling.
  Duration next() => delayFor(_attempt++);

  Duration delayFor(int attempt) {
    final ceiling = min(
      max.inMilliseconds,
      base.inMilliseconds * pow(2, min(attempt, 20)).toInt(),
    );
    // Between half and the full ceiling.
    final ms = ceiling ~/ 2 + _random.nextInt(ceiling ~/ 2 + 1);
    return Duration(milliseconds: ms);
  }

  void reset() => _attempt = 0;
}
