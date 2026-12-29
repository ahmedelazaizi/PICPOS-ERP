// «تحصيل الحساب» على طلبٍ دُفع منه جزء: المتبقّي وحدَه، بأصنافه التي لم تصدر بها
// فاتورة، على شاشة طلب الرئيسي وشاشة طلب الفرعي، بمحرّكَي SQLite وPostgreSQL.
//   PG half: PG_TEST_DSN=...@127.0.0.1:55432/picpos_qa_<suite>, run with -j 1.
//
// الطلب: 10.000 + 15.000 + 3 × 2.000 = 31.000، ودُفع منه صنفُ الـ10.000 بفاتورته.
@Timeout(Duration(minutes: 12))
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:picpos_erp/core/utils/uuid_v7.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos/providers/table_cart_loader.dart';
import 'package:picpos_erp/presentation/pos/screens/pos_table_service_screen.dart';
import 'package:picpos_erp/presentation/pos/widgets/payment_sheet.dart';
import 'package:picpos_erp/services/api/api_rate_limiter.dart';
import 'package:picpos_erp/services/server_proxy.dart';
import 'package:picpos_erp/services/table_session_service.dart';
import 'package:picpos_erp/services/tables_net/table_replica_sync.dart';
import 'package:picpos_erp/services/tables_net/table_wire.dart';

import '../helpers/fleet_harness.dart';
import '../support/fleet_harness.dart';
import '../support/table_fleet_money.dart';

class _SignedIn extends AuthNotifier {
  _SignedIn(this.who);
  final UserWithRole who;

  @override
  AuthState build() => AuthState(userWithRole: who, isAuthenticated: true);
}

late TableFleet t;
late FleetMoney m;
late UserWithRole cashier;

AppDatabase get branch => t.fleet.cashier.db;

Future<void> _atBranch() async {
  await fleetIdle(t);
  await t.fleet.use(t.fleet.cashier);
  final id = t.fleet.userIds['cashier']!;
  if (!ServerProxy.instance.hasSessionToken(id)) {
    await ServerProxy.instance
        .acquireSession(userId: id, username: 'cashier', password: kCashPw);
  }
  SyncInterceptor.currentUserId = id;
}

Future<void> _atMain() async {
  await runAsMain(t);
  SyncInterceptor.currentUserId = cashier.user.id;
}

Future<void> _idle(WidgetTester tester) async {
  var quiet = 0;
  while (quiet < 6) {
    await tester.pump(const Duration(milliseconds: 100));
    final busy = t.faults.log
        .any((r) => r.status == null && r.fault != FleetFault.dropRequest);
    quiet = busy ? 0 : quiet + 1;
  }
  if (t.fleet.main.isServing) await t.fleet.settle();
  await tester.pump();
}

Future<void> _until(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 1200; i++) {
    await tester.pump(const Duration(milliseconds: 50));
    if (finder.evaluate().isNotEmpty) return;
  }
  fail('never appeared: $finder');
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await _until(tester, finder);
  await tester.tap(finder.last);
  await _idle(tester);
}

List<Override> _device(AppDatabase db) => [
      databaseProvider.overrideWithValue(db),
      authProvider.overrideWith(() => _SignedIn(cashier)),
      currentUserPermissionsProvider.overrideWith((ref) async => ['*']),
      enableNegativeSalesProvider.overrideWith((ref) async => true),
    ];

/// The order screen of [table] on the device of [db], over a page it can go
/// back to.
Future<void> _openScreen(
    WidgetTester tester, AppDatabase db, int table) async {
  await tester.binding.setSurfaceSize(const Size(1600, 1000));
  tester.view.physicalSize = const Size(1600, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  // The floor brought the order to this device before its screen opens.
  if (identical(db, branch)) await TableReplicaSync(db).refresh();
  final navigator = GlobalKey<NavigatorState>();
  await tester.pumpWidget(ProviderScope(
    key: UniqueKey(),
    overrides: _device(db),
    child: MaterialApp(navigatorKey: navigator, home: const Scaffold()),
  ));
  navigator.currentState!.push(MaterialPageRoute<void>(
    builder: (_) =>
        TablePosScreen(tableId: t.seed.tableIds[table], tableName: 'T'),
  ));
  await _until(tester, find.byKey(const Key('table_checkout')));
  // PostgreSQL loads the order's lines a while after the button shows.
  for (var i = 0;
      i < 600 && _app(tester).read(cartControllerProvider).items.isEmpty;
      i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  await _idle(tester);
}

Future<void> _unmount(WidgetTester tester) async {
  await _idle(tester);
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(milliseconds: 100));
}

ProviderContainer _app(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(TablePosScreen)));

