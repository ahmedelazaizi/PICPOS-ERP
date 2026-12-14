// 062 (D1-004) — PermissionEnforcer: thin throw-on-deny façade for the
// 6 criticalFinancialOps codes.
//
// Why a separate service rather than calling userHasPermission inline:
//  - Self-documenting at the call site: `enforcer.requireCriticalOp(...)`
//    signals "this throws if denied, no defensive null-check needed".
//  - Centralizes the Arabic-message + diagnostic-log pattern so future
//    additions stay consistent.
//  - Trivial to mock in tests.
//
// Design note: this file deliberately does NOT import `database.dart`,
// to avoid creating a circular import (database.dart → DAO part files
// → PermissionEnforcer → database.dart). Instead, the constructor takes
// a function reference matching the database's `userHasPermission`
// signature. Production callers pass `db.userHasPermission`; tests can
// pass a stub.
//
// See specs/062-wire-critical-financial-ops/contracts/critical-financial-gates.md C-1.

// يُصدَّر هنا ليبلغ أجزاءَ database.dart دون سطرِ import جديدٍ فيه (سقفُ الحجم).
export 'credit_limit_guard.dart';
// موجة الاسترداد (د): بوّابةُ سند «استرداد عميل» تصل الـDAO بالطريقة نفسها.
export 'customer_refund_service.dart';
// v201 P3-ب1: يصل المحلِّل النقي إلى `permissions_dao.dart` (part من
// database.dart الذي لا يُلمس) عبر هذا التصدير الموجود أصلاً في استيراده.
export '../core/permissions/permissions_branch_resolver.dart';
// م-ح-58: بوّابةُ وتدقيقُ الربط المحاسبي تصل `accounting_dao_writes.dart` (part)
// بالطريقة نفسها دون لمس `database.dart`.
export '../data/database/account_purposes/account_mapping_change_guard.dart';
// م-ح-59: تدقيقُ حدّ الائتمان بالقيمتين يصل `party_dao.dart` (part) كذلك.
export '../data/database/party_credit_limit_audit.dart';

import 'manager_approval_ledger.dart';

/// Signature of `AppDatabase.userHasPermission(userId, code)`.
typedef HasPermissionFn = Future<bool> Function(int userId, String code);

/// Thrown by [PermissionEnforcer.requireCriticalOp] when the calling user
/// does not hold the required permission. Carries both the code (for
/// programmatic handling) and an Arabic user-facing message.
class PermissionDeniedException implements Exception {
  PermissionDeniedException(this.code, this.message);
  final String code;
  final String message;
  @override
  String toString() => message;
}

class PermissionEnforcer {
  PermissionEnforcer(this._hasPermission);
  final HasPermissionFn _hasPermission;

  /// True iff the user holds the permission. `userId == null` (or 0) is
  /// treated as "no permission" — sync-replay paths and system-init
  /// callers MUST pass null. The downstream userHasPermission already
  /// exempts criticalFinancialOps from the system-admin auto-bypass
  /// (lib/data/database/daos/permissions_dao.dart:209-216).
  Future<bool> hasCriticalOp(int? userId, String code) async {
    if (userId == null || userId == 0) return false;
    return _hasPermission(userId, code);
  }

  /// Throws [PermissionDeniedException] iff the user does NOT hold the
  /// permission. The Arabic message names the missing permission so the
  /// dialog / snackbar that surfaces the throw can guide the operator.
  Future<void> requireCriticalOp({
    required int? userId,
    required String code,
    required String arabicReason,
  }) async {
    final ok = await hasCriticalOp(userId, code);
    if (!ok) {
      throw PermissionDeniedException(code, arabicReason);
    }
  }

  /// QA DEFECT-026 — the service/DAO-layer gate for codes that used to be
  /// checked only in the UI. Throws [PermissionDeniedException] whose message
  /// starts with `permission_denied:<code>` (the shape every client already
  /// parses via `permissionDeniedCodeOf`) iff neither [userId] nor the
  /// manager [approverUserId] holds [code]. `userId == null`/0 is denied (fail
  /// closed) — repository methods with no actor argument use [requireAmbient].
  /// [allowApproval] = false for segregation-of-duties codes (no manager override).
  /// The system admin passes like in every sibling check
  /// (`userHasPermission`), except the critical financial codes.
  Future<void> requireCode({
    required int? userId,
    required String code,
    required String what,
    int? approverUserId,
    bool allowApproval = true,
  }) async {
    if (userId != null && userId > 0 && await _hasPermission(userId, code)) {
      return;
    }
    if (allowApproval &&
        approverUserId != null &&
        approverUserId > 0 &&
        approverUserId != userId &&
        await _hasPermission(approverUserId, code)) {
      return;
    }
    // A manager approval the UI just collected for THIS requester and code
    // (`ManagerApprovalDialog` → ledger) stands in, exactly like the sale gate.
    if (allowApproval &&
        userId != null &&
        userId > 0 &&
        ManagerApprovalLedger.instance.approverFor(code, requesterId: userId) !=
            null) {
      return;
    }
    throw PermissionDeniedException(
      code,
      'permission_denied:$code — ليس لديك صلاحية $what ($code)',
    );
  }

  /// [requireCode] for repository methods that carry no actor argument:
  /// [ambientUserId] is the signed-in user (`SyncInterceptor.currentUserId`).
  /// `null` means a system context (background job, headless internals) —
  /// there is no person to check, so it passes; every interactive session and
  /// every API handler has an actor.
  Future<void> requireAmbient({
    required int? ambientUserId,
    required String code,
    required String what,
    int? approverUserId,
  }) async {
    if (ambientUserId == null || ambientUserId == 0) return;
    await requireCode(
      userId: ambientUserId,
      code: code,
      what: what,
      approverUserId: approverUserId,
    );
  }
}
