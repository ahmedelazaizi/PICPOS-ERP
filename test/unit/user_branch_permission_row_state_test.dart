// P3-ب2: منطق عرض الكود (من المجموعة / مسموح فردياً / ممنوع فردياً / غير
// ممنوح) والبحث/الفئة ونسخ المنح بين الفروع. نقي بلا واجهة ولا قاعدة.

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/models/user_branch_permissions.dart';
import 'package:picpos_erp/domain/repositories/user_branch_permissions_repository.dart';
import 'package:picpos_erp/presentation/user_branch_permissions/widgets/permission_code_list.dart';

import '../helpers/fake_user_branch_permissions_repo.dart';

UserBranchGrant g(int branch, String code, String effect, {int id = 1}) =>
    UserBranchGrant(id: id, branchId: branch, code: code, effect: effect);

EffectiveEntry e(String code, EffectiveSource s, {bool granted = true}) =>
    EffectiveEntry(code: code, granted: granted, source: s);

void main() {
  group('resolvePermissionRow', () {
    test('001 من المجموعة: ممنوح بالتقرير ولا صف فردي', () {
      final v = resolvePermissionRow(
        code: 'a',
        branchId: 1,
        grants: const [],
        report: [e('a', EffectiveSource.userGroup)],
      );
      expect(v.state, PermissionRowState.fromGroup);
      expect(v.grant, isNull);
    });

    test('002 مجموعة الفرع ومدير النظام أيضاً «من المجموعة»', () {
      for (final s in [EffectiveSource.branchGroup, EffectiveSource.systemAdmin]) {
        expect(
          resolvePermissionRow(
                  code: 'a',
                  branchId: 1,
                  grants: const [],
                  report: [e('a', s)])
              .state,
          PermissionRowState.fromGroup,
        );
      }
    });

    test('003 غير ممنوح: لا تقرير ولا صف', () {
      expect(
        resolvePermissionRow(code: 'a', branchId: 1, grants: const []).state,
        PermissionRowState.notGranted,
      );
    });

    test('004 مسموح فردياً: صف allow في الفرع', () {
      final v = resolvePermissionRow(
        code: 'a',
        branchId: 1,
        grants: [g(1, 'a', 'allow')],
        report: [e('a', EffectiveSource.individualAllow)],
      );
      expect(v.state, PermissionRowState.individualAllow);
      expect(v.fromAllBranches, isFalse);
    });

    test('005 ممنوع فردياً: صف deny حتى لو منحته المجموعة', () {
      final v = resolvePermissionRow(
        code: 'a',
        branchId: 1,
        grants: [g(1, 'a', 'deny')],
        report: [e('a', EffectiveSource.individualDeny, granted: false)],
      );
      expect(v.state, PermissionRowState.individualDeny);
      expect(v.denyOverridesAllow, isFalse);
    });

    test('006 المنع يغلب المنح: allow في الفرع + deny في كل الفروع', () {
      final v = resolvePermissionRow(
        code: 'a',
        branchId: 1,
        grants: [g(1, 'a', 'allow'), g(0, 'a', 'deny', id: 2)],
      );
      expect(v.state, PermissionRowState.individualDeny);
      expect(v.denyOverridesAllow, isTrue);
      expect(v.fromAllBranches, isTrue);
    });

    test('007 allow في كل الفروع يسري على الفرع ويُوسم بمصدره', () {
      final v = resolvePermissionRow(
          code: 'a', branchId: 2, grants: [g(0, 'a', 'allow')]);
      expect(v.state, PermissionRowState.individualAllow);
      expect(v.fromAllBranches, isTrue);
    });

    test('008 صف فرع آخر لا يؤثر، وعرض «كل الفروع» (0) لصفوفه وحدها', () {
      expect(
        resolvePermissionRow(
                code: 'a', branchId: 1, grants: [g(2, 'a', 'deny')])
            .state,
        PermissionRowState.notGranted,
      );
      final all = resolvePermissionRow(
          code: 'a', branchId: 0, grants: [g(0, 'a', 'deny'), g(1, 'a', 'allow')]);
      expect(all.state, PermissionRowState.individualDeny);
      expect(all.fromAllBranches, isFalse);
    });

    test('009 محجوب بالتقرير بلا صف (granted=false) ليس «من المجموعة»', () {
      expect(
        resolvePermissionRow(
                code: 'a',
                branchId: 1,
                grants: const [],
                report: [e('a', EffectiveSource.userGroup, granted: false)])
            .state,
        PermissionRowState.notGranted,
      );
    });
  });

  group('catalog filter', () {
    const all = [
      PermissionCatalogEntry('pos_access', 'الوصول للبيع السريع', 'pos'),
      PermissionCatalogEntry('sales_delete', 'حذف فاتورة', 'sales'),
      PermissionCatalogEntry('sales_view', 'عرض الفواتير', 'sales'),
    ];

    test('010 بحث بالاسم أو الكود وفئة', () {
      expect(filterPermissionCatalog(all).length, 3);
      expect(filterPermissionCatalog(all, query: 'POS').single.code, 'pos_access');
      expect(filterPermissionCatalog(all, query: 'حذف').single.code, 'sales_delete');
      expect(filterPermissionCatalog(all, category: 'sales').length, 2);
      expect(
          filterPermissionCatalog(all, category: 'sales', query: 'view')
              .single
              .code,
          'sales_view');
      expect(filterPermissionCatalog(all, query: 'zzz'), isEmpty);
    });

    test('011 الفهرس الحقيقي كبير ومرتَّب وكل سطر بكود واسم وفئة', () {
      final cat = buildPermissionCatalog();
      expect(cat.length, greaterThan(250));
      expect(cat.map((c) => c.code).toSet().length, cat.length,
          reason: 'بلا تكرار');
      expect(cat.any((c) => c.code == 'user_permissions_manage'), isTrue);
    });
  });

  group('copyBranchGrants', () {
    UserBranchPermissionsSnapshot snap(FakeUbpRepo r) =>
        UserBranchPermissionsSnapshot(
            userId: 7, grants: r.grants, access: r.access);

    test('012 ينسخ بنفس الأثر ويتخطى المتطابق ويُبلغ عن الفشل', () async {
      final repo = FakeUbpRepo(
        grants: [
          g(1, 'a', 'allow', id: 1),
          g(1, 'b', 'deny', id: 2),
          g(1, 'c', 'allow', id: 3),
          g(2, 'c', 'allow', id: 4), // متطابق في الهدف
          g(1, 'bad', 'allow', id: 5),
        ],
        access: const [
          UserBranchAccessEntry(branchId: 1),
          UserBranchAccessEntry(branchId: 2)
        ],
      );
      final s = snap(repo);
      final failing = _FailOn(repo, 'bad');
      final report = await copyBranchGrants(failing,
          snapshot: s, fromBranchId: 1, toBranchId: 2, reason: 'نقل');
      expect(report.copied, ['a', 'b']);
      expect(report.unchanged, ['c']);
      expect(report.failed.keys, ['bad']);
      expect(report.hasFailures, isTrue);
      expect(report.total, 4);
      expect(repo.calls, ['set:2:a:allow:نقل', 'set:2:b:deny:نقل']);
    });

    test('013 نسخ فرع بلا منح ⇒ تقرير فارغ بلا استدعاء', () async {
      final repo = FakeUbpRepo(
          grants: const [], access: const [UserBranchAccessEntry(branchId: 1)]);
      final report = await copyBranchGrants(repo,
          snapshot: snap(repo), fromBranchId: 1, toBranchId: 2, reason: 'x');
      expect(report.total, 0);
      expect(repo.calls, isEmpty);
    });
  });
}

class _FailOn implements IUserBranchPermissionsRepository {
  _FailOn(this.inner, this.code);
  final FakeUbpRepo inner;
  final String code;

  @override
  Future<void> setGrant({
    required int userId,
    required int branchId,
    required String code,
    required String effect,
    required String reason,
  }) {
    if (code == this.code) {
      throw const UserPermissionsFailure('مرفوض من الخادم');
    }
    return inner.setGrant(
        userId: userId,
        branchId: branchId,
        code: code,
        effect: effect,
        reason: reason);
  }

  @override
  Future<UserBranchPermissionsSnapshot> load(int userId) => inner.load(userId);
  @override
  Future<List<EffectiveEntry>> effective(int userId, int branchId) =>
      inner.effective(userId, branchId);
  @override
  Future<void> revokeGrant(
          {required int userId,
          required int branchId,
          required String code,
          required String effect,
          required String reason}) =>
      inner.revokeGrant(
          userId: userId,
          branchId: branchId,
          code: code,
          effect: effect,
          reason: reason);
  @override
  Future<void> setBranchRole(
          {required int userId,
          required int branchId,
          required int? roleId,
          required String reason}) =>
      inner.setBranchRole(
          userId: userId, branchId: branchId, roleId: roleId, reason: reason);
}
