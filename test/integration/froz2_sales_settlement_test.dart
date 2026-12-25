// FROZ-2: شرائحُ قائمة المبيعات وبطاقاتُها من المتبقي المفتوح، بمدى تاريخٍ
// وبلاه. المتحكّمُ الحقيقيُّ فوق قاعدةٍ في الذاكرة بلا ودجت.
import 'package:flutter/material.dart' show DateTimeRange;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/screens/sales_invoices_controller.dart';

import '../integration_pg/_support/ar1_open_balance_scenarios.dart';
import '../integration_pg/_support/pay1_voucher_flow.dart';

class _SignedIn extends AuthNotifier {
  _SignedIn(this.user);
  final User user;
  @override
  AuthState build() => AuthState(
      isAuthenticated: true, userWithRole: UserWithRole(user: user));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('مدفوع/جزئي/غير مدفوع: الصفوفُ والبطاقاتُ والعدّادات', () async {
    final db = AppDatabase.forTesting();
    final v = await VoucherFlow.create(db);
    final user = await (db.select(db.users)
          ..where((u) => u.id.equals(v.f.userId)))
        .getSingle();
    for (final code in const [
      PermissionCodes.salesView,
      PermissionCodes.salesAmountsView,
    ]) {
      final perm = await (db.select(db.permissions)
            ..where((p) => p.code.equals(code))
            ..limit(1))
          .getSingle();
      await db.addPermissionToRole(user.roleId!, perm.id);
    }
    // مسدَّدةٌ بسندٍ ثمّ مرتجعٌ نقديّ (المفتوح 0)، ومسدَّدٌ بعضُها (900)، وآجلةٌ
    // رُدَّ منها 400 على الحساب ولم يُدفع منها شيء (600).
    final settled = await v.f.sell('عميل مسدد');
    await v.pay(settled, 1000);
    await v.returnUnits(settled, 4);
    final part = await v.f.sell('عميل جزئي');
    await v.pay(part, 100);
    final unpaid = await v.f.sell('عميل آجل');
    await v.returnUnits(unpaid, 4);
    final List<OpenBalanceCase> cases = [settled, part, unpaid];

    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      accountingServiceProvider
          .overrideWith((ref) => v.f.container.read(accountingServiceProvider)),
      authProvider.overrideWith(() => _SignedIn(user)),
      allBranchesProvider.overrideWith((ref) => Stream.value(const [])),
      allWarehousesProvider.overrideWith((ref) => Stream.value(const [])),
      allCostCentersProvider.overrideWith((ref) => Stream.value(const [])),
      branchScopeProvider
          .overrideWith((ref) async => const BranchScope.fullAccess()),
      activeBranchIdProvider.overrideWith((ref) async => null),
      userAccessibleBranchesProvider.overrideWith((ref) async => const []),
    ]);
    final sub = container.listen(salesInvoicesControllerProvider, (_, _) {});
    addTearDown(() async {
      sub.close();
      container.dispose();
      v.f.container.dispose();
      await db.close();
    });
    Future<void> settle() =>
        Future<void>.delayed(const Duration(milliseconds: 700));
    final controller = container.read(salesInvoicesControllerProvider.notifier);
    SalesInvoicesScreenState state() =>
        container.read(salesInvoicesControllerProvider);
    await Future<void>.delayed(const Duration(seconds: 2));

    const keys = ['paid', 'partial', 'unpaid'];
    const remaining = [0.0, 900.0, 600.0];
    const returns = [400.0, 0.0, 400.0];
    final range = DateTimeRange(
        start: DateTime(2026, 1, 1),
        end: DateTime.now().add(const Duration(days: 1)));
    for (final ranged in [false, true]) {
      controller.updateDateRange(ranged ? range : null);
      for (var i = 0; i < 3; i++) {
        // بلا انتظارٍ بينهما: نتيجةُ «الكلّ» المتأخرةُ لا تكتب فوق الشريحة.
        controller.clearStatusFilters();
        controller.toggleStatusFilter(keys[i], true);
        await settle();
        final at = '${keys[i]} ranged=$ranged';
        expect([for (final r in state().filteredInvoices) r.id],
            [cases[i].invoiceId],
            reason: at);
        expect(state().totalRemaining, remaining[i], reason: at);
        expect(state().totalAmount, 1000, reason: at);
        expect(state().totalReturns, returns[i], reason: at);
        expect(state().invoiceCount, 1, reason: at);
        if (ranged) {
          expect(state().statusCounts, {'paid': 1, 'partial': 1, 'unpaid': 1},
              reason: at);
        }
      }
    }
  });
}
