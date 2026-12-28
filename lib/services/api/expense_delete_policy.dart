// `DELETE /api/expenses/{id}` policy (S-EXP): who may undo an expense, and how.
//
//   1. only an EXPENSE (`isCancellableExpenseVoucher`): never a receipt, a
//      transfer, a purchase / salary / refund payment (those are undone from
//      their own source);
//   2. a reason is mandatory (`reason_required`), the actor is the session
//      user, both go to the audit trail;
//   3. branch scope: the voucher's safe must belong to a branch the actor is
//      allowed (`branch_scope_denied`);
//   4. the actor's OWN voucher inside his CURRENT open shift (same branch) is
//      CANCELLED (the existing soft delete + mirror journal entry);
//   5. anything else — a closed shift, another user's voucher, no open shift —
//      is REVERSED with a linked document, never deleted, and needs a signed
//      approval proof from an authorised user who is not the executor
//      (`approval_required`); the same expense cannot be reversed twice
//      (`already_reversed`).
// No new permission code: the independent cancel/delete permission is
// `pos_expense_delete`; no separate reverse permission exists in the registry.
import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../../core/permissions/permission_codes.dart';
import '../../data/database/database.dart';
import '../../data/database/expense_reversal_dao.dart';
import '../audit_log.dart';
import 'api_user_context.dart';
import 'approval_proof.dart';
import 'document_identity.dart';

enum ExpenseDeleteMode { cancel, reverse }

/// The verdict of [planExpenseDelete]: either a refusal answer or the mode to
/// run (with the approver id when the mode needs one).
class ExpenseDeletePlan {
  const ExpenseDeletePlan.refuse(this.refusal)
      : mode = null,
        approverId = null;
  const ExpenseDeletePlan.run(this.mode, {this.approverId}) : refusal = null;
  final Response? refusal;
  final ExpenseDeleteMode? mode;
  final int? approverId;
}

Response expenseDeleteFailure(int status, String code, String message) =>
    Response(
      status,
      body: jsonEncode({'success': false, 'error': message, 'code': code}),
      headers: const {'content-type': 'application/json'},
    );

/// 403 code: the approver of a reversal is outside the expense's branch.
const String kApproverBranchScopeDeniedCode = 'approver_branch_scope_denied';

/// Whether [userId] may act on [branchId]: full-access users always; others
/// only on a branch they are allowed (a safe with no branch is refused).
Future<bool> userInBranchScope(AppDatabase db, int userId, int? branchId) async {
  if (await db.isFullBranchAccessUser(userId)) return true;
  final allowed = await db.getUserAccessibleBranchIds(userId);
  return branchId != null && allowed.contains(branchId);
}

/// The reason a request states: JSON body `{"reason": ...}` or `?reason=`.
String? expenseReasonOf(Request request, String body) {
  final q = request.requestedUri.queryParameters['reason'];
  if (q != null && q.trim().isNotEmpty) return q.trim();
  if (body.trim().isEmpty) return null;
  try {
    final j = jsonDecode(body);
    final r = j is Map ? j['reason'] : null;
    if (r is String && r.trim().isNotEmpty) return r.trim();
  } catch (_) {}
  return null;
}

/// Decides what to do with live expense [row] for [actorId]; mutates nothing
/// except the one-time consumption of an approval proof when a reversal is
/// authorised.
Future<ExpenseDeletePlan> planExpenseDelete(
  Request request,
  AppDatabase db,
  SafeTransactionData row,
  int actorId, {
  required String? reason,
}) async {
  if (!isCancellableExpenseVoucher(
    transactionType: row.transactionType,
    category: row.category,
    referenceType: row.referenceType,
    partyId: row.partyId,
    employeeId: row.employeeId,
  )) {
    return ExpenseDeletePlan.refuse(expenseDeleteFailure(
        409, 'not_an_expense', 'لا يُحذف بهذا المسار إلا مصروف'));
  }
  if (reason == null || reason.isEmpty) {
    return ExpenseDeletePlan.refuse(expenseDeleteFailure(
        422, 'reason_required', 'سبب الإلغاء أو العكس إلزامي'));
  }

  final safe = await (db.select(db.safes)..where((s) => s.id.equals(row.safeId)))
      .getSingleOrNull();
  if (!await userInBranchScope(db, actorId, safe?.branchId)) {
    return ExpenseDeletePlan.refuse(expenseDeleteFailure(
        403, 'branch_scope_denied', 'خزنة المصروف خارج فروعك المصرح بها'));
  }

  final shift = await db.getCurrentOpenShift(actorId);
  final shiftBranch = shift == null
      ? null
      : (shift.branchId ?? await db.getUserBranchId(actorId));
  final inOwnOpenShift = shift != null &&
      row.userId == actorId &&
      !row.createdAt.isBefore(shift.startTime) &&
      (shiftBranch == null ||
          safe?.branchId == null ||
          shiftBranch == safe!.branchId);
  if (inOwnOpenShift) return const ExpenseDeletePlan.run(ExpenseDeleteMode.cancel);

  // Reversal: a closed shift (or somebody else's voucher) is never deleted.
  if (await db.expenseReversalOf(row) != null) {
    return ExpenseDeletePlan.refuse(expenseDeleteFailure(
        409, 'already_reversed', 'هذا المصروف معكوس مسبقاً'));
  }
  if (row.globalId == null || row.globalId!.isEmpty) {
    return ExpenseDeletePlan.refuse(expenseDeleteFailure(409, 'no_global_id',
        'سند قديم بلا معرّف عالمي: لا يُعكس آلياً'));
  }
  // ق-4: the approver (owner of the signed proof) must also hold the scope of
  // the expense's branch. Checked BEFORE the proof is consumed, so a refused
  // approver does not burn it.
  final claims = ApprovalProof.parse(request.headers[ApprovalGate.headerName]);
  if (claims != null &&
      !await userInBranchScope(db, claims.approverId, safe?.branchId)) {
    return ExpenseDeletePlan.refuse(expenseDeleteFailure(
        403,
        kApproverBranchScopeDeniedCode,
        'المعتمِد خارج فرع خزنة المصروف: لا يعتمد عكس مصروف فرعٍ لا يملك نطاقه'));
  }
  final decision = await ApprovalGate.authorise(
      request, db, actorId, PermissionCodes.posExpenseDelete);
  if (decision == null) {
    return ExpenseDeletePlan.refuse(expenseDeleteFailure(
        403,
        'approval_required',
        'عكس مصروف وردية مغلقة يحتاج موافقة مخوَّل غير المنفّذ'));
  }
  if (!decision.isGranted) return ExpenseDeletePlan.refuse(decision.toResponse());
  return ExpenseDeletePlan.run(ExpenseDeleteMode.reverse,
      approverId: decision.claims?.approverId);
}

