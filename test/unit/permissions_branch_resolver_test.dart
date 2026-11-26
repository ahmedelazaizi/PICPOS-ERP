// P3-ب1 (schema 201 §3-أ.3): المحلِّل النقي للصلاحية الفعلية لكل فرع.
// دالة نقية بلا Drift: كل اختبار هنا بلا قاعدة بيانات.

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/permissions/permissions_branch_resolver.dart';
import 'package:picpos_erp/core/permissions/permissions_effective_report.dart';

// من criticalFinancialOps
const _crit = PermissionCodes.voidPaidInvoice;

BranchGrant allow(String code, int branch, {int user = 7, bool deleted = false}) =>
    BranchGrant(
        userId: user,
        branchId: branch,
        code: code,
        effect: 'allow',
        deleted: deleted);

BranchGrant deny(String code, int branch, {int user = 7, bool deleted = false}) =>
    BranchGrant(
        userId: user,
        branchId: branch,
        code: code,
        effect: 'deny',
        deleted: deleted);

Set<String> eff({
  PermissionGroup user = const PermissionGroup(codes: {'a', 'b'}),
  PermissionGroup? branchGroup,
  List<BranchGrant> grants = const [],
  int? branch,
  List<String> all = const [],
}) =>
    PermissionsBranchResolver.effectiveCodes(
        userId: 7,
        userGroup: user,
        branchGroup: branchGroup,
        grants: grants,
        branchId: branch,
        allCodes: all);

bool has(
  String code, {
  PermissionGroup user = const PermissionGroup(codes: {'a', 'b'}),
  PermissionGroup? branchGroup,
  List<BranchGrant> grants = const [],
  int? branch,
}) =>
    PermissionsBranchResolver.isGranted(
        userId: 7,
        code: code,
        userGroup: user,
        branchGroup: branchGroup,
        grants: grants,
        branchId: branch);

