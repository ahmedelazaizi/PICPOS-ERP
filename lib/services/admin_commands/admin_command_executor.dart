import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:picpos_api_client/picpos_api_client.dart' show CommandRejectCodes;

import '../../core/edition/effective_edition.dart';
import '../../core/errors/app_exceptions.dart';
import '../../core/logging/diagnostic_logger.dart';
import '../../domain/models/hr_employee_file.dart';

import '../../core/permissions/permission_codes.dart';
import '../../data/database/cash_customer_balance_guard.dart';
import '../../data/database/database.dart';
import '../../data/database/permission_grant_mode.dart';
import '../../data/database/pg_config.dart' show PostgresConfig;
import '../../data/mappers/product_mapper.dart';
import '../../data/repositories/purchases_repository_impl.dart';
import '../../data/repositories/returns_repository_impl.dart';
import '../../data/repositories/return_drafts_repository.dart';
import '../../domain/models/return_draft.dart';
import '../../domain/models/sales_return_refund_split.dart' show ReturnRefundMode;
import '../../domain/entities/product_entity.dart';
import '../../domain/repositories/purchases_repository.dart';
import '../accounting_service.dart';
import 'admin_command_alerts.dart';
import 'admin_command_envelope_verifier.dart';
import 'admin_command_retention.dart';
import 'admin_device_keys.dart';
import 'diagnostic_text.dart';
import 'no_cash_safe.dart';
import 'remote_command_changes.dart';

/// رمزُ رفضِ أمرٍ خارج الإصدار (يطابق رمزَ بوابة المسارات؛ نصّيٌّ محليٌّ إلى أن
/// يُضاف إلى الحزمة).
const String kEditionNotEnabled = 'edition_not_enabled';

/// أوامرُ الموارد البشرية والمحاسبة: لا وجودَ لهذه الوحدات في «لايت».
bool _isLiteBlockedCommand(String type) =>
    type.startsWith('leave.') ||
    type.startsWith('payroll.') ||
    type.startsWith('journal.');

abstract interface class AdminCommandHandler {
  Future<Map<String, Object?>> execute(Map<String, dynamic> command);
}

/// Executes only the cloud-admin approval command allowlist. UI and mirror
/// permission state are deliberately absent; identity and grants come from the
/// local desktop database for every execution.
///
/// v2 (admin_security_plan §5.5): a command is a phone-signed envelope
/// (`envelope` + `sig`). The executor verifies it against the desktop's own
/// registry of device keys before anything else and reads `type`, `params`,
/// `expectedVersion` and the user ONLY from the signed envelope; the unsigned
/// fields the cloud relays beside it are never trusted.
class AdminCommandExecutor implements AdminCommandHandler {
  /// [audience] yields this desktop's `commandAudience` (null = no usable
  /// signing key, so every command is rejected).
  AdminCommandExecutor(
    this.db, [
    this.accounting,
    Future<String?> Function()? audience,
    DateTime Function()? now,
  ]) : _now = now ?? DateTime.now,
       _verifier = AdminCommandVerifier(
         AdminDeviceKeys(db, now: now),
         audience: audience ?? (() async => null),
         now: now,
       ),
       _alerts = AdminCommandAlerts(db, now: now);
  final AppDatabase db;
  final AccountingService? accounting;
  final DateTime Function() _now;
  final AdminCommandVerifier _verifier;
  final AdminCommandAlerts _alerts;
  DateTime? _lastPurge;

  /// Returned while the host runs on its offline fallback; not a final status.
  static const Map<String, Object?> deferredWhileOffline = {
    'status': 'deferred',
    'reason': 'offline_fallback',
  };

