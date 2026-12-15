// FYA-B / d3: storage and the all-or-nothing transaction of fiscal-year
// activation (design.md sections 3-B, 4 and 5).
//
// A standalone library that imports database.dart (not a `part`): everything it
// needs from AppDatabase is public. The marker and the floor live in the
// existing `settings` table; there is no schema change.
//
// This is the only place under lib/ that calls `createFiscalYear` on the
// database (guarded by test/structural/fiscal_year_create_single_path_test.dart).

import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

import '../../core/fiscal_activation/fy_activation_code.dart';
import '../../core/fiscal_activation/fy_activation_errors.dart';
import '../../core/fiscal_activation/fy_activation_markers.dart';
import 'database.dart';
import 'fiscal_year_pending.dart';
import 'pg_config.dart';
import 'sync_interceptor.dart';

/// Why this device may not open a year with a code at all, or null when it may.
/// Client devices (their writes would stay local), the web channel (read only)
/// and a PostgreSQL device that fell back to a local SQLite are refused.
FyActivationFailure? fyActivationDeviceRefusal({bool? isWeb}) {
  if (isWeb ?? kIsWeb) return FyActivationFailure.webDevice;
  if (SyncInterceptor.isClientMode) return FyActivationFailure.clientDevice;
  if (PostgresConfig.isOfflineFallback) return FyActivationFailure.pgOffline;
  return null;
}

extension FiscalActivationStore on AppDatabase {
  /// True when a used-marker for [nonceHex] exists in the database.
  Future<bool> isFyNonceUsed(String nonceHex) async =>
      (await getSetting(fyUsedKey(nonceHex))) != null;

  /// The stored marker for [nonceHex] (null when absent or unreadable).
  Future<FyUsedMarker?> fyUsedMarker(String nonceHex) async =>
      FyUsedMarker.tryParse(await getSettingValue(fyUsedKey(nonceHex)));

  /// Largest signed `issuedAt` accepted on this database, or null.
  Future<DateTime?> fyTrustedFloor() async =>
      parseFyTrustedFloor(await getSettingValue(kFyTrustedFloorKey));

  /// A visible year whose first day is [day] (date only), or null.
  Future<FiscalYearData?> fiscalYearStartingOn(DateTime day) {
    final start = DateTime(day.year, day.month, day.day);
    final end = DateTime(day.year, day.month, day.day, 23, 59, 59, 999);
    return (select(fiscalYears)
          ..where((f) =>
              f.deletedAt.isNull() &
              f.startDate.isBiggerOrEqual(Variable(start)) &
              f.startDate.isSmallerOrEqual(Variable(end)))
          ..limit(1))
        .getSingleOrNull();
  }

  /// Opens the year and consumes the code in ONE transaction:
  /// read the marker, insert it (never replace), create the year, write the
  /// audit row, raise the trusted floor. Any failure undoes all of it, so a
  /// code is not burned by a failure that was not its fault.
  ///
  /// The caller has already verified the code. [payload.fyStart] must be the
  /// day of [startDate], else `wrongYear` before anything is written.
  Future<int> createFiscalYearWithActivation({
    required FyActivationPayload payload,
    required String codeFp,
    required String name,
    required DateTime startDate,
    required DateTime endDate,
    required String globalId,
    required int userId,
    required String userName,
    // Test seam only: runs inside the transaction between the marker read and
    // the marker insert, to reproduce the race of two devices. Production code
    // never passes it (guarded by the single-path structural test).
    Future<void> Function()? afterUsedCheck,
  }) async {
    final fyDay = DateTime(
        payload.fyStart.year, payload.fyStart.month, payload.fyStart.day);
    final reqDay = DateTime(startDate.year, startDate.month, startDate.day);
    if (fyDay != reqDay) {
      throw FiscalYearActivationRefused(
        FyActivationFailure.wrongYear,
        fyActivationMessage(FyActivationFailure.wrongYear,
            fyStart: fyDay, requested: reqDay),
      );
    }
    final fyText = _ymdText(fyDay);
    final key = fyUsedKey(payload.nonceHex);
    final nowUtc = DateTime.now().toUtc();

    return transaction(() async {
      // (a) already used?
      final existing = await getSetting(key);
      if (existing != null) {
        throw _alreadyUsed(FyUsedMarker.tryParse(existing.value));
      }
      if (afterUsedCheck != null) await afterUsedCheck();

      // (b) insert, never replace: a primary-key clash means another device
      // used the code a moment ago.
      final marker = FyUsedMarker(
        fyStart: fyText,
        yearId: null,
        userId: userId,
        userName: userName,
        usedAtUtc: nowUtc,
        issuedAt: payload.issuedAtUtc,
        kid: payload.kid,
        codeFp: codeFp,
      );
      await _insertUsedMarker(payload.nonceHex, key, marker);

      // (c) the year (rejects an overlap with its own message).
      final yearId = await createFiscalYear(
        name: name,
        startDate: startDate,
        endDate: endDate,
        globalId: globalId,
      );
      await (update(settings)..where((s) => s.key.equals(key))).write(
        SettingsCompanion(value: Value(marker.withYear(yearId).toJson())),
      );

      // (d) who, when, which year.
      await logActivity(
        userId: userId,
        userName: userName,
        action: 'fiscal_year_activated',
        entityType: 'fiscal_year',
        entityId: yearId,
        description: 'تفعيل السنة المالية $name (تبدأ $fyText) برمز Avalon',
        newValue: jsonEncode({
          'nonce': payload.nonceHex,
          'codeFp': codeFp,
          'kid': payload.kid,
          'issuedAt': payload.issuedAtUtc.toIso8601String(),
          'fyStart': fyText,
          'machineId': payload.subjectHex,
        }),
      );

      // (e) the floor only ever goes up.
      final floor = maxFloor(await fyTrustedFloor(), payload.issuedAtUtc)!;
      await setSetting(kFyTrustedFloorKey, floor.toIso8601String());
      return yearId;
    });
  }