void main() {
  test('001 بلا صفوف ولا مجموعة فرع: النتيجة هي المجموعة العامة نفسها', () {
    expect(eff(branch: 1), {'a', 'b'});
    expect(eff(), {'a', 'b'});
    expect(has('a', branch: 1), isTrue);
    expect(has('z', branch: 1), isFalse);
  });

  test('002 deny يغلب allow على الكود نفسه في الفرع نفسه', () {
    final g = [allow('x', 1), deny('x', 1)];
    expect(eff(grants: g, branch: 1), isNot(contains('x')));
    expect(has('x', grants: g, branch: 1), isFalse);
  });

  test('003 deny في الفرع يغلب allow على كل الفروع (0) والعكس', () {
    expect(has('x', grants: [allow('x', 0), deny('x', 1)], branch: 1), isFalse);
    expect(has('x', grants: [deny('x', 0), allow('x', 1)], branch: 1), isFalse);
  });

  test('004 deny يطرح كوداً تمنحه المجموعة', () {
    final g = [deny('a', 1)];
    expect(eff(grants: g, branch: 1), {'b'});
    expect(has('a', grants: g, branch: 1), isFalse);
  });

  test('005 allow في فرع لا يسري في فرع آخر', () {
    final g = [allow('x', 1)];
    expect(has('x', grants: g, branch: 1), isTrue);
    expect(has('x', grants: g, branch: 2), isFalse);
    expect(eff(grants: g, branch: 2), {'a', 'b'});
  });

  test('006 deny في فرع لا يسري في فرع آخر', () {
    final g = [deny('a', 1)];
    expect(has('a', grants: g, branch: 1), isFalse);
    expect(has('a', grants: g, branch: 2), isTrue);
  });

  test('007 branch_id=0 يسري في كل الفروع (allow وdeny)', () {
    final g = [allow('x', 0), deny('a', 0)];
    for (final b in [1, 2, 99]) {
      expect(has('x', grants: g, branch: b), isTrue, reason: 'فرع $b');
      expect(has('a', grants: g, branch: b), isFalse, reason: 'فرع $b');
    }
  });

  test('008 طلب بلا فرع: المجموعة العامة + صفوف 0 فقط', () {
    final g = [allow('x', 0), allow('y', 1), deny('a', 1), deny('b', 0)];
    expect(eff(grants: g, branch: null), {'a', 'x'});
    expect(has('y', grants: g, branch: null), isFalse);
    expect(has('a', grants: g, branch: null), isTrue);
    expect(has('b', grants: g, branch: null), isFalse);
  });

  test('009 مجموعة الفرع تختلف عن العامة وتحل محلها في ذلك الفرع فقط', () {
    const branchGroup = PermissionGroup(codes: {'c'});
    expect(eff(branchGroup: branchGroup, branch: 1), {'c'});
    expect(has('a', branchGroup: branchGroup, branch: 1), isFalse);
    expect(has('c', branchGroup: branchGroup, branch: 1), isTrue);
    // بلا فرع تبقى العامة.
    expect(eff(branchGroup: branchGroup, branch: null), {'a', 'b'});
  });

  test('010 منح فردي فوق مجموعة الفرع', () {
    const branchGroup = PermissionGroup(codes: {'c'});
    final g = [allow('a', 1), deny('c', 1)];
    expect(eff(branchGroup: branchGroup, grants: g, branch: 1), {'a'});
  });

  test('011 الصف المحذوف (deleted_at) لا يُحتسب لا منحاً ولا منعاً', () {
    final g = [allow('x', 1, deleted: true), deny('a', 1, deleted: true)];
    expect(eff(grants: g, branch: 1), {'a', 'b'});
    expect(has('x', grants: g, branch: 1), isFalse);
    expect(has('a', grants: g, branch: 1), isTrue);
  });

  test('012 صفوف مستخدم آخر لا تُحتسب', () {
    final g = [allow('x', 1, user: 8), deny('a', 0, user: 9)];
    expect(eff(grants: g, branch: 1), {'a', 'b'});
  });

  test('013 أثر غير allow/deny يُتجاهل', () {
    const weird =
        BranchGrant(userId: 7, branchId: 1, code: 'a', effect: 'maybe');
    expect(eff(grants: [weird], branch: 1), {'a', 'b'});
  });

  test('014 مدير النظام: كل غير الحرج، والحرج بصف صريح فقط', () {
    const admin = PermissionGroup(codes: {'a'}, isSystemAdmin: true);
    final all = ['a', 'b', 'c', _crit];
    final codes = eff(user: admin, all: all, branch: 1);
    expect(codes, containsAll({'a', 'b', 'c', kSystemAdminMarker}));
    expect(codes, isNot(contains(_crit)));
    expect(has('anything', user: admin, branch: 1), isTrue);
    expect(has(_crit, user: admin, branch: 1), isFalse);
    // الحرج يبقى بصف صريح حتى لمدير النظام (إسناد في المجموعة).
    const adminWithCrit =
        PermissionGroup(codes: {_crit}, isSystemAdmin: true);
    expect(has(_crit, user: adminWithCrit, branch: 1), isTrue);
    expect(eff(user: adminWithCrit, all: all), contains(_crit));
  });

  test('015 deny يغلب مدير النظام أيضاً', () {
    const admin = PermissionGroup(codes: {}, isSystemAdmin: true);
    expect(has('b', user: admin, grants: [deny('b', 1)], branch: 1), isFalse);
    expect(has('b', user: admin, grants: [deny('b', 1)], branch: 2), isTrue);
  });

  test('016 مدير النظام: العمليات الحرجة بـallow فردي صريح تُمنح', () {
    const admin = PermissionGroup(codes: {}, isSystemAdmin: true);
    expect(has(_crit, user: admin, grants: [allow(_crit, 1)], branch: 1), isTrue);
    expect(has(_crit, user: admin, grants: [allow(_crit, 1)], branch: 2), isFalse);
  });

  test('017 المجموعة الفعلية: الفرع يختار مجموعة الفرع وإلا العامة', () {
    const u = PermissionGroup(codes: {'a'});
    const b = PermissionGroup(codes: {'b'});
    expect(identical(PermissionsBranchResolver.effectiveGroup(
        userGroup: u, branchGroup: b, branchId: 1), b), isTrue);
    expect(identical(PermissionsBranchResolver.effectiveGroup(
        userGroup: u, branchGroup: b, branchId: null), u), isTrue);
    expect(identical(PermissionsBranchResolver.effectiveGroup(
        userGroup: u, branchId: 1), u), isTrue);
  });

  test('018 property: بلا صفوف ولا مجموعة فرع = المجموعة القديمة بالضبط '
      '(عشرات التركيبات)', () {
    // نموذج «الدالة القديمة» مكتوب هنا مستقلاً عن المحلِّل.
    Set<String> legacy(PermissionGroup g, List<String> all) {
      if (!g.isSystemAdmin) return {...g.codes};
      return {
        kSystemAdminMarker,
        ...all.where((c) => !PermissionCodes.criticalFinancialOps.contains(c) ||
            g.codes.contains(c)),
      };
    }

    bool legacyHas(PermissionGroup g, String c) {
      if (g.isSystemAdmin && !PermissionCodes.criticalFinancialOps.contains(c)) {
        return true;
      }
      return g.codes.contains(c);
    }

    final universe = ['p1', 'p2', 'p3', 'p4', _crit, PermissionCodes.deletePostedJournal];
    var n = 0;
    for (final admin in [false, true]) {
      for (var mask = 0; mask < (1 << universe.length); mask += 3) {
        final codes = {
          for (var i = 0; i < universe.length; i++)
            if (mask & (1 << i) != 0) universe[i],
        };
        final g = PermissionGroup(codes: codes, isSystemAdmin: admin);
        for (final b in [null, 1, 5]) {
          n++;
          expect(
              PermissionsBranchResolver.effectiveCodes(
                  userId: 7, userGroup: g, branchId: b, allCodes: universe),
              legacy(g, universe),
              reason: 'admin=$admin mask=$mask branch=$b');
          for (final c in [...universe, 'unknown']) {
            expect(
                PermissionsBranchResolver.isGranted(
                    userId: 7, code: c, userGroup: g, branchId: b),
                legacyHas(g, c),
                reason: 'admin=$admin mask=$mask branch=$b code=$c');
          }
        }
      }
    }
    expect(n, greaterThan(40));
  });

  test('019 property: isGranted متسق مع effectiveCodes لكل تركيبة', () {
    final universe = ['a', 'b', 'c', 'd'];
    final groups = [
      const PermissionGroup(codes: {'a', 'b'}),
      const PermissionGroup(codes: {'c'}, isSystemAdmin: true),
    ];
    final grantSets = <List<BranchGrant>>[
      [],
      [allow('d', 1)],
      [deny('a', 0)],
      [allow('d', 0), deny('d', 1)],
      [deny('c', 1), allow('c', 1)],
      [allow('a', 2), deny('b', 1)],
    ];
    for (final g in groups) {
      for (final bg in [null, const PermissionGroup(codes: {'d'})]) {
        for (final gr in grantSets) {
          for (final b in [null, 1, 2]) {
            final set = PermissionsBranchResolver.effectiveCodes(
                userId: 7, userGroup: g, branchGroup: bg, grants: gr,
                branchId: b, allCodes: universe);
            for (final c in universe) {
              expect(
                  PermissionsBranchResolver.isGranted(
                      userId: 7, code: c, userGroup: g, branchGroup: bg,
                      grants: gr, branchId: b),
                  set.contains(c),
                  reason: 'g=${g.codes} bg=${bg?.codes} gr=${gr.length} b=$b c=$c');
            }
          }
        }
      }
    }
  });

  group('تقرير الصلاحية الفعلية (بند 10)', () {
    EffectivePermissionEntry? entry(List<EffectivePermissionEntry> l, String c) =>
        l.where((e) => e.code == c).firstOrNull;

    test('020 سبب كل كود: مجموعة عامة / مجموعة فرع / allow / deny', () {
      const user = PermissionGroup(codes: {'a', 'b'});
      const branch = PermissionGroup(codes: {'c', 'd'});
      final report = EffectivePermissionReport.build(
          userId: 7,
          userGroup: user,
          branchGroup: branch,
          grants: [allow('x', 1), deny('d', 1), allow('c', 1)],
          branchId: 1);
      expect(entry(report, 'c')!.source, PermissionSource.branchGroup);
      expect(entry(report, 'c')!.granted, isTrue);
      expect(entry(report, 'x')!.source, PermissionSource.individualAllow);
      expect(entry(report, 'd')!.granted, isFalse);
      expect(entry(report, 'd')!.source, PermissionSource.individualDeny);
      expect(entry(report, 'a'), isNull, reason: 'مجموعة الفرع تحل محل العامة');
    });

    test('021 المجموعة العامة بلا فرع مجموعة، ومدير النظام systemAdmin', () {
      const admin = PermissionGroup(codes: {_crit}, isSystemAdmin: true);
      final report = EffectivePermissionReport.build(
          userId: 7,
          userGroup: admin,
          grants: [deny('b', 0)],
          branchId: 1,
          allCodes: ['a', 'b', _crit]);
      expect(entry(report, 'a')!.source, PermissionSource.systemAdmin);
      expect(entry(report, 'b')!.granted, isFalse);
      expect(entry(report, _crit)!.source, PermissionSource.userGroup);
      final plain = EffectivePermissionReport.build(
          userId: 7, userGroup: const PermissionGroup(codes: {'a'}), branchId: 1);
      expect(entry(plain, 'a')!.source, PermissionSource.userGroup);
    });

    test('022 المدخلات متسقة مع المحلِّل: المنح = effectiveCodes', () {
      final grants = [allow('x', 0), deny('a', 1)];
      const user = PermissionGroup(codes: {'a', 'b'});
      final report = EffectivePermissionReport.build(
          userId: 7, userGroup: user, grants: grants, branchId: 1);
      final granted = {for (final e in report) if (e.granted) e.code};
      expect(granted,
          PermissionsBranchResolver.effectiveCodes(
              userId: 7, userGroup: user, grants: grants, branchId: 1));
    });
  });
}
