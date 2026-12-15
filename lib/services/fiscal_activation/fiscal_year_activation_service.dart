// FYA-B / d4: the fiscal-year activation service (design.md sections 3, 4, 5).
//
// - [preflight]: the dialog's check. It runs the device checks, verifies the
//   code with [FyActivationVerifier], looks for a used marker in the database
//   AND in the device secure storage, and leaves ONE pending grant in memory.
// - [verifyGrant]: the data layer's full re-check; it never trusts the preflight.
// - [afterCommit]: after the transaction only, copies the marker and the floor
//   to the secure storage and writes the critical audit trace.
// - [recordRejection]: a warning trace for every refusal.
//
// The database is the reference. The secure storage is a second copy that
// survives restoring an older database file on the same device.

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/fiscal_activation/fiscal_year_activation_gate.dart';
import '../../core/fiscal_activation/fy_activation_code.dart';
import '../../core/fiscal_activation/fy_activation_errors.dart';
import '../../core/fiscal_activation/fy_activation_markers.dart';
import '../../core/fiscal_activation/fy_activation_verifier.dart';
import '../../data/database/database.dart';
import '../../data/database/fiscal_activation_store.dart';
import '../../data/database/fiscal_year_pending.dart';
import '../../data/providers/providers.dart' show databaseProvider;
import '../audit_log.dart';
import '../license_service.dart';
import '../secure_storage_service.dart';

/// Outcome of [FiscalYearActivationService.preflight].
class FyPreflightResult {
  const FyPreflightResult._(this.payload, this.failure, this.message);

  const FyPreflightResult.ok(FyActivationPayload payload)
      : this._(payload, null, '');

  const FyPreflightResult.refused(FyActivationFailure failure, String message)
      : this._(null, failure, message);

  /// Present only when [ok].
  final FyActivationPayload? payload;
  final FyActivationFailure? failure;

  /// Arabic text for [failure]; empty when [ok].
  final String message;

  bool get ok => payload != null;
}

/// "This code is used": the marker (null when its text is unreadable).
class _Used {
  const _Used(this.marker);
  final FyUsedMarker? marker;
}

class FiscalYearActivationService {
  FiscalYearActivationService({
    required this.db,
    required this.secure,
    this.machineId,
    FyActivationVerifier? verifier,
    DateTime Function()? clock,
    FyActivationFailure? Function()? deviceCheck,
  })  : verifier = verifier ?? FyActivationVerifier.production(),
        _clock = clock ?? DateTime.now,
        _deviceCheck = deviceCheck ?? fyActivationDeviceRefusal;

  final AppDatabase db;
  final SecureStorageService secure;

  /// This device's machine id. Needed by [preflight] only; the data layer
  /// verifies with the machine id the grant carries.
  final Future<String> Function()? machineId;
  final FyActivationVerifier verifier;
  final DateTime Function() _clock;
  final FyActivationFailure? Function() _deviceCheck;

  // ---------------------------------------------------------------- preflight

  Future<FyPreflightResult> preflight(
    String code, {
    required int userId,
    required String userName,
    // FYA-D / d7: the code activates a year that already exists and is waiting
    // for activation, instead of opening a new one.
    bool activateExisting = false,
  }) async {
    final device = _deviceCheck();
    if (device != null) return _refuse(device);

    final idFn = machineId;
    if (idFn == null) {
      throw StateError('FiscalYearActivationService.machineId is required');
    }
    final machine = await idFn();
    final now = _clock().toUtc();

    final secureFloor = await _secureFloor();
    final floor = maxFloor(await db.fyTrustedFloor(), secureFloor);
    final result = await verifier.verify(
      code,
      machineId: machine,
      nowUtc: now,
      trustedFloor: floor,
    );
    if (!result.isValid) {
      return _refuse(
        fyFailureOf(result.rejection!, clockRolledBack: result.clockRolledBack),
        machine: machine,
        now: now,
      );
    }
    final payload = result.payload!;

    final used = await _usedState(payload.nonceHex);
    if (used != null) {
      return _refuse(FyActivationFailure.alreadyUsed,
          payload: payload, marker: used.marker);
    }

    final day = _localDay(payload.fyStart);
    if (activateExisting) {
      if (await db.pendingFiscalYearStartingOn(day) == null) {
        return _refuse(FyActivationFailure.noPendingYear, payload: payload);
      }
    } else if (await db.fiscalYearStartingOn(day) != null) {
      return _refuse(FyActivationFailure.yearExists, payload: payload);
    }

    FiscalYearActivationGate.offer(FiscalYearActivationGrant(
      codeText: FyCodeText.normalize(code),
      fyStart: day,
      userId: userId,
      userName: userName,
      machineId: machine,
      at: now,
      secureTrustedFloor: secureFloor,
    ));
    return FyPreflightResult.ok(payload);
  }

