// The table SCREENS and the tax, on the main and on a branch device: what the
// cashier is asked to collect = what is collected = the invoice = the ledger,
// with prices that hold the tax and prices that do not. The numbers are those of
// `support/tax_baskets.dart`, shared with `quick_sale_tax_total_test.dart`.
//   PG half: PG_TEST_DSN=...@127.0.0.1:55432/picpos_qa_<suite>, run with -j 1.
@Timeout(Duration(minutes: 20))
library;

import 'package:drift/drift.dart' show OrderingTerm, Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/models/table_actions.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos/screens/pos_table_service_screen.dart';
import 'package:picpos_erp/presentation/pos/widgets/payment_sheet.dart';
import 'package:picpos_erp/presentation/screens/tables_screen.dart';
import 'package:picpos_erp/presentation/widgets/table_host_status.dart';
import 'package:picpos_erp/services/api/api_rate_limiter.dart';
import 'package:picpos_erp/services/server_proxy.dart';
import 'package:picpos_erp/services/sync_event_bus.dart';
import 'package:picpos_erp/services/table_kitchen_dispatch.dart';
import 'package:picpos_erp/services/table_session_service.dart';
import 'package:picpos_erp/services/tables_net/remote_table_session_service.dart';
import 'package:picpos_erp/services/tables_net/table_replica_sync.dart';

import '../helpers/fleet_harness.dart';
import '../support/fleet_harness.dart';
import '../support/tax_baskets.dart';

class _SignedIn extends AuthNotifier {
  _SignedIn(this.who);
  final UserWithRole who;

  @override
  AuthState build() => AuthState(userWithRole: who, isAuthenticated: true);
}

enum Where { main, branch }

/// The branch's table service, taking its next step when the main is quiet.
///
/// The in-process main turns the whole process into a server while it answers a
/// request (`hostIsolation`). A sale that starts right after its hold can meet
/// the background pull that the hold set off: the device then takes itself for
/// the main and keeps the invoice to itself. A real branch is its own process.
class _BranchSession extends RemoteTableSessionService {
  _BranchSession(super.db);

  @override
  Future<List<int>> reservePayments({
    required int orderId,
    required List<TableReservePart> parts,
    int? userId,
    String? userName,
  }) async {
    final held = await super.reservePayments(
        orderId: orderId, parts: parts, userId: userId, userName: userName);
    await _mainIsQuiet();
    return held;
  }

  @override
  Future<void> confirmPayment({
    required int reservationId,
    required int invoiceId,
    int? userId,
    String? userName,
  }) async {
    await _mainIsQuiet();
    await super.confirmPayment(
        reservationId: reservationId,
        invoiceId: invoiceId,
        userId: userId,
        userName: userName);
  }
}

late TableFleet t;
late UserWithRole cashier;
late Map<String, int> dishIds;
TableActionsRunner? _actions;

AppDatabase _dbOf(Where where) =>
    where == Where.main ? t.host : t.fleet.cashier.db;

Future<void> _be(Where where) async {
  if (where == Where.main) {
    await t.fleet.useMain();
    SyncInterceptor.currentUserId = cashier.user.id;
    return;
  }
  await t.fleet.use(t.fleet.cashier);
  final id = t.fleet.userIds['cashier']!;
  if (!ServerProxy.instance.hasSessionToken(id)) {
    await ServerProxy.instance
        .acquireSession(userId: id, username: 'cashier', password: kCashPw);
  }
  SyncInterceptor.currentUserId = id;
}

bool _mainIsBusy() => t.faults.log
    .any((r) => r.status == null && r.fault != FleetFault.dropRequest);

/// Until this process has been the branch for a while, with no request in
/// flight and no pull between two of its requests. Pumps no frame: for the
/// app's own steps; the test's steps wait with [_idle].
Future<void> _mainIsQuiet() async {
  // Nothing is awaited after the last look: the caller goes on before the next
  // request can arrive.
  for (var quiet = 0; quiet < 10;) {
    await Future<void>.delayed(const Duration(milliseconds: 60));
    final busy = _mainIsBusy() ||
        SyncEventBus.instance.isPulling.value ||
        !SyncInterceptor.isClientMode;
    quiet = busy ? 0 : quiet + 1;
  }
}

/// Frames until no request is in flight.
Future<void> _idle(WidgetTester tester) async {
  var quiet = 0;
  while (quiet < 6) {
    await tester.pump(const Duration(milliseconds: 60));
    _listen(tester);
    quiet = _mainIsBusy() ? 0 : quiet + 1;
  }
  if (t.fleet.main.isServing) await t.fleet.settle();
  await tester.pump();
}

