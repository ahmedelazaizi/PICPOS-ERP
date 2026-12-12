// ASM-1 (1): «لا دور افتراضي يحمل منحاً مشروطاً».
//
// على الشركة الاصطناعية: لكل قالبٍ من القوالب الـ11 ولكل دورٍ تنشئه البذور
// وإقلاع الخادم، يُعدّ (أ) صفوف `role_permissions` بنمط `conditional`، و(ب) ما
// يراه `PermissionCodes.isConditionalIn` في قائمة أكواد مستخدمٍ يحمل الدور.
// والضابط الإيجابي: الدور المخصّص الذي وُضع فيه رمزٌ مشروط صراحةً يُكشف.
@Timeout(Duration(minutes: 5))
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';

import 'synthetic_company.dart';

void main() {
  late SyntheticCompany co;

  setUp(() async => co = await SyntheticCompany.build());
  tearDown(() async => co.close());

  Future<int> conditionalRows(int roleId) async => (await co.db
          .getRolePermissionModes(roleId))
      .values
      .where((m) => m == PermissionCodes.grantConditional)
      .length;

  Future<(int, int)> userCounts(SynthUser u) async {
    final codes = await co.db.getUserPermissionCodes(u.id);
    final plain = codes
        .where((c) => !c.startsWith(PermissionCodes.conditionalPrefix))
        .toList();
    final cond =
        plain.where((c) => PermissionCodes.isConditionalIn(codes, c)).length;
    return (plain.length, cond);
  }

  test('القوالب الـ11 وكل دور مبذور: صفر منح مشروط', () async {
    final templates = SyntheticCompany.templateRoles;
    expect(templates, hasLength(11));
    expect(co.seededRoles.keys, containsAll(templates),
        reason: 'كل قالب يُنشأ في البذور أو إقلاع الخادم');

    var totalCodes = 0;
    var totalCond = 0;
    for (final e in co.seededRoles.entries) {
      final rows = await conditionalRows(e.value);
      final (codes, cond) = await userCounts(co.byRole[e.key]!);
      totalCodes += codes;
      totalCond += rows + cond;
      final kind = templates.contains(e.key) ? 'قالب' : 'دور مبذور آخر';
      asmReport('1|$kind|${e.key}|codes=$codes|conditional_rows=$rows'
          '|isConditionalIn=$cond');
      expect(rows, 0, reason: '${e.key}: صفوف مشروطة');
      expect(cond, 0, reason: '${e.key}: isConditionalIn');
      expect(codes, greaterThan(0), reason: '${e.key}: الدور يحمل منحاً');
    }

    final allCond = await (co.db.select(co.db.rolePermissions)
          ..where((rp) => rp.grantMode.equals(PermissionCodes.grantConditional)))
        .get();
    final seededIds = co.seededRoles.values.toSet();
    final condOnSeeded =
        allCond.where((rp) => seededIds.contains(rp.roleId)).length;
    asmReport('1|summary|templates=${templates.length}'
        '|seeded_roles=${co.seededRoles.length}|codes=$totalCodes'
        '|conditional_on_seeded=$condOnSeeded|conditional_total=$totalCond');
    expect(condOnSeeded, 0);
    expect(totalCond, 0);
  });

  test('المنح الفردي الكامل والمنع لا يُنشئان مشروطاً؛ والمشروط الصريح يُكشف',
      () async {
    for (final u in [co.fullGrant, co.denyGrant]) {
      final (codes, cond) = await userCounts(u);
      asmReport('1|individual|${u.label}|codes=$codes|isConditionalIn=$cond');
      expect(cond, 0, reason: u.label);
    }
    final full = await co.db.getUserPermissionCodes(co.fullGrant.id);
    expect(full, contains(PermissionCodes.posExpense));
    final denied = await co.db.getUserPermissionCodes(co.denyGrant.id);
    expect(denied, isNot(contains('sales_create')));

    // الضابط الإيجابي: الكاشف يرى المشروط حين يضعه مدير العميل صراحةً.
    for (final (u, code) in [
      (co.condCashier, PermissionCodes.posExpense),
      (co.condAccountant, PermissionCodes.accountingJournal),
    ]) {
      final codes = await co.db.getUserPermissionCodes(u.id);
      final (n, cond) = await userCounts(u);
      asmReport('1|explicit|${u.label}|codes=$n|isConditionalIn=$cond');
      expect(cond, 1, reason: u.label);
      expect(PermissionCodes.isConditionalIn(codes, code), isTrue);
    }
  });
}
