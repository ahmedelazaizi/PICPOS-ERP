// FROZ-1: عمود «المتبقي» في قائمتي فواتير البيع والشراء وبطاقاتُهما وتقريرُ
// المبيعات = `getInvoiceOpenRemaining`: المرتجعُ النقديُّ لا يُطرح. الشاشاتُ
// والخدماتُ حقيقيّة فوق قاعدةٍ في الذاكرة، بلا صفوفِ مالٍ مزروعة.
import 'dart:async';

import 'package:drift/drift.dart' hide Column, isNull, isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/utils/time_display.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/purchases_picpos/screens/purchases_picpos_screen.dart';
import 'package:picpos_erp/presentation/sales_invoices_picpos/screens/sales_invoices_picpos_screen.dart';
import 'package:picpos_erp/presentation/screens/purchases/purchase_invoices_controller.dart';
import 'package:picpos_erp/presentation/screens/reports/sales_report_screen.dart';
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

/// أربعُ فواتيرَ بـ1000 رُدَّ من كلٍّ 400: المتبقي 0 (نقديّ)، 600 (آجل)،
/// 0 (مختلط: 300 من الذمّة و100 نقداً)، 1000 (نقديٌّ ثمّ ارتدّ الشيك).
class _Books {
  _Books(this.v, this.cases);
  final VoucherFlow v;
  final List<OpenBalanceCase> cases;
  AppDatabase get db => v.db;

  static const opens = [0.0, 600.0, 0.0, 1000.0];

  static Future<_Books> create({required bool supplier}) async {
    final db = AppDatabase.forTesting();
    final v = await VoucherFlow.create(db);
    final roleId = (await (db.select(db.users)
              ..where((u) => u.id.equals(v.f.userId)))
            .getSingle())
        .roleId!;
    for (final code in const [
      PermissionCodes.salesView,
      PermissionCodes.salesAmountsView,
      PermissionCodes.purchasesView,
      PermissionCodes.reportsSales,
    ]) {
      final perm = await (db.select(db.permissions)
            ..where((p) => p.code.equals(code))
            ..limit(1))
          .getSingle();
      await db.addPermissionToRole(roleId, perm.id);
    }
    final side = supplier ? 'مورد' : 'عميل';
    final cash = await v.invoiceFor(supplier, '$side نقدي');
    await v.pay(cash, 1000);
    await v.returnUnits(cash, 4);
    final credit = await v.invoiceFor(supplier, '$side آجل');
    await v.returnUnits(credit, 4);
    final mixed = await v.invoiceFor(supplier, '$side مختلط');
    await v.pay(mixed, 700);
    await v.returnUnits(mixed, 4);
    final bounced = await v.invoiceFor(supplier, '$side شيك');
    final paper = (await v.payByCheques(bounced, [1000])).single;
    await v.returnUnits(bounced, 4);
    await v.cheque(paper, 'bounced');
    return _Books(v, [cash, credit, mixed, bounced]);
  }
}

Future<void> _beat(WidgetTester tester, int count) async {
  for (var i = 0; i < count; i++) {
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)));
    await tester.pump(const Duration(milliseconds: 25));
  }
}

Future<T> _pumped<T>(WidgetTester tester, Future<T> Function() work) async {
  T? result;
  Object? failure;
  var done = false;
  await tester.runAsync(() async {
    unawaited(work()
        .then<void>((v) => result = v, onError: (Object e) => failure = e)
        .whenComplete(() => done = true));
  });
  for (var i = 0; i < 1500 && !done; i++) {
    await _beat(tester, 1);
  }
  expect(done, isTrue, reason: 'the database did not answer');
  if (failure != null) throw failure!;
  return result as T;
}

Future<ProviderContainer> _open(
    WidgetTester tester, _Books b, Widget screen) async {
  tester.view.physicalSize = const Size(1900, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final user = await _pumped(
      tester,
      () => (b.db.select(b.db.users)..where((u) => u.id.equals(b.v.f.userId)))
          .getSingle());
  final container = ProviderContainer(overrides: [
    databaseProvider.overrideWithValue(b.db),
    accountingServiceProvider
        .overrideWith((ref) => b.v.f.container.read(accountingServiceProvider)),
    authProvider.overrideWith(() => _SignedIn(user)),
    allBranchesProvider.overrideWith((ref) => Stream.value(const [])),
    allWarehousesProvider.overrideWith((ref) => Stream.value(const [])),
    allCostCentersProvider.overrideWith((ref) => Stream.value(const [])),
    branchScopeProvider
        .overrideWith((ref) async => const BranchScope.fullAccess()),
    activeBranchIdProvider.overrideWith((ref) async => null),
    userAccessibleBranchesProvider.overrideWith((ref) async => const []),
  ]);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      // خطُّ الاختبار أعرضُ من خطّ التطبيق: بلا تصغيرٍ تفيض حبّةُ الحالة.
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: const TextScaler.linear(0.5)),
        child: child!,
      ),
      home: Directionality(textDirection: TextDirection.rtl, child: screen),
    ),
  ));
  await _beat(tester, 60);
  return container;
}

