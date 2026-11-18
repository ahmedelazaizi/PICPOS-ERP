import 'package:picpos_device/picpos_device.dart';

/// First wrong attempt that starts a temporary lock.
const kPinLockFromFailure = 5;

/// The failure that revokes the device and wipes local data.
const kPinWipeAtFailure = 10;

/// 5 → 30 s, 6 → 1 min, 7 → 5 min, 8–9 → 15 min; null below 5.
Duration? pinLockFor(int failures) => switch (failures) {
  5 => const Duration(seconds: 30),
  6 => const Duration(minutes: 1),
  7 => const Duration(minutes: 5),
  8 || 9 => const Duration(minutes: 15),
  _ => null,
};

enum PinOutcome { ok, wrong, locked, wiped }

class PinCheckResult {
  const PinCheckResult(
    this.outcome, {
    this.failures = 0,
    this.lockRemaining,
  });

  final PinOutcome outcome;
  final int failures;

  /// Set for [PinOutcome.locked] and for a [PinOutcome.wrong] that started a lock.
  final Duration? lockRemaining;

  bool get ok => outcome == PinOutcome.ok;

  /// Wrong tries left before the first temporary lock (0 once locks began).
  int get attemptsBeforeLock =>
      failures >= kPinLockFromFailure ? 0 : kPinLockFromFailure - failures;

  int get attemptsBeforeWipe => (kPinWipeAtFailure - failures).clamp(0, 99);
}

/// One wrong-PIN counter shared by the app lock and the command-PIN dialog.
/// It lives in the secret store so a restart does not reset it; only a
/// correct PIN or a wipe clears it.
class PinAttemptGuard {
  PinAttemptGuard(this._secrets, this._now);

  static const storageKey = 'admin.pinAttempts';

  final SecretStore _secrets;
  final DateTime Function() _now;

  Future<({int failures, int lockedUntilMs})> _load() async {
    final raw = await _secrets.read(storageKey);
    final parts = raw?.split('|');
    if (parts == null || parts.length != 2) {
      return (failures: 0, lockedUntilMs: 0);
    }
    return (
      failures: int.tryParse(parts[0]) ?? 0,
      lockedUntilMs: int.tryParse(parts[1]) ?? 0,
    );
  }

  Future<int> failures() async => (await _load()).failures;

  /// Remaining lock time, or null when entry is allowed.
  Future<Duration?> lockRemaining() async {
    final state = await _load();
    final left = state.lockedUntilMs - _now().millisecondsSinceEpoch;
    return left > 0 ? Duration(milliseconds: left) : null;
  }

  Future<PinCheckResult> recordFailure() async {
    final failures = (await _load()).failures + 1;
    if (failures >= kPinWipeAtFailure) {
      return PinCheckResult(PinOutcome.wiped, failures: failures);
    }
    final lock = pinLockFor(failures);
    final until = lock == null
        ? 0
        : _now().add(lock).millisecondsSinceEpoch;
    await _secrets.write(storageKey, '$failures|$until');
    return PinCheckResult(
      PinOutcome.wrong,
      failures: failures,
      lockRemaining: lock,
    );
  }

  Future<void> reset() => _secrets.delete(storageKey);
}
