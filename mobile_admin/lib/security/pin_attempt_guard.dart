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
///
/// The count is **pessimistic**: [begin] persists "this try failed" *before*
/// the PIN is verified, and only [succeed] undoes it. Killing the app while a
/// guess is being checked therefore never refunds the guess, and the tenth
/// try also persists [wipePendingKey], which the app checks on every start
/// (review C1).
class PinAttemptGuard {
  PinAttemptGuard(this._secrets, this._now);

  static const storageKey = 'admin.pinAttempts';

  /// Written together with the tenth counted try; survives a kill and makes
  /// the next start wipe the phone before any UI is built.
  static const wipePendingKey = 'admin.wipePending';

  final SecretStore _secrets;
  final DateTime Function() _now;

  Future<({int failures, int lockedUntilMs, int seenMs})> _load() async {
    final raw = await _secrets.read(storageKey);
    final parts = raw?.split('|');
    if (parts == null || parts.length < 2 || parts.length > 3) {
      return (failures: 0, lockedUntilMs: 0, seenMs: 0);
    }
    return (
      failures: int.tryParse(parts[0]) ?? 0,
      lockedUntilMs: int.tryParse(parts[1]) ?? 0,
      seenMs: parts.length == 3 ? int.tryParse(parts[2]) ?? 0 : 0,
    );
  }

  Future<int> failures() async => (await _load()).failures;

  /// True when ten tries were counted or a wipe was left pending.
  Future<bool> wipeRequired() async =>
      (await _load()).failures >= kPinWipeAtFailure ||
      await _secrets.read(wipePendingKey) != null;

  /// Remaining lock time, or null when entry is allowed.
  Future<Duration?> lockRemaining() async {
    final state = await _load();
    // A clock moved back never shortens a lock: time counts from the latest
    // moment this guard has seen.
    final nowMs = _now().millisecondsSinceEpoch;
    final effective = nowMs < state.seenMs ? state.seenMs : nowMs;
    // A forward jump of the wall clock can still skip a lock (M1, not fixed:
    // the hard cap of ten counted tries is the real limit).
    final left = Duration(milliseconds: state.lockedUntilMs - effective);
    return left > Duration.zero ? left : null;
  }

  /// Counts one try as failed and persists that **before** the PIN is
  /// checked. The result is what a failure would report; the caller must
  /// call [succeed] when the PIN turns out right.
  Future<PinCheckResult> begin() async {
    final failures = (await _load()).failures + 1;
    final nowMs = _now().millisecondsSinceEpoch;
    if (failures >= kPinWipeAtFailure) {
      await _secrets.write(wipePendingKey, '1');
      await _secrets.write(storageKey, '$failures|0|$nowMs');
      return PinCheckResult(PinOutcome.wiped, failures: failures);
    }
    final lock = pinLockFor(failures);
    final until = lock == null ? 0 : _now().add(lock).millisecondsSinceEpoch;
    await _secrets.write(storageKey, '$failures|$until|$nowMs');
    return PinCheckResult(
      PinOutcome.wrong,
      failures: failures,
      lockRemaining: lock,
    );
  }

  /// The PIN was right: forgive every counted try.
  Future<void> succeed() => reset();

  Future<void> reset() async {
    await _secrets.delete(storageKey);
    await _secrets.delete(wipePendingKey);
  }
}