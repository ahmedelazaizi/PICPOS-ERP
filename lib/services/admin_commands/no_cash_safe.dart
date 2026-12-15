/// A cash refund has no valid active cash safe to be paid from.
///
/// A named type (it was a bare `Exception`) so the remote-command executor
/// can answer with the closed reject code `no_cash_safe`. It stays an
/// `Exception` with the same `toString()` text, so every existing caller that
/// catches `Exception` or prints the message behaves as before.
class NoCashSafeException implements Exception {
  const NoCashSafeException(this.message);
  final String message;

  @override
  String toString() => 'Exception: $message';
}