  /// رمزُ رفضِ المنح المشروط (يطابق رمزَ مضيف LAN `approval_required`).
  static const _approvalRequired = 'approval_required';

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
    // On the SQLite fallback the device registry, the ledger and the entities
    // are stale copies (review N2): nothing is decided or run, nothing is
    // written. A non-final status leaves the item for redelivery once the
    // PostgreSQL host is back.
    if (PostgresConfig.isOfflineFallback) return deferredWhileOffline;
    await _purgeLedgerIfDue();
    final rawEnvelope = command['envelope'];
    final rawSig = command['sig'];
    final hint = _Hint(rawEnvelope);
    if (!await AdminRemoteCommandsSwitch.isEnabled(db)) {
      return _refuse(hint, CommandRejectCodes.remoteCommandsDisabled);
    }
    // Replay of bytes the desktop already verified and stored: the stored
    // result comes back, nothing runs twice (valid even after `exp`).
    if (rawEnvelope is Map && rawSig is String && hint.id.isNotEmpty) {
      final prior = await db.remoteCommand(hint.id);
      if (prior != null) {
        if (prior['payload_json'] != _signedPayload(rawEnvelope, rawSig)) {
          return _refuse(hint, 'command_id_conflict');
        }
        final saved = jsonDecode('${prior['result_json'] ?? '{}'}');
        return Map<String, Object?>.from(saved as Map);
      }
    }
    final check = await _verifier.check(
      rawEnvelope,
      rawSig,
      cloudUserGlobalId: switch (command['user']) {
        final Map user => user['globalId'],
        _ => null, // a malformed `user` is a mismatch, never a crash (M3)
      },
    );
    final signed = check.envelope;
    if (signed == null) {
      return _refuse(
        hint,
        check.rejection!,
        fingerprint: check.fingerprint,
        // A user_mismatch means the claimed `uid` is NOT the device's owner:
        // it stays an unattributed event (review N3).
        userVerified:
            check.signatureTrusted &&
            check.rejection != CommandRejectCodes.userMismatch,
        persistPayload: check.signatureTrusted && rawEnvelope is Map && rawSig is String
            ? _signedPayload(rawEnvelope, rawSig)
            : null,
      );
    }
    final id = signed.id;
    final type = signed.type;
    final params = Map<String, dynamic>.from(signed.params);
    final userGlobalId = signed.userId;
    final payload = _signedPayload(rawEnvelope as Map, rawSig as String);
    final fingerprint = check.fingerprint;
    if (!_permissions.containsKey(type)) {
      return _refuse(hint, 'validation_failed', fingerprint: fingerprint);
    }
    AdminCommandRecord? freshRecord;
    // CON-C: any error that escapes the transaction used to roll back the
    // audit row with everything else and be swallowed by the relay worker,
    // so the command was redelivered forever in silence. It now ends as a
    // final `execution_failed` refusal (see [_executionFailed]).
    final outcome = await db.transaction<Map<String, Object?>>(() async {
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
        // Re-read the two facts that can change while the command waits
        // (review M11): a local revocation or the kill switch that lands
        // between the check above and this transaction still stops it.
        if (!await AdminRemoteCommandsSwitch.isEnabled(db)) {
          throw const _CommandFailure(CommandRejectCodes.remoteCommandsDisabled);
        }
        final deviceNow = await _verifier.keys.get(signed.deviceId);
        if (deviceNow == null || deviceNow.revokedAt != null) {
          throw const _CommandFailure(CommandRejectCodes.deviceRevoked);
        }
        // «لايت» بلا موارد بشرية ولا محاسبة: الرفض النهائي هنا يسبق كل فحص
        // صلاحية (حتى لمدير النظام) ويُسجَّل في الدفتر كسائر الرفوض.
        if (EffectiveEdition.isLite && _isLiteBlockedCommand(type)) {
          throw const _CommandFailure(kEditionNotEnabled);
        }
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
        // DEFECT-306 (قرار 9-12-2026): أمرٌ يغيّر الحالة لا يُنفَّذ بمنحٍ
        // مشروط — لا آلية موافقة عن بعد بعد، فيُرفض برمز `approval_required`
        // (المرجع: ApiUserCtx.requirePermission). الدخولُ أعلاه يبقى بالقراءة.
        final grantMode = await db.userGrantMode(userId, _permissions[type]!);
        if (grantMode == kGrantModeNone) {
          throw const _CommandFailure('permission_denied');
        }
        if (grantMode != PermissionCodes.grantAllow) {
          throw const _CommandFailure(_approvalRequired);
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
        final rawExpected = signed.expectedVersion;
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
      } on CashCustomerException {
        result = {'status': 'rejected', 'reason': 'validation_failed'};
      } on JournalMakerCheckerException catch (failure) {
        result = {'status': 'rejected', 'reason': failure.code};
      } on PurchaseReturnPeriodException {
        result = {'status': 'rejected', 'reason': 'period_closed'};
      } on NoCashSafeException {
        result = {
          'status': 'rejected',
          'reason': CommandRejectCodes.noCashSafe,
        };
      }
      await db.customStatement(
        'UPDATE remote_commands SET status = ?, result_json = ?, rejection_reason = ?, executed_at = ? WHERE command_id = ?',
        [
          result['status'],
          jsonEncode(result),
          result['reason'],
          _now().millisecondsSinceEpoch,
          id,
        ],
      );
      // The audit row commits or rolls back together with the result and
      // the effect (review I4); the signature and the desktop's registry
      // prove the user, so the row may carry it.
      final record = AdminCommandRecord(
        commandId: id,
        type: type,
        userGlobalId: userGlobalId,
        deviceId: signed.deviceId,
        fingerprint: fingerprint,
        executed: result['status'] == 'done',
        reason: result['reason'] as String?,
        issuedAt: signed.issuedAt,
        userVerified: true,
      );
      await _alerts.audit(record);
      freshRecord = record;
      return result;
    }).onError<Object>((error, _) {
      freshRecord = null; // a failed commit must not announce a success
      return _executionFailed(hint, error, fingerprint);
    });
    if (freshRecord?.executed == true) announceRemoteCommandExecuted();
    // The notification is best effort, after the commit.
    if (freshRecord != null) await _alerts.notify(freshRecord!);
    return outcome;
  }

  /// Final refusal of a command whose execution threw something unexpected.
  /// The transaction that threw is already rolled back (no partial effect, no
  /// ledger row, so the command id stays free for a new command); this writes
  /// the audit row in a transaction of its own, attributed to the verified
  /// user, and a diagnostic line with the error type and a masked, cut text.
  Future<Map<String, Object?>> _executionFailed(
    _Hint hint,
    Object error,
    String fingerprint,
  ) async {
    await DiagnosticLogger.log(
      'ADMIN-CMD',
      'command execution failed; refused as ${CommandRejectCodes.executionFailed} '
          'type=${hint.type} id=${hint.id} error=${DiagnosticText.of(error)}',
    );
    return _refuse(
      hint,
      CommandRejectCodes.executionFailed,
      fingerprint: fingerprint,
      userVerified: true,
    );
  }

  String _signedPayload(Map<dynamic, dynamic> envelope, String sig) =>
      _canonical({'envelope': envelope, 'sig': sig});

  /// Refuses a command before it runs: audit + notification always; the
  /// ledger row only when [persistPayload] (the signed bytes) is given, i.e.
  /// when the signature was valid, so a forged claim can never squat an id.
  Future<Map<String, Object?>> _refuse(
    _Hint hint,
    String reason, {
    String fingerprint = '',
    String? persistPayload,
    bool userVerified = false,
  }) async {
    final result = <String, Object?>{'status': 'rejected', 'reason': reason};
    // Ledger row and audit row are one atomic step. The envelope's own `uid`
    // is a claim until the signature and the registry prove it, so the user is
    // attributed only for rejections that came after both (review I4).
    final record = AdminCommandRecord(
      commandId: hint.id,
      type: hint.type,
      userGlobalId: hint.userGlobalId,
      deviceId: hint.deviceId,
      fingerprint: fingerprint,
      executed: false,
      reason: reason,
      issuedAt: hint.issuedAt,
      userVerified: userVerified,
    );
    await db.transaction(() async {
      if (persistPayload != null && hint.id.isNotEmpty) {
        await db.customStatement(
          'INSERT INTO remote_commands(command_id,type,user_global_id,status,payload_json,result_json,rejection_reason,executed_at) '
          'VALUES(?,?,?,?,?,?,?,?) ON CONFLICT(command_id) DO NOTHING',
          [
            hint.id,
            hint.type,
            hint.userGlobalId,
            'rejected',
            persistPayload,
            jsonEncode(result),
            reason,
            _now().millisecondsSinceEpoch,
          ],
        );
      }
      await _alerts.audit(record);
    });
    await _alerts.notify(record);
    return result;
  }

  Future<void> _purgeLedgerIfDue() async {
    final now = _now();
    final last = _lastPurge;
    if (last != null && now.difference(last) < const Duration(hours: 1)) return;
    _lastPurge = now;
    try {
      await AdminCommandRetention.purge(db, now);
    } on Exception {
      // Retention is housekeeping; it must never block a command.
    }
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
                // قرار المحاسب (البند 8): المعتمِد البعيد لا يملك درجاً، فلا
                // صرفَ نقديّاً عند الاعتماد — المبلغُ مستحقٌّ للعميل (ذمّة).
                refundMode: ReturnRefundMode.deferred,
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

/// Untrusted fields of a received envelope, read only to label audit rows
/// and notifications; never used to decide or execute anything.
class _Hint {
  _Hint(Object? envelope)
    : id = _text(envelope, 'id'),
      type = _text(envelope, 'type'),
      userGlobalId = _text(envelope, 'uid'),
      deviceId = _text(envelope, 'did'),
      issuedAt = envelope is Map && envelope['iat'] is int ? envelope['iat'] as int : null;

  final String id;
  final String type;
  final String userGlobalId;
  final String deviceId;
  final int? issuedAt;

  /// Longest text kept from an untrusted field (review N5).
  static const maxLength = 64;

  static final RegExp _unsafe = RegExp(
    r'[\u0000-\u001F\u007F-\u009F\u200B-\u200F\u2028-\u202E\u2066-\u2069\uFEFF]',
  );

  static String _text(Object? envelope, String key) {
    final v = envelope is Map ? envelope[key] : null;
    if (v is! String) return '';
    final clean = v.replaceAll(_unsafe, '');
    final runes = clean.runes;
    return runes.length <= maxLength
        ? clean
        : String.fromCharCodes(runes.take(maxLength));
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