/// What `DELETE /api/expenses/{id}` did: the answer and whether a ledger /
/// safe change happened (so the caller broadcasts), and whether the original
/// row disappeared (cancel) or stayed (reversal).
class ExpenseDeleteOutcome {
  const ExpenseDeleteOutcome(this.response,
      {this.changed = false, this.cancelled = false, this.txId});
  final Response response;
  final bool changed;
  final bool cancelled;

  /// The main's id of the voucher (the path may carry a device's own number).
  final int? txId;
}

/// Runs the whole policy for the expense the request names ([pathId], or the
/// body's `globalId`: `resolveDocumentId`): look up, plan, cancel or reverse,
/// audit. Permission (`pos_expense_delete`) is checked by the caller.
Future<ExpenseDeleteOutcome> executeExpenseDelete(
  Request request,
  AppDatabase db,
  String pathId,
) async {
  Response ok([Map<String, dynamic> extra = const {}]) => Response.ok(
      jsonEncode({'success': true, ...extra}),
      headers: const {'content-type': 'application/json'});
  final actor = ApiUserCtx.userIdOf(request);
  if (actor == null) {
    return ExpenseDeleteOutcome(
        expenseDeleteFailure(401, 'no_session', 'Missing session'));
  }
  final body = await request.readAsString();
  final txId = await resolveDocumentId(
      db, 'safe_transactions', pathId, _globalIdOf(body));
  final row = txId == null
      ? null
      : await (db.select(db.safeTransactions)
            ..where((t) => t.id.equals(txId))
            ..limit(1))
          .getSingleOrNull();
  if (txId == null || row == null) {
    return ExpenseDeleteOutcome(
        expenseDeleteFailure(404, 'not_found', 'الحركة غير موجودة'));
  }
  // Already cancelled: a replay (offline queue) stays a no-op.
  if (row.deletedAt != null) return ExpenseDeleteOutcome(ok());

  final reason = expenseReasonOf(request, body);
  final plan = await planExpenseDelete(request, db, row, actor, reason: reason);
  if (plan.refusal != null) return ExpenseDeleteOutcome(plan.refusal!);

  try {
    if (plan.mode == ExpenseDeleteMode.cancel) {
      await db.deleteExpenseTransaction(txId);
      await auditExpenseUndo(db,
          mode: ExpenseDeleteMode.cancel,
          original: row,
          actorId: actor,
          reason: reason!);
      return ExpenseDeleteOutcome(ok(),
          changed: true, cancelled: true, txId: txId);
    }
    final reversalId = await db.reverseExpenseTransaction(
        transactionId: txId, reason: reason!, actorUserId: actor);
    await auditExpenseUndo(db,
        mode: ExpenseDeleteMode.reverse,
        original: row,
        actorId: actor,
        reason: reason,
        approverId: plan.approverId,
        reversalId: reversalId);
    return ExpenseDeleteOutcome(ok({'reversalId': reversalId, 'reversed': true}),
        changed: true);
  } on ExpenseReversalRejected catch (e) {
    return ExpenseDeleteOutcome(expenseDeleteFailure(409, e.code, e.message));
  }
}

Object? _globalIdOf(String body) {
  try {
    final j = jsonDecode(body);
    return j is Map ? j['globalId'] : null;
  } on FormatException {
    return null; // no body: the reason may be in the query
  }
}

/// Audit trail of the cancel / reverse (reason + executor + approver).
Future<void> auditExpenseUndo(
  AppDatabase db, {
  required ExpenseDeleteMode mode,
  required SafeTransactionData original,
  required int actorId,
  required String reason,
  int? approverId,
  int? reversalId,
}) async {
  final user = await (db.select(db.users)..where((u) => u.id.equals(actorId)))
      .getSingleOrNull();
  await AuditLog.record(
    mode == ExpenseDeleteMode.cancel ? 'expense_cancelled' : 'expense_reversed',
    level: AuditLevel.critical,
    userId: actorId,
    userName: user?.username ?? '#$actorId',
    entityType: 'safe_transaction',
    entityId: original.id,
    payload: {
      'voucher': original.voucherNumber,
      'amount': original.amount,
      'reason': reason,
      'executor': actorId,
      'approver': ?approverId,
      'reversal': ?reversalId,
    },
  );
}
