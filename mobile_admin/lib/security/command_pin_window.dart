/// How long one correct PIN entry authorises commands (plan §4.2).
const kCommandPinWindow = Duration(minutes: 5);

/// How long a mobile-password sign-in stays "recent": inside it, changing the
/// lock PIN does not ask for the password again (D29). One named constant.
const kRecentLoginWindow = Duration(minutes: 10);

/// In-memory only: never persisted, so a restart always asks again. It is
/// closed when the app goes to the background, locks, signs out or is wiped.
class CommandPinWindow {
  CommandPinWindow(this._now, {this.duration = kCommandPinWindow});

  final DateTime Function() _now;
  final Duration duration;
  DateTime? _openedAt;

  // Monotonic guard (review M1): moving the wall clock back must not keep the
  // window open, and moving it forward cannot extend it either way.
  final Stopwatch _elapsed = Stopwatch();

  bool get isOpen {
    final at = _openedAt;
    if (at == null) return false;
    final wall = _now().difference(at);
    return !wall.isNegative && wall <= duration && _elapsed.elapsed <= duration;
  }

  /// Time of the last correct entry while the window is open (the `pinAt`
  /// of a future signed command envelope).
  DateTime? get pinAt => isOpen ? _openedAt : null;

  void open() {
    _openedAt = _now();
    _elapsed
      ..reset()
      ..start();
  }

  void close() {
    _openedAt = null;
    _elapsed
      ..stop()
      ..reset();
  }
}