List<(int, double)> _onScreen(WidgetTester tester) => [
      for (final i in _app(tester).read(cartControllerProvider).items)
        (t.seed.productIds.indexOf(i.productId), i.quantity),
    ]..sort((a, b) => a.$1.compareTo(b.$1));

/// An order of [dishes] on [table], opened and written on the main.
Future<int> _serve(int table, Map<int, double> dishes) async {
  final order = await TableSessionService(t.host).openTable(
      tableId: t.seed.tableIds[table],
      guestCount: 3,
      userId: cashier.user.id,
      userName: 'cashier');
  for (final e in dishes.entries) {
    await t.host.addOrUpdateTableOrderItem(
        orderId: order,
        productId: t.seed.productIds[e.key],
        quantity: e.value,
        unitPrice: RestaurantSeed.prices[e.key]);
  }
  return order;
}

const Map<int, double> _thirtyOne = {0: 1, 1: 1, 2: 3};

/// One share of a split by items on the main: held, invoiced with its own
/// lines, settled. [quantities] is `dish → quantity`.
Future<int> _payShare(int order, Map<int, double> quantities) async {
  final app = ProviderContainer(overrides: _device(t.host));
  final row = await (t.host.select(t.host.tableOrders)
        ..where((o) => o.id.equals(order)))
      .getSingle();
  final rows = await t.host.getTableOrderItems(order);
  await app.read(enableNegativeSalesProvider.future);
  await fillCartFromTableOrder(app.read, order: row, rows: rows, quantities: {
    for (final r in rows)
      r.id: ?quantities[t.seed.productIds.indexOf(r.productId)],
  });
  final cart = app.read(cartControllerProvider);
  final session = app.read(tableSessionServiceProvider);
  await session.reservePayment(
      orderId: order,
      amount: cart.total,
      splitLabel: 'ضيف 1',
      userId: cashier.user.id,
      userName: 'cashier');
  final result =
      await app.read(salesRepositoryProvider).completeSalesTransaction(
            SaleRequest(
              items: cart.items,
              warehouseId: m.warehouse,
              branchId: t.fleet.branch1,
              userId: cashier.user.id,
              paymentMethod: 'cash',
              paidAmount: cart.total,
              cashAmount: cart.total,
              cashOutsideDrawer: true,
              taxEnabled: false,
              saleType: kTableSaleType,
              globalId: UuidV7.generate(),
              tablePaymentGids: session.takeHeldPaymentGids(kTableSaleType),
            ),
          );
  expect(result.errorMessage, isNull);
  app.dispose();
  return result.invoiceId!;
}

/// Presses «تحصيل الحساب» and returns what the screen asks before payment.
Future<void> _press(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('table_checkout')));
  await _idle(tester);
  // Checkout includes network/database work; an idle frame is not its result.
  for (var i = 0; i < 1200; i++) {
    if (_confirm.evaluate().isNotEmpty ||
        find.textContaining('تقسيم الفاتورة').evaluate().isNotEmpty ||
        find.textContaining('دفعة معلّقة').evaluate().isNotEmpty) return;
    await tester.pump(const Duration(milliseconds: 50));
  }
  fail('checkout showed no remaining confirmation or payment warning');
}

final _confirm = find.byKey(const Key('table_remaining_confirm'));