Future<void> _close(
    WidgetTester tester, _Books b, ProviderContainer container) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 6));
  container.dispose();
  await _pumped(tester, () async {
    b.v.f.container.dispose();
    await b.db.close();
  });
}

void _expectRows() {
  expect(find.textContaining('متبقي -'), findsNothing);
  expect(find.text('متبقي 600.000'), findsOneWidget);
  expect(find.text('متبقي 1000.000'), findsOneWidget);
  expect(find.text('متبقي 0.000'), findsNWidgets(2));
}

Future<List<double>> _defined(_Books b) async => [
      for (final c in b.cases)
        await b.db.getInvoiceOpenRemaining(c.invoiceId, supplier: c.supplier),
    ];

void main() {
  final from = DateTime(2026, 1, 1);
  final to = DateTime.now().add(const Duration(days: 1));

  testWidgets('المشتريات: الصفُّ والبطاقةُ بالتصفية وبلاها = المفتوح',
      (tester) async {
    final b = await _pumped(tester, () => _Books.create(supplier: true));
    expect(await _pumped(tester, () => _defined(b)), _Books.opens);
    final summary = await _pumped(
        tester, () => b.db.getPurchaseInvoiceSummary(from: from, to: to));
    expect(summary.totalRemaining, 1600);

    final container = await _open(tester, b, const PurchasesPicposScreen());
    _expectRows();
    expect(container.read(purchaseInvoicesControllerProvider).totalRemaining,
        1600);
    container
        .read(purchaseInvoicesControllerProvider.notifier)
        .updateSearchQuery('مورد آجل');
    await _beat(tester, 30);
    expect(container.read(purchaseInvoicesControllerProvider).totalRemaining,
        600);
    await _close(tester, b, container);
  });

  for (final (pattern, clock) in [('h:mm tt', '12:05 ص'), ('HH:mm', '00:05')]) {
    testWidgets('تقرير المبيعات ($pattern): المتبقي المفتوح ووقتُ ويندوز',
        (tester) async {
      debugShortTimePattern = pattern;
      addTearDown(() => debugShortTimePattern = null);
      final b = await _pumped(tester, () => _Books.create(supplier: false));
      final now = DateTime.now();
      final at = DateTime(now.year, now.month, now.day, 0, 5);
      await _pumped(
          tester,
          () => b.db.update(b.db.salesInvoices).write(SalesInvoicesCompanion(
              invoiceDate: Value(at), createdAt: Value(at))));

      final container = await _open(tester, b, const SalesReportScreen());
      final day = '${at.year}-${at.month.toString().padLeft(2, '0')}-'
          '${at.day.toString().padLeft(2, '0')}';
      expect(find.text('$day $clock'), findsNWidgets(4));
      // عمودا الإجمالي 1000 فيهما، فالمتبقي 1000 خامسُها.
      expect(find.text('600.000'), findsOneWidget);
      expect(find.textContaining('-400.000'), findsNothing);
      await _close(tester, b, container);
    });
  }

  // آخرَ الملفّ: شاشةُ قائمة المبيعات تترك عملاً معلّقاً في منطقة الاختبار.
  testWidgets('المبيعات: الصفُّ والبطاقةُ بالتصفية وبلاها = المفتوح',
      (tester) async {
    final b = await _pumped(tester, () => _Books.create(supplier: false));
    expect(await _pumped(tester, () => _defined(b)), _Books.opens);
    final summary = await _pumped(
        tester, () => b.db.getSalesInvoiceSummary(from: from, to: to));
    expect(summary.totalRemaining, 1600);

    final container =
        await _open(tester, b, const SalesInvoicesPicposScreen());
    _expectRows();
    expect(
        container.read(salesInvoicesControllerProvider).totalRemaining, 1600);
    container
        .read(salesInvoicesControllerProvider.notifier)
        .updateSearchQuery('عميل آجل');
    await _beat(tester, 30);
    expect(
        container.read(salesInvoicesControllerProvider).totalRemaining, 600);
    await _close(tester, b, container);
  });
}
