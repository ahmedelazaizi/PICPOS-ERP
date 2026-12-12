// ASM-1 (3): «بلا دور لا صلاحيات حتى مع إثبات».
//
// مستخدمٌ اصطناعي بلا دور (صفٌّ قديم): لكل عمليةٍ من عمليات الكتابة الممثِّلة،
// طلبٌ عبر بوّابة الصلاحية الإنتاجية مع إثبات موافقةٍ موقَّعٍ صحيح (الموافق مدير
// النظام، للمستخدم نفسه والجهاز نفسه) ⇒ رفض، والإثبات لا يُستهلك. وعبر المضيف:
// إن نجح الدخول فالمصروف بالإثبات مرفوض ولا صفّ.
@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/permission_grant_mode.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/api/approval_proof.dart';
import 'package:shelf/shelf.dart' as shelf;

import 'synthetic_company.dart';

void main() {
  late SyntheticCompany co;

  setUp(() async => co = await SyntheticCompany.build());
  tearDown(() async => co.close());

  const codes = [
    PermissionCodes.posExpense,
    PermissionCodes.accountingJournal,
    PermissionCodes.posDiscount,
    PermissionCodes.posShiftOpen,
    PermissionCodes.inventoryEdit,
    'sales_create',
  ];

  String proofFor(String code) => ApprovalProof.mint(
        permission: code,
        requesterId: co.noRole.id,
        approverId: co.admin.id,
        deviceId: SyntheticCompany.deviceId,
      )!;

  Future<bool> consumed(String proof) async =>
      await ApprovalProofStore.fingerprintOf(
              co.db, ApprovalProof.parse(proof)!.nonce) !=
          null;

  test('بلا دور: كل رمز مرفوض ولو بإثبات صحيح، ولا إثبات يُستهلك', () async {
    expect(await co.db.getUserPermissionCodes(co.noRole.id), isEmpty);
    var refused = 0;
    var consumedCount = 0;
    for (final code in codes) {
      expect(await co.db.userGrantMode(co.noRole.id, code), kGrantModeNone,
          reason: code);
      final proof = proofFor(code);
      final res = await ApiUserCtx.requirePermission(
          shelf.Request('POST', Uri.parse('http://lan.test/api/x'), headers: {
            'x-idempotency-key': 'asm3-$code',
            'x-approval-proof': proof,
          }, context: {
            ApiUserCtx.userIdKey: co.noRole.id,
            'lanDeviceId': SyntheticCompany.deviceId,
          }),
          co.db,
          code);
      expect(res?.statusCode, 403, reason: code);
      if (res?.statusCode == 403) refused++;
      if (await consumed(proof)) consumedCount++;
    }
    final used = await (co.db.select(co.db.activityLogs)
          ..where((l) => l.action.equals(ApprovalProofStore.useAction)))
        .get();
    asmReport('3|gate|codes=${codes.length}|refused_with_valid_proof=$refused'
        '|proofs_consumed=$consumedCount|approval_use_logs=${used.length}');
    expect(refused, codes.length);
    expect(consumedCount, 0);
    expect(used, isEmpty);
  });

  test('بلا دور عبر المضيف: لا تنفيذ ولو بإثبات، ولا صفّ', () async {
    final d = await co.signInOrNull(co.noRole);
    if (d == null) {
      asmReport('3|host|login=refused|expense=not_reachable|rows=0');
      return;
    }
    final proof = proofFor(PermissionCodes.posExpense);
    final r = await d.transport(
      'POST',
      '/api/expenses',
      {...d.headers(), 'x-idempotency-key': 'asm3-h', 'x-approval-proof': proof},
      jsonEncode({'amount': 40, 'category': 'asm1', 'globalId': 'asm3-norole'}),
    );
    final rows = await (co.db.select(co.db.safeTransactions)
          ..where((t) => t.globalId.equals('asm3-norole')))
        .get();
    asmReport('3|host|login=200|expense_with_proof=${r.status}'
        '|rows=${rows.length}|proof_consumed=${await consumed(proof)}');
    expect(r.status, 403, reason: '$r');
    expect(rows, isEmpty);
    expect(await consumed(proof), isFalse);
  });
}
