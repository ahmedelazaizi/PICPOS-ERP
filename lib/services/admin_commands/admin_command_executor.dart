import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/errors/app_exceptions.dart';
import '../../domain/models/hr_employee_file.dart';

import '../../core/permissions/permission_codes.dart';
import '../../data/database/database.dart';
import '../../data/mappers/product_mapper.dart';
import '../../data/repositories/purchases_repository_impl.dart';
import '../../data/repositories/returns_repository_impl.dart';
import '../../data/repositories/return_drafts_repository.dart';
import '../../domain/models/return_draft.dart';
import '../../domain/entities/product_entity.dart';
import '../../domain/repositories/purchases_repository.dart';
import '../accounting_service.dart';

abstract interface class AdminCommandHandler {
  Future<Map<String, Object?>> execute(Map<String, dynamic> command);
}

/// Executes only the cloud-admin approval command allowlist. UI and mirror
/// permission state are deliberately absent; identity and grants come from the
/// local desktop database for every execution.
class AdminCommandExecutor implements AdminCommandHandler {
  AdminCommandExecutor(this.db, [this.accounting]);
  final AppDatabase db;
  final AccountingService? accounting;

  static const _permissions = <String, String>{
    'approve.sales_return_draft': PermissionCodes.salesReturnApprove,
    'reject.sales_return_draft': PermissionCodes.salesReturnApprove,
    'approve.purchase_return_draft': PermissionCodes.purchasesReturnApprove,
    'reject.purchase_return_draft': PermissionCodes.purchasesReturnApprove,
    'leave.approve': PermissionCodes.hrLeaveApprove,
    'leave.reject': PermissionCodes.hrLeaveApprove,
    'payroll.approve': PermissionCodes.hrPayrollApprove,
    'payroll.reject': PermissionCodes.hrPayrollApprove,
    'journal.approve': PermissionCodes.accountingJournalApprove,
    'journal.reject': PermissionCodes.accountingJournalApprove,
  };

  String _canonical(Object? value) {
    Object? sort(Object? v) {
      if (v is Map) {
        final keys = v.keys.map((e) => '$e').toList()..sort();
        return {for (final key in keys) key: sort(v[key])};
      }
      if (v is List) return v.map(sort).toList();
      return v;
    }

    return jsonEncode(sort(value));
  }

  @override
  Future<Map<String, Object?>> execute(Map<String, dynamic> command) async {
    final id = '${command['id'] ?? command['commandId'] ?? ''}'.trim();
    final type = '${command['type'] ?? ''}';
    final params = Map<String, dynamic>.from(
      command['params'] as Map? ?? const {},
    );
    final userGlobalId = '${(command['user'] as Map?)?['globalId'] ?? ''}';
    final payload = _canonical({
      'type': type,
      'params': params,
      'expectedVersion': command['expectedVersion'],
      'userGlobalId': userGlobalId,
    });
    if (id.isEmpty || !_permissions.containsKey(type)) {
      return {'status': 'rejected', 'reason': 'validation_failed'};
    }
    return db.transaction(() async {
      final prior = await db.remoteCommand(id);
      if (prior != null) {
        if (prior['payload_json'] != payload) {
          return {'status': 'rejected', 'reason': 'command_id_conflict'};
        }
        final result = jsonDecode('${prior['result_json'] ?? '{}'}');
        return Map<String, Object?>.from(result as Map);
      }
      final claimed = await db.customUpdate(
        'INSERT INTO remote_commands(command_id,type,user_global_id,status,payload_json) '
        'VALUES(?,?,?,?,?) ON CONFLICT(command_id) DO NOTHING',
        variables: [
          Variable<String>(id),
          Variable<String>(type),
          Variable<String>(userGlobalId),
          const Variable<String>('executing'),
          Variable<String>(payload),
        ],
      );
      if (claimed != 1) {
        final raced = await db.remoteCommand(id);
        if (raced == null || raced['payload_json'] != payload) {
          return {'status': 'rejected', 'reason': 'command_id_conflict'};
        }
        final saved = jsonDecode('${raced['result_json'] ?? '{}'}');
        return Map<String, Object?>.from(saved as Map);
      }
      Map<String, Object?> result;
      try {
        final userRow = await db
            .customSelect(
              'SELECT id, display_name, is_active, is_locked FROM users WHERE global_id = ? AND deleted_at IS NULL',
              variables: [Variable<String>(userGlobalId)],
            )
            .getSingleOrNull();
        if (userRow == null ||
            userRow.data['is_active'] == false ||
            userRow.data['is_active'] == 0) {
          throw const _CommandFailure('not_found');
        }
        if (userRow.data['is_locked'] == true ||
            userRow.data['is_locked'] == 1) {
          throw const _CommandFailure('account_locked');
        }
        final userId = (userRow.data['id'] as num).toInt();
        if (!await db.userHasPermission(
              userId,
              PermissionCodes.mobileAdminAccess,
            ) ||
            !await db.userHasPermission(
              userId,
              PermissionCodes.dashboardAccess,
            ) ||
            (await db.getSettingValue('mobile_admin_user_$userGlobalId') ?? '')
                .isEmpty) {
          throw const _CommandFailure('permission_denied');
        }
        if (!await db.userHasPermission(userId, _permissions[type]!)) {
          throw const _CommandFailure('permission_denied');
        }
        final args = await _target(type, params);
        final branchId = args.branchId;
        final access = await db
            .customSelect(
              'SELECT branch_id FROM user_branch_access WHERE user_id = ?',
              variables: [Variable<int>(userId)],
            )
            .get();
        if (access.isNotEmpty &&
            (branchId == null ||
                !access.any(
                  (r) => (r.data['branch_id'] as num).toInt() == branchId,
                ))) {
          throw const _CommandFailure('permission_denied');
        }
        final rawExpected = command['expectedVersion'];
        final expected = rawExpected is num
            ? rawExpected.toInt()
            : int.tryParse('$rawExpected');
        if (expected == null || expected != args.version)
          throw const _CommandFailure('stale');
        result = await db.transaction(
          () => _apply(
            type,
            params,
            userId,
            args,
            '${userRow.data['display_name'] ?? 'User'}',
          ),
        );
      } on _CommandFailure catch (failure) {
        result = {'status': 'rejected', 'reason': failure.code};
      } on HrException {
        result = {'status': 'rejected', 'reason': 'validation_failed'};
      } on ReturnDraftException {
        result = {'status': 'rejected', 'reason': 'validation_failed'};
      } on ShiftRequiredException {
        result = {'status': 'rejected', 'reason': 'validation_failed'};
      } on JournalMakerCheckerException catch (failure) {
        result = {'status': 'rejected', 'reason': failure.code};
      } on PurchaseReturnPeriodException {
        result = {'status': 'rejected', 'reason': 'period_closed'};
      }
      await db.customStatement(
        'UPDATE remote_commands SET status = ?, result_json = ?, rejection_reason = ?, executed_at = ? WHERE command_id = ?',
        [
          result['status'],
          jsonEncode(result),
          result['reason'],
          DateTime.now().millisecondsSinceEpoch,
          id,
        ],
      );
      return result;
    });
  }