/// Confirms what is shown, if anything, and pays what the sheet asks.
Future<double?> _payShown(WidgetTester tester) async {
  if (_confirm.evaluate().isNotEmpty) {
    await _tap(tester, _confirm);
    for (var i = 0;
        i < 100 && find.byType(PaymentSheet).evaluate().isEmpty;
        i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }
  if (find.byType(PaymentSheet).evaluate().isEmpty) return null;
  final sheet = tester.widget<PaymentSheet>(find.byType(PaymentSheet));
  // By card: no shift is open for cash in a drawer.
  sheet.onConfirm(PaymentResult(method: 'card', total: sheet.total));
  await _idle(tester);
  for (var i = 0;
      i < 100 && find.byType(PaymentSheet).evaluate().isNotEmpty;
      i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  await _idle(tester);
  return sheet.total;
}

Future<({double paid, String status, List<double> payments})> _onMain(
    int order) async {
  final row = await (t.host.select(t.host.tableOrders)
        ..where((o) => o.id.equals(order)))
      .getSingle();
  final table = await (t.host.select(t.host.restaurantTables)
        ..where((x) => x.id.equals(row.tableId)))
      .getSingle();
  final payments = await TableSessionService(t.host).paymentsFor(order);
  return (
    paid: row.paidAmount,
    status: table.status,
    payments: [for (final p in payments) p.amount]..sort(),
  );
}

/// `dish → quantity` of the lines of invoice [id] on the main.
Future<List<(int, double)>> _linesOf(int id) async => [
      for (final l in await (t.host.select(t.host.salesInvoiceItems)
            ..where((i) => i.invoiceId.equals(id)))
          .get())
        (t.seed.productIds.indexOf(l.productId), l.quantity),
    ]..sort((a, b) => a.$1.compareTo(b.$1));

Future<int> _lastInvoice() async => (await t.host
        .customSelect("SELECT MAX(id) AS id FROM sales_invoices "
            "WHERE sale_type = 'table'")
        .getSingle())
    .data['id'] as int;

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    bindTableFleetEnvironment();
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  for (final engine in FleetEngine.values) {
    group('collecting what is left on ${engine.name}', () {
      setUpAll(() async {
        t = await TableFleet.start(engine: engine);
        m = await FleetMoney.seed(t);
        await _atBranch();
        final user = await (branch.select(branch.users)
              ..where((u) => u.id.equals(t.fleet.userIds['cashier']!)))
            .getSingle();
        final roles = await branch.select(branch.roles).get();
        cashier = UserWithRole(
            user: user,
            role: roles.where((r) => r.id == user.roleId).firstOrNull);
        debugKitchenTicketPrinter = (job) async {};
      });
      tearDownAll(() async {
        debugKitchenTicketPrinter = null;
        await fleetIdle(t);
        await t.dispose();
      });
      setUp(ApiRateLimiter.reset);

      for (final (name, onBranch, table) in [
        ('main', false, 0),
        ('branch', true, 1),
      ]) {
        testWidgets(
            '$name: 31.000 with 10.000 paid collects 21.000 on a second invoice '
            'of the unpaid dishes', (tester) async {
          await _atMain();
          final before = await m.books();
          final order = await _serve(table, _thirtyOne);
          await _payShare(order, {0: 1});
          expect((await _onMain(order)).paid, 10);
          if (onBranch) await _atBranch();

          await _openScreen(tester, onBranch ? branch : t.host, table);
          await _press(tester);
          final shown = [
            for (final key in ['total', 'paid', 'due'])
              for (final e
                  in find.byKey(Key('table_remaining_$key')).evaluate())
                (e.widget as Text).data,
          ];
          final charged = await _payShown(tester);
          await _unmount(tester);
          await _atMain();

          final books = (await m.books()).since(before);
          final after = await _onMain(order);
          expect(
              [books['invoices'], books['sales'], after.paid, after.status],
              [2.0, 31.0, 31.0, 'paid']);
          expect(charged, 21);
          expect(shown, ['31.000', '10.000', '21.000']);
          expect(after.payments, [10, 21]);
          expect(await _linesOf(await _lastInvoice()), [(1, 1.0), (2, 3.0)]);
        });
      }

      testWidgets(
          'branch: cancelling keeps every line on the screen and on the order, '
          'and nothing is charged', (tester) async {
        await _atMain();
        final before = await m.books();
        final order = await _serve(2, _thirtyOne);
        await _payShare(order, {0: 1});
        await _atBranch();
        await _openScreen(tester, branch, 2);

        await _press(tester);
        await _tap(tester, find.byKey(const Key('table_remaining_cancel')));
        expect(find.byType(PaymentSheet), findsNothing);
        expect(_onScreen(tester), [(0, 1.0), (1, 1.0), (2, 3.0)]);

        await _press(tester);
        await _tap(tester, _confirm);
        final sheet = tester.widget<PaymentSheet>(find.byType(PaymentSheet));
        expect(sheet.total, 21);
        sheet.onCancel!();
        await _idle(tester);
        expect(_onScreen(tester), [(0, 1.0), (1, 1.0), (2, 3.0)]);

        // Unchanged, so leaving asks nothing and writes nothing.
        await _tap(tester, find.byKey(const Key('table_order_back')));
        expect(find.byType(TablePosScreen), findsNothing);
        await _unmount(tester);
        await _atMain();
        expect((await m.books()).since(before)['invoices'], 1);
        expect(await t.host.getTableOrderItems(order), hasLength(3));
        expect((await _onMain(order)).paid, 10);
      });

      testWidgets(
          'main: paid on another screen while the sheet is open, the sheet then '
          'charges nothing', (tester) async {
        await _atMain();
        final before = await m.books();
        final order = await _serve(3, _thirtyOne);
        await _payShare(order, {0: 1});
        await _openScreen(tester, t.host, 3);
        await _press(tester);
        await _tap(tester, _confirm);
        await _until(tester, find.byType(PaymentSheet));
        await _payShare(order, {1: 1, 2: 3});

        await _payShown(tester);

        final books = (await m.books()).since(before);
        final after = await _onMain(order);
        expect([books['invoices'], books['sales'], after.paid], [2, 31, 31]);
        expect(after.payments, [10, 21]);
        await _unmount(tester);
      });

      testWidgets(
          'main: a shared dish paid by half: the other half and the rest are '
          'what is collected', (tester) async {
        await _atMain();
        final order = await _serve(4, {1: 1, 2: 2});
        await _payShare(order, {1: 0.5});
        await _openScreen(tester, t.host, 4);
        await _press(tester);
        final charged = await _payShown(tester);
        await _unmount(tester);

        final after = await _onMain(order);
        expect(charged, 11.5);
        expect([after.paid, after.status], [19, 'paid']);
        expect(await _linesOf(await _lastInvoice()), [(1, 0.5), (2, 2.0)]);
      });

      testWidgets(
          'main: an invoice that covers more than what was recorded is not '
          'billed again', (tester) async {
        await _atMain();
        final order = await _serve(5, _thirtyOne);
        final invoice = await _payShare(order, {0: 1});
        // The first of two equal shares: one invoice for all, half recorded.
        await t.host.customStatement(
            'UPDATE sales_invoices SET total = 31 WHERE id = $invoice');
        final before = await m.books();
        await _openScreen(tester, t.host, 5);
        await _press(tester);
        expect(_confirm, findsNothing);
        expect(find.byType(PaymentSheet), findsNothing);
        expect(find.textContaining('تقسيم الفاتورة'), findsWidgets);
        expect((await m.books()).since(before)['invoices'], 0);

        // A payment held and not settled yet says so (who holds it, as on a
        // branch: the main sends its cart as a command too), and bills nothing.
        await _tap(tester, find.widgetWithText(ElevatedButton, 'حسناً'));
        await TableSessionService(t.host)
            .reservePayment(orderId: order, amount: 1);
        await _press(tester);
        for (var i = 0;
            i < 200 &&
                find.textContaining('دفعة معلّقة بمبلغ 1.000').evaluate().isEmpty;
            i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(find.textContaining('دفعة معلّقة بمبلغ 1.000'), findsWidgets);
        expect((await m.books()).since(before)['invoices'], 0);
        await _unmount(tester);
      });
    }, skip: engine == FleetEngine.postgres ? pgFleetSkip : false);
  }
}
