// DEL-1: «حذف المحددة» في شاشة المشتريات يمرّر هويّة المستخدم إلى بوّابة
// إلغاء الفاتورة المدفوعة، ولا يعلن نجاحاً وقد رُفض شيء. الشاشةُ والمزوّدات
// والمستودع الحقيقيّة فوق قاعدةٍ في الذاكرة.
import 'dart:async';

import 'package:drift/drift.dart' hide Column, isNull, isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/purchases_picpos/screens/purchases_picpos_screen.dart';
import 'package:picpos_erp/presentation/screens/purchases/purchase_invoices_controller.dart';
import 'package:picpos_erp/services/api/api_purchase_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:shelf/shelf.dart' as shelf;

import '../integration_pg/_support/ar1_open_balance_scenarios.dart';
import '../integration_pg/_support/pay1_voucher_flow.dart';

class _SignedIn extends AuthNotifier {
  _SignedIn(this.user);
  final User user;
  @override
  AuthState build() => AuthState(
      isAuthenticated: true, userWithRole: UserWithRole(user: user));
}

/// A 1000 purchase settled by a payment voucher and an unpaid 300 one, both
/// from the same supplier.
class _Books {
  _Books(this.v, this.paid, this.unpaid, this.safeAfterVoucher);
  final VoucherFlow v;
  final OpenBalanceCase paid;
  final int unpaid;
  final double safeAfterVoucher;
  AppDatabase get db => v.db;

  static Future<_Books> create({required bool mayVoidPaid}) async {
    final db = AppDatabase.forTesting();
    final v = await VoucherFlow.create(db);
    if (mayVoidPaid) await _grant(v, PermissionCodes.voidPaidInvoice);
    final paid = await v.buy('مورد الشمال');
    final unpaid =
        await v.buy('مورد الشمال', units: 3, supplierId: paid.partyId);
    await v.pay(paid, 1000);
    final safe = (await db.getSafeById(v.f.safeId))!.balance;
    return _Books(v, paid, unpaid.invoiceId, safe);
  }

  static Future<void> _grant(VoucherFlow v, String code) async {
    final user = await (v.db.select(v.db.users)
          ..where((u) => u.id.equals(v.f.userId)))
        .getSingle();
    final perm = await (v.db.select(v.db.permissions)
          ..where((p) => p.code.equals(code))
          ..limit(1))
        .getSingle();
    await v.db.addPermissionToRole(user.roleId!, perm.id);
  }

  /// Read from the table: the DAO getter hides voided rows.
  Future<String> status(int id) async => (await (db.select(db.purchaseInvoices)
            ..where((i) => i.id.equals(id)))
          .getSingle())
      .status;

  Future<double> safe() async => (await db.getSafeById(v.f.safeId))!.balance;

  /// `parties.balance`, and what the supplier's ledger account says we owe.
  Future<(double, double)> supplier() async {
    final party = (await db.getPartyById(paid.partyId))!;
    final row = await db.customSelect(
        'SELECT COALESCE(SUM(l.credit - l.debit), 0.0) AS owed '
        'FROM journal_entry_lines l '
        'JOIN journal_entries e ON e.id = l.entry_id '
        'WHERE l.account_id = ? AND e.is_posted = 1 AND e.is_deleted = 0',
        variables: [Variable<int>(party.accountId!)]).getSingle();
    return (party.balance, (row.data['owed'] as num).toDouble());
  }
}

Future<void> _beat(WidgetTester tester, int count) async {
  for (var i = 0; i < count; i++) {
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)));
    await tester.pump(const Duration(milliseconds: 25));
  }
}

/// Runs [work] on the database while the screen keeps pumping.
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

/// Ticks [ids] on the real screen, presses «حذف المحددة» and confirms.
Future<ProviderContainer> _batchDelete(
    WidgetTester tester, _Books b, List<int> ids) async {
  tester.view.physicalSize = const Size(1700, 1400);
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
    child: const MaterialApp(
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: PurchasesPicposScreen(),
      ),
    ),
  ));
  await _beat(tester, 40);
  final controller =
      container.read(purchaseInvoicesControllerProvider.notifier);
  for (final id in ids) {
    controller.toggleSelection(id);
  }
  await _beat(tester, 5);
  await tester.tap(find.text('حذف المحددة'));
  await _beat(tester, 20);
  await tester.tap(find.text('حذف الجميع'));
  await _beat(tester, 80);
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