  // ------------------------------------------------------- data layer re-check

  /// The full verification the data layer repeats before opening a year.
  /// Returns the authenticated payload or throws [FiscalYearActivationRefused].
  Future<FyActivationPayload> verifyGrant(
      FiscalYearActivationGrant grant) async {
    final device = _deviceCheck();
    if (device != null) {
      throw FiscalYearActivationRefused(device, fyActivationMessage(device));
    }
    final now = _clock().toUtc();
    final floor = maxFloor(
      maxFloor(await db.fyTrustedFloor(), grant.secureTrustedFloor),
      await _secureFloor(),
    );
    final result = await verifier.verify(
      grant.codeText,
      machineId: grant.machineId,
      nowUtc: now,
      trustedFloor: floor,
    );
    if (!result.isValid) {
      final f =
          fyFailureOf(result.rejection!, clockRolledBack: result.clockRolledBack);
      throw FiscalYearActivationRefused(
          f, fyActivationMessage(f, machineId: grant.machineId, now: now));
    }
    final payload = result.payload!;
    final day = _localDay(payload.fyStart);
    if (day != grant.fyStart) {
      throw FiscalYearActivationRefused(
        FyActivationFailure.wrongYear,
        fyActivationMessage(FyActivationFailure.wrongYear,
            fyStart: day, requested: grant.fyStart),
      );
    }
    final used = await _usedState(payload.nonceHex);
    if (used != null) {
      throw FiscalYearActivationRefused(
        FyActivationFailure.alreadyUsed,
        fyActivationMessage(
          FyActivationFailure.alreadyUsed,
          usedAt: used.marker?.usedAtUtc.toLocal(),
          userName: used.marker?.userName,
        ),
      );
    }
    return payload;
  }

  // ------------------------------------------------- activate an existing year

  /// FYA-D / d7: activates the pending year that starts on [startDate] with the
  /// grant the dialog left in the gate: take it once, verify it again in full,
  /// then one transaction (marker, pending mark removed, audit row, floor), then
  /// the secure-storage copy. Mirrors the repository's year creation, but no
  /// year is created. Returns the year id.
  Future<int> activatePendingYear(DateTime startDate) async {
    FiscalYearActivationGrant? grant;
    try {
      grant = FiscalYearActivationGate.take(startDate);
    } on FiscalYearActivationRefused catch (e) {
      await recordRejection(e.failure);
      rethrow;
    }
    if (grant == null) throw const FiscalYearActivationRequired();
    FyActivationPayload? payload;
    final int yearId;
    final codeFp = FyCodeText.fingerprint(grant.codeText);
    try {
      payload = await verifyGrant(grant);
      yearId = await db.activatePendingFiscalYearWithCode(
        payload: payload,
        codeFp: codeFp,
        userId: grant.userId,
        userName: grant.userName,
      );
    } catch (e) {
      if (e is FiscalYearActivationRefused) {
        await recordRejection(e.failure,
            payload: payload, userId: grant.userId, userName: grant.userName);
      } else {
        // Rolled back: the code is not burned; keep the grant for a retry.
        FiscalYearActivationGate.offer(grant);
      }
      rethrow;
    }
    await afterCommit(
      payload: payload,
      codeFp: codeFp,
      yearId: yearId,
      userId: grant.userId,
      userName: grant.userName,
    );
    return yearId;
  }

  // -------------------------------------------------------------- after commit

