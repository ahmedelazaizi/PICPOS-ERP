// ASM-1 (2): «المنح المشروط الصريح (من مدير العميل) يُرفض بعبارة موافقة المدير
// ولا يُنفَّذ؛ وبإثباتٍ موقَّعٍ صحيح من مخوَّل يُنفَّذ مرة واحدة».
//
// على مضيف LAN حقيقي (موجِّه الإنتاج خلف وسيط المصادقة، عبر مقبس HTTP) في
// الشركة الاصطناعية، لعمليتين: مصروف نقدي (`pos_expense`، الموافق مدير
// النظام) وقيد يومية (`accounting_journal`، الموافق مدير النظام أيضاً).
@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';

import 'package:drift/drift.dart' show StringExpressionOperators;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/core/edition/license_claims.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/permission_grant_mode.dart';
import 'package:picpos_erp/services/api/approval_proof.dart';

import '../helpers/lan_host_harness.dart';
import 'synthetic_company.dart';

void main() {
  late SyntheticCompany co;

  setUp(() async => co = await SyntheticCompany.build());
  tearDown(() async => co.close());

  Future<ApiResp> send(LanDevice d, String path, Map<String, Object?> body,
          {String? proof, required String idem}) =>
      d.transport(
        'POST',
        path,
        {...d.headers(), 'x-idempotency-key': idem, 'x-approval-proof': ?proof},
        jsonEncode(body),
      );

  Future<String> grant(LanDevice requester, String code, SynthUser approver) async {
    final r = await requester.post('/api/approvals/grant', {
      'permission': code,
      'username': approver.username,
      'password': approver.password,
    });
    expect(r.status, 200, reason: '$r');
    return r.json['proof'] as String;
  }

  Future<int> usedProofs() async => (await (co.db.select(co.db.activityLogs)
            ..where((l) => l.action.equals(ApprovalProofStore.useAction)))
          .get())
      .length;

  Future<void> scenario({
    required String code,
    required SynthUser requester,
    required SynthUser approver,
    required String path,
    required Map<String, Object?> Function(String gid) body,
    required Future<int> Function() rows,
  }) async {
    expect(await co.db.userGrantMode(requester.id, code),
        PermissionCodes.grantConditional);
    final d = await co.signIn(requester);
    final before = await rows();

    final bare = await send(d, path, body('asm-$code-0'), idem: '$code-k0');
    expect([bare.status, bare.code], [403, 'approval_required'], reason: '$bare');
    expect(bare.json['error'], contains('manager approval required'));
    expect(await rows(), before, reason: 'بلا إثبات لا يُنفَّذ');

    final proof = await grant(d, code, approver);
    final ok = await send(d, path, body('asm-$code-1'), proof: proof, idem: '$code-k1');
    expect(ok.status, 200, reason: '$ok');
    expect(await rows(), before + 1, reason: 'بالإثبات يُنفَّذ مرة');

    final reuse =
        await send(d, path, body('asm-$code-2'), proof: proof, idem: '$code-k2');
    expect([reuse.status, reuse.code], [403, 'approval_already_used']);
    expect(await rows(), before + 1, reason: 'الإثبات لا يُعاد استعماله');

    asmReport('2|$code|requester=${requester.label}|approver=${approver.label}'
        '|bare=${bare.status} ${bare.code}|with_proof=${ok.status}'
        '|executed=${await rows() - before}|reuse=${reuse.status} ${reuse.code}');
  }

  test('مصروف نقدي بمنح مشروط: رفض بعبارة الموافقة، ثم تنفيذ واحد بالإثبات',
      () async {
    await scenario(
      code: PermissionCodes.posExpense,
      requester: co.condCashier,
      approver: co.admin,
      path: '/api/expenses',
      body: (gid) => {'amount': 40, 'category': 'asm1', 'globalId': gid},
      rows: () async => (await (co.db.select(co.db.safeTransactions)
                ..where((t) => t.globalId.like('asm-pos_expense-%')))
              .get())
          .length,
    );
    expect(await usedProofs(), 1);
  });

  test('قيد يومية بمنح مشروط: رفض بعبارة الموافقة، ثم تنفيذ واحد بالإثبات',
      () async {
    // القيد اليدوي في «الكاملة» فقط (LITE-1)؛ هنا يُختبر المنح المشروط لا الإصدار.
    EffectiveEdition.debugOverride = kEditionFull;
    addTearDown(() => EffectiveEdition.debugOverride = null);
    final accounts = await co.db.select(co.db.accounts).get();
    final leaves = accounts
        .where((a) => !accounts.any((child) => child.parentId == a.id))
        .toList();
    await scenario(
      code: PermissionCodes.accountingJournal,
      requester: co.condAccountant,
      // «محاسب» بالبذر الحالي لا يحمل الرمز، فالموافق مدير النظام (غير حرج).
      approver: co.admin,
      path: '/api/journals',
      body: (gid) => {
        'description': 'قيد اصطناعي',
        'globalId': gid,
        'lines': [
          {'accountId': leaves[0].id, 'debit': 10, 'credit': 0},
          {'accountId': leaves[1].id, 'debit': 0, 'credit': 10},
        ],
      },
      rows: () async => (await (co.db.select(co.db.journalEntries)
                ..where((j) => j.globalId.like('asm-accounting_journal-%')))
              .get())
          .length,
    );
    expect(await usedProofs(), 1);
  });
}