Future<bool> _appears(WidgetTester tester, Finder finder,
    {int seconds = 12}) async {
  for (var i = 0; i < seconds * 20; i++) {
    if (finder.evaluate().isNotEmpty) return true;
    await tester.pump(const Duration(milliseconds: 50));
  }
  return finder.evaluate().isNotEmpty;
}

Future<bool> _goes(WidgetTester tester, Finder finder,
    {int seconds = 20}) async {
  for (var i = 0; i < seconds * 20; i++) {
    if (finder.evaluate().isEmpty) return true;
    await tester.pump(const Duration(milliseconds: 50));
    _listen(tester);
  }
  return finder.evaluate().isEmpty;
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  expect(await _appears(tester, finder), isTrue, reason: 'no $finder');
  await tester.tap(finder.last);
  await _idle(tester);
}

/// The table floor of [where], signed in as the cashier.
Future<void> _floor(WidgetTester tester, Where where) async {
  await _be(where);
  await tester.binding.setSurfaceSize(const Size(1600, 1000));
  tester.view.physicalSize = const Size(1600, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    key: UniqueKey(),
    overrides: [
      databaseProvider.overrideWithValue(_dbOf(where)),
      if (where == Where.branch)
        tableSessionServiceProvider.overrideWith((ref) {
          ref.watch(tableHostBroadcastProvider);
          return _BranchSession(ref.watch(databaseProvider));
        }),
      authProvider.overrideWith(() => _SignedIn(cashier)),
      currentUserPermissionsProvider.overrideWith((ref) async => ['*']),
    ],
    child: MaterialApp(
      home: Scaffold(
        body: TableActionsHost(
          builder: (context, actions) {
            _actions = actions;
            return Consumer(builder: (context, ref, _) {
              ref.watch(currentUserPermissionsProvider);
              return const SizedBox.expand();
            });
          },
        ),
      ),
    ),
  ));
  await _idle(tester);
}

ProviderContainer _app(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(
        find.byType(TableActionsHost, skipOffstage: false)));

Future<void> _unmount(WidgetTester tester) async {
  await _idle(tester);
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(milliseconds: 100));
}

/// The shop's setting on the main, and its copy on the branch device. The copy
/// is written here: a cashier's sign-in may not pull `settings` (403).
Future<void> _prices({required bool inclusive}) async {
  for (final db in [t.host, t.fleet.cashier.db]) {
    await db.setSetting('prices_include_tax', '$inclusive');
  }
}

/// The persons' dialog overflows by a few pixels in the wide test font. Call the
/// result before the last expectation.
VoidCallback _ignoreOverflow() {
  final report = FlutterError.onError!;
  FlutterError.onError = (details) {
    if (!'${details.exception}'.contains('overflowed')) report(details);
  };
  return () => FlutterError.onError = report;
}

Future<RestaurantTable> _table(Where where) {
  final db = _dbOf(where);
  return (db.select(db.restaurantTables)
        ..where((x) => x.id.equals(t.seed.tableIds[0])))
      .getSingle();
}

Future<TableOrder> _lastOrder() async => (await (t.host
            .select(t.host.tableOrders)
          ..orderBy([(o) => OrderingTerm.desc(o.id)])
          ..limit(1))
        .get())
    .single;

/// An open order of [basket] on the first table, made by the device's own
/// services, with the tax on.
Future<int> _serve(WidgetTester tester, Where where, TaxBasket basket,
    {int table = 0}) async {
  final app = _app(tester);
  final session = app.read(tableSessionServiceProvider);
  final order = await session.openTable(
    tableId: t.seed.tableIds[table],
    guestCount: 2,
    userId: cashier.user.id,
    userName: 'cashier',
    taxRate: 0.16,
  );
  await app.read(tableKitchenDispatchProvider).syncOrderToCart(order, [
    for (final e in basket.lines.entries)
      KitchenCartLine(
        productId: dishIds[e.key.code]!,
        productName: e.key.code,
        quantity: e.value,
        unitPrice: e.key.price,
        taxRate: e.key.rate,
      ),
  ]);
  if (!(await _lastOrder()).taxEnabled) {
    await session.setOrderTax(
        orderId: order,
        enabled: true,
        userId: cashier.user.id,
        userName: 'cashier');
  }
  if (basket.discountType != null) {
    await session.setOrderDiscount(
        orderId: order,
        type: basket.discountType,
        value: basket.discount,
        userId: cashier.user.id,
        userName: 'cashier');
  }
  await _idle(tester);
  return order;
}

