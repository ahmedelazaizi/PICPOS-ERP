/// How long one correct PIN entry authorises commands (plan §4.2).
const kCommandPinWindow = Duration(minutes: 5);

/// In-memory only: never persisted, so a restart always asks again. It is
/// closed when the app goes to the background, locks, signs out or is wiped.
class CommandPinWindow {
  CommandPinWindow(this._now, {this.duration = kCommandPinWindow});

  final DateTime Function() _now;
  final Duration duration;
  DateTime? _openedAt;

  bool get isOpen {
    final at = _openedAt;
    return at != null && _now().difference(at) <= duration;
  }

  /// Time of the last correct entry while the window is open (the `pinAt`
  /// of a future signed command envelope).
  DateTime? get pinAt => isOpen ? _openedAt : null;

  void open() => _openedAt = _now();

  void close() => _openedAt = null;
}