  /// After the transaction committed: the secure-storage copy of the marker and
  /// the floor, then the critical audit trace. Never throws.
  Future<void> afterCommit({
    required FyActivationPayload payload,
    required String codeFp,
    required int yearId,
    required int userId,
    required String userName,
  }) async {
    final fyText = _ymd(_localDay(payload.fyStart));
    final marker = FyUsedMarker(
      fyStart: fyText,
      yearId: yearId,
      userId: userId,
      userName: userName,
      usedAtUtc: _clock().toUtc(),
      issuedAt: payload.issuedAtUtc,
      kid: payload.kid,
      codeFp: codeFp,
    );
    await _secureWrite(fyUsedKey(payload.nonceHex), marker.toJson());
    final floor = maxFloor(await _secureFloor(), payload.issuedAtUtc)!;
    await _secureWrite(kFyTrustedFloorKey, floor.toIso8601String());
    await AuditLog.record(
      'fiscal_year_activated',
      level: AuditLevel.critical,
      payload: {
        'fyStart': fyText,
        'nonce': payload.nonceHex,
        'codeFp': codeFp,
        'kid': payload.kid,
        'yearId': yearId,
      },
      userId: userId,
      userName: userName,
      entityType: 'fiscal_year',
      entityId: yearId,
    );
  }

  /// A warning trace for a refusal. The nonce and the year start are recorded
  /// only when [payload] is given, i.e. the signature was valid; the code text
  /// is never recorded.
  Future<void> recordRejection(
    FyActivationFailure failure, {
    FyActivationPayload? payload,
    int? userId,
    String? userName,
  }) =>
      AuditLog.record(
        'fiscal_year_activation_rejected',
        level: AuditLevel.warning,
        payload: {
          'reason': failure.name,
          if (payload != null) 'fyStart': _ymd(_localDay(payload.fyStart)),
          if (payload != null) 'nonce': payload.nonceHex,
        },
        userId: userId,
        userName: userName ?? 'SYSTEM',
        entityType: 'fiscal_year',
      );

  // ---------------------------------------------------------------- internals

  FyPreflightResult _refuse(
    FyActivationFailure failure, {
    String? machine,
    DateTime? now,
    FyActivationPayload? payload,
    FyUsedMarker? marker,
  }) {
    // ignore: discarded_futures
    recordRejection(failure, payload: payload);
    return FyPreflightResult.refused(
      failure,
      fyActivationMessage(
        failure,
        machineId: machine,
        now: now?.toLocal(),
        fyStart: payload == null ? null : _localDay(payload.fyStart),
        usedAt: marker?.usedAtUtc.toLocal(),
        userName: marker?.userName,
      ),
    );
  }

  /// A used marker from the database or the secure storage, or null. A marker
  /// found in only one place is copied to the other (the database copy goes to
  /// the secure storage; design.md section 7, "interrupted between the
  /// transaction and the secure write").
  Future<_Used?> _usedState(String nonceHex) async {
    final key = fyUsedKey(nonceHex);
    final inDb = await db.getSetting(key);
    final inSecure = await _secureRead(key);
    if (inDb == null && inSecure == null) return null;
    if (inDb != null && inSecure == null && inDb.value != null) {
      await _secureWrite(key, inDb.value!);
    }
    return _Used(FyUsedMarker.tryParse(inDb?.value ?? inSecure));
  }

  Future<DateTime?> _secureFloor() async =>
      parseFyTrustedFloor(await _secureRead(kFyTrustedFloorKey));

  Future<String?> _secureRead(String key) async {
    try {
      return await secure.read(key);
    } catch (e) {
      debugPrint('[FYA] secure read failed: ${e.runtimeType}');
      return null;
    }
  }

  Future<void> _secureWrite(String key, String value) async {
    try {
      await secure.write(key, value);
    } catch (e) {
      debugPrint('[FYA] secure write failed: ${e.runtimeType}');
    }
  }

  static DateTime _localDay(DateTime d) => DateTime(d.year, d.month, d.day);

  static String _ymd(DateTime d) => '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

/// The service on this device's database, license machine id and secure storage.
final fiscalYearActivationServiceProvider =
    Provider<FiscalYearActivationService>((ref) {
  return FiscalYearActivationService(
    db: ref.watch(databaseProvider),
    secure: ref.watch(secureStorageServiceProvider),
    machineId: ref.read(licenseServiceProvider).getMachineId,
  );
});