void main() {
  testWidgets(
      'a holder of the permission deletes a voucher-settled invoice; the '
      'supplier balance matches its ledger and the safe pays once',
      (tester) async {
    final b =
        await _pumped(tester, () => _Books.create(mayVoidPaid: true));
    final container =
        await _batchDelete(tester, b, [b.paid.invoiceId, b.unpaid]);

    expect(find.text('تم حذف الفواتير المحددة بنجاح'), findsOneWidget);
    await _pumped(tester, () async {
      expect(await b.status(b.paid.invoiceId), 'voided');
      expect(await b.status(b.unpaid), 'voided');
      // The voucher stays on account: the supplier owes us the 1000 back.
      expect(await b.supplier(), (-1000.0, -1000.0));
      expect(await b.safe(), b.safeAfterVoucher);
    });
    await _close(tester, b, container);
  });

  testWidgets(
      'without the permission the paid invoice stays, the refusal is shown '
      'with both counts and no success is announced', (tester) async {
    final b =
        await _pumped(tester, () => _Books.create(mayVoidPaid: false));
    // The refused one goes first: it must not stop the rest.
    final container =
        await _batchDelete(tester, b, [b.paid.invoiceId, b.unpaid]);

    expect(find.textContaining('حُذف 1 ورُفض حذف 1'), findsOneWidget);
    expect(find.textContaining('إلغاء فاتورة مدفوعة'), findsOneWidget);
    expect(find.text('تم حذف الفواتير المحددة بنجاح'), findsNothing);
    await _pumped(tester, () async {
      expect(await b.status(b.paid.invoiceId), 'paid');
      expect(await b.status(b.unpaid), 'voided');
      expect(await b.supplier(), (0.0, 0.0));
      expect(await b.safe(), b.safeAfterVoucher);
    });
    await _close(tester, b, container);
  });

  testWidgets(
      'RET-1: an invoice with a standing return is counted among the refused, '
      'also for a holder of the permission', (tester) async {
    final b = await _pumped(tester, () async {
      final b = await _Books.create(mayVoidPaid: true);
      await b.v.returnUnits(b.paid, 4);
      return b;
    });
    final safe = await _pumped(tester, b.safe);
    final container =
        await _batchDelete(tester, b, [b.paid.invoiceId, b.unpaid]);

    expect(find.textContaining('حُذف 1 ورُفض حذف 1'), findsOneWidget);
    expect(find.textContaining('ألغِ المرتجع أولاً'), findsOneWidget);
    expect(find.text('تم حذف الفواتير المحددة بنجاح'), findsNothing);
    await _pumped(tester, () async {
      expect(await b.status(b.paid.invoiceId), 'partial_return');
      expect(await b.status(b.unpaid), 'voided');
      expect(await b.supplier(), (0.0, 0.0));
      expect(await b.safe(), safe);
    });
    await _close(tester, b, container);
  });

  for (final allowed in [true, false]) {
    test('DELETE /api/purchases/<id> checks the session user: '
        '${allowed ? 'a holder voids a paid invoice' : 'others get 403'}',
        () async {
      final b = await _Books.create(mayVoidPaid: allowed);
      addTearDown(() async {
        b.v.f.container.dispose();
        await b.db.close();
      });
      await _Books._grant(b.v, PermissionCodes.purchasesDelete);
      final response = await ApiPurchaseHandler(b.db, {}).deletePurchase(
          shelf.Request(
              'DELETE',
              Uri.parse(
                  'http://localhost/api/purchases/${b.paid.invoiceId}'),
              context: {ApiUserCtx.userIdKey: b.v.f.userId}),
          '${b.paid.invoiceId}');
      expect(response.statusCode, allowed ? 200 : 403);
      expect(await b.status(b.paid.invoiceId), allowed ? 'voided' : 'paid');
    });
  }
}
