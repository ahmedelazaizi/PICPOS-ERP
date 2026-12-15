// FYA-B / d4: the one pending authorisation that connects the activation
// dialog to the data layer (design.md section 3-A step 11 and 3-B step 1).
//
// Static and in memory, like EditionState: the data layer reads it without a
// Riverpod Ref. Nothing here is ever written to the database.

import 'fy_activation_errors.dart';

/// What the preflight proved, kept for [FiscalYearActivationGate.ttl].
class FiscalYearActivationGrant {
  const FiscalYearActivationGrant({
    required this.codeText,
    required this.fyStart,
    required this.userId,
    required this.userName,
    required this.machineId,
    required this.at,
    this.secureTrustedFloor,
  });

  /// The normalized code (135 characters). Never logged.
  final String codeText;

  /// Start day of the year the code opens (date only).
  final DateTime fyStart;
  final int userId;
  final String userName;

  /// Machine id read at preflight; the data layer verifies against it.
  final String machineId;

  /// When the preflight succeeded; the grant lives [FiscalYearActivationGate.ttl].
  final DateTime at;

  /// Trusted floor read from the secure storage at preflight (the database
  /// floor is read again by the data layer).
  final DateTime? secureTrustedFloor;
}

class FiscalYearActivationGate {
  FiscalYearActivationGate._();

  /// Validity of a pending authorisation.
  static const Duration ttl = Duration(minutes: 15);

  /// Clock of the gate. Tests replace it.
  static DateTime Function() clock = DateTime.now;

  static FiscalYearActivationGrant? _grant;

  /// Stores the grant (replaces any pending one). Production entry point.
  static void offer(FiscalYearActivationGrant grant) => _grant = grant;

  /// Test hook: replaces or empties the pending grant. Only tests may call it;
  /// `test/structural/fiscal_year_create_single_path_test.dart` enforces that
  /// nothing under `lib/` does.
  static void set(FiscalYearActivationGrant? grant) => _grant = grant;

  /// The pending grant, if it is still alive. Does not consume it.
  static FiscalYearActivationGrant? peek() {
    final g = _grant;
    if (g == null) return null;
    if (_expired(g)) {
      _grant = null;
      return null;
    }
    return g;
  }

  /// Consumes the pending grant for a year starting on [startDate].
  ///
  /// - no grant, or an expired one: `null` (the expired one is dropped);
  /// - a grant for another day: throws [FiscalYearActivationRefused]
  ///   (`wrongYear`) and keeps the grant so the user can retry with the right
  ///   date;
  /// - a match: returns it and clears it, so one authorisation opens one year.
  static FiscalYearActivationGrant? take(DateTime startDate) {
    final g = peek();
    if (g == null) return null;
    final want = DateTime(startDate.year, startDate.month, startDate.day);
    final have = DateTime(g.fyStart.year, g.fyStart.month, g.fyStart.day);
    if (want != have) {
      throw FiscalYearActivationRefused(
        FyActivationFailure.wrongYear,
        fyActivationMessage(
          FyActivationFailure.wrongYear,
          fyStart: have,
          requested: want,
        ),
      );
    }
    _grant = null;
    return g;
  }

  /// Drops any pending grant.
  static void clear() => _grant = null;

  static bool _expired(FiscalYearActivationGrant g) =>
      clock().difference(g.at) > ttl;
}