/// Leaves the tables free, whatever the scenario did to them.
Future<void> _clearTable() async {
  final session = TableSessionService(t.host);
  final live = await (t.host.select(t.host.tableOrders)
        ..where((o) => o.status.isIn(const ['open', 'bill_requested'])))
      .get();
  for (final order in live) {
    for (final held in await session.pendingReservations(order.id)) {
      await session.releaseReservation(reservationId: held.id, reason: 'test');
    }
  }
  await t.host
      .update(t.host.tableOrders)
      .write(const TableOrdersCompanion(status: Value('closed')));
  for (final table in t.seed.tableIds) {
    await t.host.updateTableStatus(table, 'available');
  }
  await _be(Where.branch);
  await TableReplicaSync(t.fleet.cashier.db).refresh();
}

/// The messages the screen showed since [_payEverySheet] started: a toast may
/// come and go while the requests of the sheet before it are still running.
final _said = <String>{};

void _listen(WidgetTester tester) {
  for (final text in tester.widgetList<Text>(find.byType(Text))) {
    final said = text.data ?? '';
    if (said.length > 25) _said.add(said);
  }
}

/// Confirms every payment sheet that shows up; what each one asked for.
Future<List<Money>> _payEverySheet(WidgetTester tester, Finder until) async {
  final asked = <Money>[];
  _said.clear();
  // 12 s without a sheet: it was refused, or it waits for nobody.
  for (var quiet = 0; quiet < 240 && until.evaluate().isNotEmpty; quiet++) {
    final sheets = find.byType(PaymentSheet).evaluate().toList();
    if (sheets.isEmpty) {
      await tester.pump(const Duration(milliseconds: 50));
      _listen(tester);
      continue;
    }
    quiet = 0;
    final sheet = sheets.last.widget as PaymentSheet;
    expect(fils(sheet.subtotal - sheet.discount + sheet.tax), fils(sheet.total),
        reason: 'the sheet adds up');
    asked.add((total: fils(sheet.total), tax: fils(sheet.tax)));
    sheet.onConfirm(PaymentResult(method: 'card', total: sheet.total));
    await _goes(tester, find.byWidget(sheet));
    await _idle(tester);
  }
  await _idle(tester);
  return asked;
}

/// The invoices of [order] as the main's books hold them.
Future<List<({Money invoice, double paid, double settled, Money ledger})>>
    _booksOf(TableOrder order) async {
  final payments = await TableSessionService(t.host).paymentsFor(order.id);
  final books = <({Money invoice, double paid, double settled, Money ledger})>[];
  for (final id in {for (final p in payments) p.invoiceId!}) {
    final invoice = await (t.host.select(t.host.salesInvoices)
          ..where((i) => i.id.equals(id)))
        .getSingle();
    books.add((
      invoice: (total: fils(invoice.total), tax: fils(invoice.tax)),
      paid: fils(invoice.paid),
      settled: fils(payments
          .where((p) => p.invoiceId == id)
          .fold<double>(0, (sum, p) => sum + p.amount)),
      ledger: await ledgerOf(t.host, id),
    ));
  }
  return books;
}

String _line(Money? asked,
        ({Money invoice, double paid, double settled, Money ledger})? b) =>
    'asked ${asked?.total} (tax ${asked?.tax}), '
    '${b == null ? 'no invoice' : 'invoice ${b.invoice.total} '
        '(tax ${b.invoice.tax}), paid ${b.paid}, on the table ${b.settled}, '
        'ledger ${b.ledger.total} (tax ${b.ledger.tax})'}';