  /// Inserts the used-marker (never replaces). A primary-key clash means
  /// another device used the code a moment ago.
  Future<void> _insertUsedMarker(
      String nonceHex, String key, FyUsedMarker marker) async {
    try {
      await into(settings).insert(
        SettingsCompanion.insert(key: key, value: Value(marker.toJson())),
      );
    } catch (e) {
      if (_isUniqueViolation(e)) {
        FyUsedMarker? other;
        try {
          other = await fyUsedMarker(nonceHex);
        } catch (_) {
          // PostgreSQL aborts the transaction on a failed statement.
        }
        throw _alreadyUsed(other);
      }
      rethrow;
    }
  }

  /// FYA-D / d7: activates an EXISTING pending year (no year is created).
  /// In ONE transaction: read the used-marker, make sure a pending year starts
  /// on the code's day, insert the marker (never replace), delete the pending
  /// mark, write the audit row, raise the trusted floor. Any failure undoes all
  /// of it. The caller has already verified the code.
  Future<int> activatePendingFiscalYearWithCode({
    required FyActivationPayload payload,
    required String codeFp,
    required int userId,
    required String userName,
    // Test seam only, like in createFiscalYearWithActivation.
    Future<void> Function()? afterUsedCheck,
  }) async {
    final fyDay = DateTime(
        payload.fyStart.year, payload.fyStart.month, payload.fyStart.day);
    final fyText = _ymdText(fyDay);
    final key = fyUsedKey(payload.nonceHex);
    final nowUtc = DateTime.now().toUtc();

    return transaction(() async {
      final existing = await getSetting(key);
      if (existing != null) {
        throw _alreadyUsed(FyUsedMarker.tryParse(existing.value));
      }
      if (afterUsedCheck != null) await afterUsedCheck();

      final pending = await pendingFiscalYearStartingOn(fyDay);
      if (pending == null) {
        throw FiscalYearActivationRefused(
          FyActivationFailure.noPendingYear,
          fyActivationMessage(FyActivationFailure.noPendingYear, fyStart: fyDay),
        );
      }
      await _insertUsedMarker(
        payload.nonceHex,
        key,
        FyUsedMarker(
          fyStart: fyText,
          yearId: pending.yearId,
          userId: userId,
          userName: userName,
          usedAtUtc: nowUtc,
          issuedAt: payload.issuedAtUtc,
          kid: payload.kid,
          codeFp: codeFp,
        ),
      );
      await removeFiscalYearPending(pending.yearId);
      await logActivity(
        userId: userId,
        userName: userName,
        action: 'fiscal_year_activated',
        entityType: 'fiscal_year',
        entityId: pending.yearId,
        description:
            'تفعيل السنة المالية المعلَّقة ${pending.name} (تبدأ $fyText) برمز Avalon',
        newValue: jsonEncode({
          'nonce': payload.nonceHex,
          'codeFp': codeFp,
          'kid': payload.kid,
          'issuedAt': payload.issuedAtUtc.toIso8601String(),
          'fyStart': fyText,
          'machineId': payload.subjectHex,
          'existingYear': true,
        }),
      );
      final floor = maxFloor(await fyTrustedFloor(), payload.issuedAtUtc)!;
      await setSetting(kFyTrustedFloorKey, floor.toIso8601String());
      return pending.yearId;
    });
  }
}

FiscalYearActivationRefused _alreadyUsed(FyUsedMarker? m) =>
    FiscalYearActivationRefused(
      FyActivationFailure.alreadyUsed,
      fyActivationMessage(
        FyActivationFailure.alreadyUsed,
        usedAt: m?.usedAtUtc.toLocal(),
        userName: (m == null || m.userName.isEmpty) ? null : m.userName,
      ),
    );

bool _isUniqueViolation(Object e) {
  final t = e.toString().toLowerCase();
  return t.contains('unique') ||
      t.contains('duplicate key') ||
      t.contains('constraint failed') ||
      t.contains('23505');
}

String _ymdText(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