  Future<_Target> _target(String type, Map<String, dynamic> p) async {
    final id = _id(
      p,
      type.startsWith('leave.')
          ? 'requestId'
          : type.startsWith('payroll.')
          ? 'runId'
          : type.startsWith('journal.')
          ? 'entryId'
          : 'draftId',
    );
    final (table, sql, branchCol) = switch (type) {
      'approve.sales_return_draft' || 'reject.sales_return_draft' => (
        'return_drafts',
        'SELECT id,branch_id,row_version AS version,status,kind FROM return_drafts WHERE id = ? AND deleted_at IS NULL',
        'branch_id',
      ),
      'approve.purchase_return_draft' || 'reject.purchase_return_draft' => (
        'return_drafts',
        'SELECT id,branch_id,row_version AS version,status,kind FROM return_drafts WHERE id = ? AND deleted_at IS NULL',
        'branch_id',
      ),
      'leave.approve' || 'leave.reject' => (
        'hr_leave_requests',
        'SELECT r.id,e.branch_id,r.row_version AS version,r.status FROM hr_leave_requests r JOIN employees e ON e.id=r.employee_id WHERE r.id=? AND r.deleted_at IS NULL',
        'branch_id',
      ),
      'payroll.approve' || 'payroll.reject' => (
        'hr_payroll_runs',
        'SELECT id,branch_id,row_version AS version,status FROM hr_payroll_runs WHERE id=? AND deleted_at IS NULL',
        'branch_id',
      ),
      _ => (
        'journal_entries',
        'SELECT id,branch_id,row_version AS version,status,is_posted FROM journal_entries WHERE id=? AND is_deleted=${db.sqlBool(false)}',
        'branch_id',
      ),
    };
    final row = await db
        .customSelect(
          '$sql${db.isPostgres ? ' FOR UPDATE' : ''}',
          variables: [Variable<int>(id)],
        )
        .getSingleOrNull();
    if (row == null) throw const _CommandFailure('not_found');
    if (table == 'return_drafts' &&
        row.data['kind'] != (type.contains('sales_') ? 'sales' : 'purchase'))
      throw const _CommandFailure('not_found');
    return _Target(
      id,
      row.data[branchCol] as int?,
      (row.data['version'] as num?)?.toInt() ?? 0,
      row.data['status'] as String? ?? '',
      row.data,
    );
  }

  int _id(Map<String, dynamic> params, String key) {
    final value = params[key];
    final parsed = switch (value) {
      int number when number > 0 => number,
      num number
          when number.isFinite && number > 0 && number == number.toInt() =>
        number.toInt(),
      String text => int.tryParse(text.trim()),
      _ => null,
    };
    if (parsed != null && parsed > 0) return parsed;
    throw const _CommandFailure('validation_failed');
  }