String _exactly(Money m) => _line(
    m, (invoice: m, paid: m.total, settled: m.total, ledger: m));

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(bindTableFleetEnvironment);

  for (final engine in FleetEngine.values) {
    group('on ${engine.name}', () {
      setUpAll(() async {
        GoogleFonts.config.allowRuntimeFetching = false;
        TableHostWatch.interval = const Duration(hours: 1);
        t = await TableFleet.start(engine: engine);
        for (final db in [t.host, t.fleet.cashier.db]) {
          await Fleet.grantPermissions(
              db, 'كاشير', ['pos_payment_card', 'pos_discount']);
        }
        final category =
            (await t.host.getProductById(t.seed.productIds[0]))!.categoryId;
        dishIds = await insertTaxDishes(t.host, categoryId: category);
        await t.fleet.deltaPull(t.fleet.cashier, const ['products']);
        await _be(Where.branch);
        final db = t.fleet.cashier.db;
        final user = await (db.select(db.users)
              ..where((u) => u.id.equals(t.fleet.userIds['cashier']!)))
            .getSingle();
        final roles = await db.select(db.roles).get();
        cashier = UserWithRole(
            user: user,
            role: roles.where((r) => r.id == user.roleId).firstOrNull);
      });
      tearDownAll(() async {
        TableHostWatch.interval = TableHostWatch.defaultInterval;
        await t.dispose();
      });
      setUp(() async {
        ApiRateLimiter.reset();
        await _clearTable();
      });

      for (final where in Where.values) {
        for (final inclusive in [true, false]) {
          final prices = 'prices ${inclusive ? 'with' : 'without'} tax';

          testWidgets('${where.name}, $prices: a table is asked for what its '
              'invoice says', (tester) async {
            await _prices(inclusive: inclusive);
            await _floor(tester, where);
            final got = <String, String>{};
            final want = <String, String>{};
            for (final basket in taxBaskets) {
              ApiRateLimiter.reset();
              await _serve(tester, where, basket);
              await _actions!.run(await _table(where), TableAction.pay);
              await _appears(tester, find.byType(TablePosScreen));
              await _idle(tester);
              final shown =
                  fils(_app(tester).read(cartControllerProvider).total);
              await _tap(tester, find.text('تحصيل الحساب'));
              final asked =
                  await _payEverySheet(tester, find.byType(TablePosScreen));
              final books = await _booksOf(await _lastOrder());
              got[basket.name] =
                  'screen $shown, ${_line(asked.firstOrNull, books.firstOrNull)}';
              final due = basket.due(inclusive: inclusive);
              // The order screen shows its total before the order's discount,
              // with or without tax; the payment sheet takes it off.
              final screen = basket.discountType == null
                  ? due.total
                  : mixed.due(inclusive: inclusive).total;
              want[basket.name] = 'screen $screen, ${_exactly(due)}';
              if (books.isEmpty) {
                // ignore: avoid_print
                print('[tax] refused: ${basket.name} | $_said');
              }
              // Refused: the order screen is still there.
              if (find.byType(TablePosScreen).evaluate().isNotEmpty) {
                await _floor(tester, where);
              }
              await _clearTable();
              await _be(where);
            }
            // ignore: avoid_print
            got.forEach((k, v) => print('[tax] ${engine.name} ${where.name} '
                '${inclusive ? 'inside' : 'on top'} | $k | $v'));
            expect(got, want);
            // One cart serves both screens: the quick sale is as it was.
            expect(_app(tester).read(cartControllerProvider).taxEnabled, isFalse);
            await _unmount(tester);
          });

          testWidgets('${where.name}, $prices: a split bill adds up to the '
              'table, and each guest to his invoice', (tester) async {
            final hearAgain = _ignoreOverflow();
            await _prices(inclusive: inclusive);
            await _floor(tester, where);
            final got = <String, String>{};
            final want = <String, String>{};
            for (final basket in [mixed, mixedTenPercentOff]) {
              for (final split in ['persons', 'equal', 'items']) {
                ApiRateLimiter.reset();
                await _serve(tester, where, basket);
                await _actions!.run(await _table(where), TableAction.splitBill);
                if (split == 'persons') {
                  await _tap(
                      tester, find.byKey(const Key('split_entry_persons')));
                  await _tap(
                      tester, find.byKey(const Key('split_distribute_evenly')));
                  await _tap(tester, find.byKey(const Key('split_confirm')));
                } else {
                  await _tap(tester, find.byKey(const Key('split_entry_quick')));
                  if (split == 'items') {
                    await _tap(tester, find.text('بالأصناف'));
                    // The first dish for one guest, the rest for the other.
                    final owners = find.byType(DropdownButton<int>);
                    for (var i = 0; i < basket.lines.length; i++) {
                      tester
                          .widget<DropdownButton<int>>(owners.at(i))
                          .onChanged!(i == 0 ? 0 : 1);
                      await tester.pump();
                    }
                  }
                  await _tap(tester, find.text('تأكيد التقسيم'));
                }
                final asked =
                    await _payEverySheet(tester, find.byType(AlertDialog));
                // While the in-process main serves a background pull, this
                // process is the main and the branch reads as signed out. The
                // dialog stays open; the cashier confirms again.
                for (var again = 0;
                    again < 3 &&
                        find.byType(AlertDialog).evaluate().isNotEmpty &&
                        _said.any((s) => s.contains('انتهت الجلسة'));
                    again++) {
                  await _idle(tester);
                  await _be(where);
                  await _tap(
                      tester,
                      split == 'persons'
                          ? find.byKey(const Key('split_confirm'))
                          : find.text('تأكيد التقسيم'));
                  asked.addAll(
                      await _payEverySheet(tester, find.byType(AlertDialog)));
                }
                final order = await _lastOrder();
                final books = await _booksOf(order);
                final name = '${basket.name}, $split';
                final each = [
                  for (var i = 0; i < books.length; i++)
                    i < asked.length &&
                        _line(asked[i], books[i]) == _exactly(asked[i]),
                ];
                double sum(Iterable<double> v) =>
                    fils(v.fold<double>(0, (a, b) => a + b));
                got[name] = '${books.length} invoices, each as asked $each, '
                    'asked ${sum(asked.map((a) => a.total))}, '
                    'invoiced ${sum(books.map((b) => b.invoice.total))}, '
                    'left ${await TableSessionService(t.host).amountDue(order.id)}';
                final due = basket.due(inclusive: inclusive).total;
                final count = split == 'equal' ? 1 : 2;
                want[name] = '$count invoices, '
                    'each as asked ${List.filled(count, true)}, '
                    'asked $due, invoiced $due, left 0.0';
                if (got[name] != want[name]) {
                  // ignore: avoid_print
                  print('[tax] split differs: $name | asked $asked | $books | $_said');
                }
                if (find.byType(AlertDialog).evaluate().isNotEmpty) {
                  await _floor(tester, where);
                }
                await _clearTable();
                await _be(where);
              }
            }
            hearAgain();
            expect(got, want);
            await _unmount(tester);
          });
        }

        testWidgets('${where.name}: an order opened in a shop that charges tax '
            'is taxed from the start', (tester) async {
          await _prices(inclusive: true);
          await _floor(tester, where);
          await _actions!.openOrder(await _table(where));
          await _tap(tester, find.widgetWithText(ElevatedButton, 'فتح'));
          await _appears(tester, find.byType(TablePosScreen));
          await _idle(tester);
          final order = await _lastOrder();
          final cart = _app(tester).read(cartControllerProvider);
          expect((order.taxEnabled, order.taxRate, cart.taxEnabled),
              (true, 0.16, true));
          await _floor(tester, where);
          await _clearTable();
          await _be(where);

          // The other door: the order screen on a free table opens the order.
          await _floor(tester, where);
          await _actions!.run(await _table(where), TableAction.pay);
          await _appears(tester, find.byType(TablePosScreen));
          await _idle(tester);
          final second = await _lastOrder();
          expect(second.id, isNot(order.id));
          expect(
              (
                second.taxEnabled,
                second.taxRate,
                _app(tester).read(cartControllerProvider).taxEnabled
              ),
              (true, 0.16, true));
          await _floor(tester, where);
          await _clearTable();
          await _unmount(tester);
        });
      }

      testWidgets('two tables merged with the same dish on each: 2 x 3.340 with '
          'the tax rounded per line is 7.748, and it is collected',
          (tester) async {
        await _prices(inclusive: false);
        await _floor(tester, Where.main);
        const one = TaxBasket('one coin', {coin: 1},
            inside: (total: 3.34, tax: 0.461), onTop: (total: 3.874, tax: 0.534));
        await _serve(tester, Where.main, one, table: 1);
        await _serve(tester, Where.main, one);
        await _app(tester).read(tableSessionServiceProvider).mergeOrders(
            sourceTableId: t.seed.tableIds[1],
            targetTableId: t.seed.tableIds[0],
            userId: cashier.user.id,
            userName: 'cashier');
        await _actions!.run(await _table(Where.main), TableAction.pay);
        await _appears(tester, find.byType(TablePosScreen));
        await _idle(tester);
        await _tap(tester, find.text('تحصيل الحساب'));
        final asked = await _payEverySheet(tester, find.byType(TablePosScreen));
        final books = await _booksOf(await _lastOrder());
        expect(_line(asked.firstOrNull, books.firstOrNull),
            _exactly((total: 7.748, tax: 1.068)));
        await _clearTable();
        await _unmount(tester);
      });

      testWidgets('a shop without tax: its orders are not taxed',
          (tester) async {
        await t.host.setSetting('tax_enabled', 'false');
        addTearDown(() => t.host.setSetting('tax_enabled', 'true'));
        await _floor(tester, Where.main);
        final id = await _app(tester).read(tableSessionServiceProvider).openTable(
            tableId: t.seed.tableIds[0],
            guestCount: 1,
            userId: cashier.user.id,
            userName: 'cashier',
            taxRate: 0.16);
        final order = await _lastOrder();
        expect((order.id, order.taxEnabled), (id, false));
        await _clearTable();
        await _unmount(tester);
      });
    }, skip: engine == FleetEngine.postgres ? pgFleetSkip : false);
  }
}