  Future<Map<String, Object?>> _apply(
    String type,
    Map<String, dynamic> p,
    int userId,
    _Target t,
    String userName,
  ) async {
    final approve = type.startsWith('approve.') || type.endsWith('.approve');
    final reason = '${p['reason'] ?? ''}'.trim();
    if (!approve && reason.isEmpty)
      throw const _CommandFailure('validation_failed');
    if (type.contains('sales_return_draft') ||
        type.contains('purchase_return_draft')) {
      if (!approve) {
        if (t.status != 'draft') throw const _CommandFailure('stale');
        final changed = await db.customUpdate(
          "UPDATE return_drafts SET status='rejected', rejection_reason=?, "
          'last_modified_at=?, row_version=row_version+1 WHERE id=? AND status=\'draft\'',
          variables: [
            Variable<String>(reason),
            Variable<int>(DateTime.now().millisecondsSinceEpoch ~/ 1000),
            Variable<int>(t.id),
          ],
        );
        if (changed != 1) throw const _CommandFailure('stale');
        await db.customStatement(
          'INSERT INTO activity_logs(user_id,user_name,action,entity_type,entity_id,description) '
          'VALUES(?,?,?,?,?,?)',
          [
            userId,
            userName,
            'remote_approval_rejected',
            'return_draft',
            t.id,
            'رفض مسودة المرتجع #${t.id}: $reason',
          ],
        );
      } else {
        if (t.status != 'draft') throw const _CommandFailure('stale');
        final draft = await db.getReturnDraft(t.id);
        if (draft == null || !draft.isDraft)
          throw const _CommandFailure('stale');
        if (draft.kind == ReturnDraftKind.sales) {
          final invoice = await db.getSalesInvoiceById(draft.originalInvoiceId);
          if (invoice == null) throw const _CommandFailure('not_found');
          final cache = <int, ProductEntity>{};
          for (final item in await db.getSalesInvoiceItems(invoice.id)) {
            final product = await db.getProductById(item.productId);
            if (product != null) cache[item.productId] = product.toEntity();
          }
          final service = accounting;
          if (service == null)
            throw StateError('AccountingService is unavailable');
          final posted = await ReturnsRepositoryImpl(db, service)
              .processSalesReturn(
                invoice: invoice,
                returnQuantities: draft.quantities,
                productCache: cache,
                reason: draft.reason,
                userId: userId,
                userName: userName,
                isFullReturn: draft.isFullReturn,
                isDamaged: draft.isDamaged,
                // المعتمِدُ تحقّق أعلاه من `salesReturnApprove`.
                permissionsPreVerified: true,
              );
          if (!posted) throw const _CommandFailure('validation_failed');
        } else {
          final invoice = await db.getPurchaseInvoiceById(
            draft.originalInvoiceId,
          );
          if (invoice == null) throw const _CommandFailure('not_found');
          final items = await db.getPurchaseInvoiceItemsWithProduct(invoice.id);
          final returnItems = [
            for (final row in items)
              if ((draft.quantities[row.item.id] ?? 0) > 0)
                PurchaseReturnItem(
                  itemId: row.item.id,
                  productId: row.item.productId,
                  returnQuantity: draft.quantities[row.item.id]!,
                  unitCost: row.item.unitCost,
                  taxAmount: row.item.taxAmount,
                  originalQuantity: row.item.quantity,
                  quantityInBase: row.item.quantityInBase,
                ),
          ];
          if (returnItems.isEmpty)
            throw const _CommandFailure('validation_failed');
          final service = accounting;
          if (service == null)
            throw StateError('AccountingService is unavailable');
          await PurchasesRepositoryImpl(db, service).processPurchaseReturn(
            invoice: invoice,
            returnItems: returnItems,
            reason: draft.reason,
          );
        }
        await ReturnDraftsRepository(db).markPosted(draft);
      }
    } else if (type == 'leave.approve' || type == 'leave.reject') {
      if (t.status != 'submitted') throw const _CommandFailure('stale');
      if (approve) {
        await db.approveLeaveRequest(
          t.id,
          actorUserId: userId,
          canApproveAll: true,
        );
      } else {
        await db.rejectLeaveRequest(
          t.id,
          actorUserId: userId,
          canApproveAll: true,
          note: reason,
        );
      }
    } else if (type == 'payroll.approve' || type == 'payroll.reject') {
      if (t.status != 'reviewed') throw const _CommandFailure('stale');
      if (approve)
        await db.approvePayrollRun(t.id, userId: userId);
      else
        await db.rejectPayrollRun(t.id, userId: userId, reason: reason);
    } else if (type == 'journal.approve' || type == 'journal.reject') {
      if (t.status != 'draft' && t.status != 'pending')
        throw const _CommandFailure('stale');
      if (approve)
        await db.approveJournalEntry(t.id, userId);
      else
        await db.rejectJournalEntry(t.id, userId, reason: reason);
    }
    return {
      'status': 'done',
      'result': {'id': t.id},
    };
  }
}

class _Target {
  const _Target(this.id, this.branchId, this.version, this.status, this.data);
  final int id;
  final int? branchId;
  final int version;
  final String status;
  final Map<String, dynamic> data;
}

class _CommandFailure implements Exception {
  const _CommandFailure(this.code);
  final String code;
}
