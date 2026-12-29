// The table SCREENS of a branch device, over a real socket, against the main:
// open, order and send to the kitchen, collect; and with the main gone, a
// message and no trace. The services themselves are proven in
// `tables_branch_device_test.dart`.
@Timeout(Duration(minutes: 8))
library;

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/models/table_actions.dart';
import 'package:picpos_erp/presentation/kitchen/screens/kitchen_display_screen.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos/providers/pos_controller.dart';
import 'package:picpos_erp/presentation/pos/screens/pos_table_service_screen.dart';
import 'package:picpos_erp/presentation/pos/widgets/payment_sheet.dart';
import 'package:picpos_erp/presentation/screens/tables_screen.dart';
import 'package:picpos_erp/presentation/widgets/table_host_status.dart';
import 'package:picpos_erp/services/api/api_rate_limiter.dart';
import 'package:picpos_erp/services/server_proxy.dart';
import 'package:picpos_erp/services/table_kitchen_dispatch.dart'
    show KitchenCartLine;
import 'package:picpos_erp/services/table_session_service.dart';
import 'package:picpos_erp/services/tables_net/table_replica_sync.dart';
import 'package:picpos_erp/services/tables_net/table_wire.dart';

import '../helpers/fleet_harness.dart';
import '../support/fleet_harness.dart';

/// The signed-in cashier, without the login screen.
class _SignedIn extends AuthNotifier {
  _SignedIn(this.who);
  final UserWithRole who;

  @override
  AuthState build() => AuthState(userWithRole: who, isAuthenticated: true);
}

late TableFleet t;
late UserWithRole cashier;

AppDatabase get branch => t.fleet.cashier.db;

/// Makes the branch the running device, signed in.
Future<void> _atBranch() async {
  await t.fleet.use(t.fleet.cashier);
  final id = t.fleet.userIds['cashier']!;
  if (!ServerProxy.instance.hasSessionToken(id)) {
    await ServerProxy.instance
        .acquireSession(userId: id, username: 'cashier', password: kCashPw);
  }
  SyncInterceptor.currentUserId = id;
}

/// Frames until no request is in flight: while the in-process main serves one,
/// the whole process is a server.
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
  for (var i = 0; i < 300; i++) {
    await tester.pump(const Duration(milliseconds: 50));
    if (finder.evaluate().isNotEmpty) return;
  }
  fail('never appeared: $finder');
}

/// A closed route stays mounted until its exit animation ends, which may be
/// after the last request. Nothing is tapped here: it must go by itself.
Future<void> _untilGone(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 60; i++) {
    if (finder.evaluate().isEmpty) return;
    await tester.pump(const Duration(milliseconds: 50));
  }
  fail('still on screen: $finder');
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await _until(tester, finder);
  await tester.tap(finder.last);
  await _idle(tester);
}

TableActionsRunner? _actions;

Future<void> _pump(WidgetTester tester, Widget home, {AppDatabase? db}) async {
  await tester.binding.setSurfaceSize(const Size(1600, 1000));
  tester.view.physicalSize = const Size(1600, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      databaseProvider.overrideWithValue(db ?? branch),
      authProvider.overrideWith(() => _SignedIn(cashier)),
      currentUserPermissionsProvider.overrideWith((ref) async => ['*']),
    ],
    child: MaterialApp(home: home),
  ));
  await _idle(tester);
}

/// Unmounted before the next test, so no screen timer or stream outlives it.
Future<void> _unmount(WidgetTester tester) async {
  await _idle(tester);
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(milliseconds: 100));
}

/// The host of the table actions both table screens use.
Widget _floor() => Scaffold(
      body: TableActionsHost(
        builder: (context, actions) {
          _actions = actions;
          return Consumer(builder: (context, ref, _) {
            ref.watch(currentUserPermissionsProvider);
            return const SizedBox.expand();
          });
        },
      ),
    );

Future<RestaurantTable> _table(int index, {AppDatabase? db}) {
  final from = db ?? branch;
  return (from.select(from.restaurantTables)
        ..where((x) => x.id.equals(t.seed.tableIds[index])))
      .getSingle();
}

ProviderContainer _screen(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(TablePosScreen)));

/// What a tap on a product tile does, without depending on the grid's layout.
Future<void> _addDish(WidgetTester tester, int product, double quantity) async {
  final container = _screen(tester);
  final dish = await container
      .read(productRepositoryProvider)
      .getProductById(t.seed.productIds[product]);
  container
      .read(cartControllerProvider.notifier)
      .addItem(dish!, quantity: quantity);
  await tester.pump();
}

/// The floor of [db] (the branch's by default) with the opening dialog shown.
Future<void> _askToOpen(WidgetTester tester, int index,
    {AppDatabase? db}) async {
  await _pump(tester, _floor(), db: db);
  await _actions!.openOrder(await _table(index, db: db));
  await _until(tester, find.byType(AlertDialog));
}

Future<void> _confirmOpen(WidgetTester tester) async {
  await _tap(tester, find.widgetWithText(ElevatedButton, 'فتح'));
  await _until(tester, find.byType(TablePosScreen));
  await _idle(tester);
  expect(_screen(tester).read(posControllerProvider).orderId, isNotNull);
}

Future<void> _openFromFloor(WidgetTester tester, int index) async {
  await _askToOpen(tester, index);
  await _confirmOpen(tester);
}

/// The edition of this test; without it the tests run as lite.
void _edition(String name) {
  EffectiveEdition.debugOverride = name;
  addTearDown(() => EffectiveEdition.debugOverride = null);
}

/// Someone of the staff list (the full edition's) whose number is [id]. The
/// main gives every user a staff row (SELL-1), so the number may be taken: that
/// row carries the name for this test.
Future<void> _hire(AppDatabase db, int id, String name) async {
  _edition('full');
  final row = db.employees.id.equals(id);
  final taken =
      await (db.select(db.employees)..where((_) => row)).getSingleOrNull();
  if (taken == null) {
    await db
        .into(db.employees)
        .insert(EmployeesCompanion.insert(id: Value(id), name: name));
    addTearDown(() => (db.delete(db.employees)..where((_) => row)).go());
  } else {
    Future<void> rename(String to) =>
        (db.update(db.employees)..where((_) => row))
            .write(EmployeesCompanion(name: Value(to)));
    await rename(name);
    addTearDown(() => rename(taken.name));
  }
}

/// Picks [name] in the opening dialog, whose list starts on its first name.
Future<void> _pickWaiter(WidgetTester tester, String name) async {
  await tester.enterText(
      find.descendant(
          of: find.byType(AlertDialog), matching: find.byType(TextField)),
      name);
  await _tap(tester, find.widgetWithText(InkWell, name));
}

/// The main as the running device, with the cashier signed in on it.
Future<void> _atMain() async {
  await t.fleet.useMain();
  SyncInterceptor.currentUserId = cashier.user.id;
}

Future<List<TableOrder>> _hostOrders(int index) => (t.host.select(
        t.host.tableOrders)
      ..where((o) => o.tableId.equals(t.seed.tableIds[index])))
    .get();

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(bindTableFleetEnvironment);

  var printerWorks = true;

  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    t = await TableFleet.start(engine: FleetEngine.sqlite);
    await Fleet.grantPermissions(t.host, 'كاشير', ['pos_payment_card']);
    await _atBranch();
    final user = await (branch.select(branch.users)
          ..where((u) => u.id.equals(t.fleet.userIds['cashier']!)))
        .getSingle();
    final roles = await branch.select(branch.roles).get();
    cashier = UserWithRole(
        user: user,
        role: roles.where((r) => r.id == user.roleId).firstOrNull);
    debugKitchenTicketPrinter = (job) async {
      if (!printerWorks) throw StateError('printer off');
    };
  });
  tearDownAll(() async {
    debugKitchenTicketPrinter = null;
    TableHostWatch.interval = TableHostWatch.defaultInterval;
    await t.dispose();
  });
  setUp(() async {
    ApiRateLimiter.reset();
    printerWorks = true;
    // One check on mount; a periodic one would run beside the served request.
    TableHostWatch.interval = const Duration(hours: 1);
    await t.fleet.mainUp();
    await _atBranch();
  });

  testWidgets('open from the floor, send to the kitchen with a dead printer, '
      'reprint, then collect', (tester) async {
    await _openFromFloor(tester, 0);
    expect(await _hostOrders(0), hasLength(1));
    expect(find.byKey(TableHostWatch.bannerKey), findsNothing);

    await _addDish(tester, 0, 2);
    printerWorks = false;
    await _tap(tester, find.byKey(const Key('table_send_kitchen')));
    await _until(tester, find.text('لم تُطبع تذاكر المطبخ'));
    expect(find.textContaining('تم إرسال الطلب للمطبخ'), findsNothing);
    expect(await t.host.select(t.host.workOrders).get(), hasLength(1));
    expect(await t.host.select(t.host.tableOrderItems).get(), hasLength(1));

    printerWorks = true;
    await _tap(tester, find.widgetWithText(ElevatedButton, 'أعد الطباعة'));
    expect(find.text('لم تُطبع تذاكر المطبخ'), findsNothing);
    await _untilGone(tester, find.byType(TablePosScreen));
    expect(await t.host.select(t.host.workOrders).get(), hasLength(1));

    await _actions!.run((await _table(0)), TableAction.pay);
    await _until(tester, find.byType(TablePosScreen));
    await _idle(tester);
    await _tap(tester, find.text('تحصيل الحساب'));
    await _until(tester, find.byType(PaymentSheet));
    tester
        .widget<PaymentSheet>(find.byType(PaymentSheet))
        .onConfirm(const PaymentResult(method: 'card', total: 20));
    await _idle(tester);
    for (var i = 0;
        i < 200 && find.byType(TablePosScreen).evaluate().isNotEmpty;
        i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await _idle(tester);

    final invoices = await (t.host.select(t.host.salesInvoices)
          ..where((i) => i.saleType.equals(kTableSaleType)))
        .get();
    expect(invoices.map((i) => i.total), [20.0]);
    expect(await t.invariantViolations(), isEmpty);
    expect(find.byType(TablePosScreen), findsNothing);
    await _unmount(tester);
  });

  testWidgets('the main goes away: every action on the order screen says so and '
      'leaves no trace', (tester) async {
    await _openFromFloor(tester, 1);
    await _addDish(tester, 0, 1);
    final rows = await TableFleet.branchTableRows(branch);
    final orders = (await t.host.select(t.host.tableOrders).get()).length;
    final tickets = (await t.host.select(t.host.workOrders).get()).length;
    await t.fleet.mainDown();
    final gone = TableErrorCode.hostUnreachable.message;

    for (final button in ['table_send_kitchen', 'table_checkout']) {
      await _tap(tester, find.byKey(Key(button)));
      await _until(tester, find.text(gone));
      expect(find.byType(PaymentSheet), findsNothing);
      await _tap(tester, find.widgetWithText(ElevatedButton, 'حسناً'));
    }
    await _tap(tester, find.byKey(const Key('table_clear_all')));
    await _tap(
        tester, find.widgetWithText(ElevatedButton, 'إفراغ وتحويل لمتاحة'));
    await _until(tester, find.text(gone));
    // The cart survives a refused command.
    expect(_screen(tester).read(cartControllerProvider).items, hasLength(1));

    expect(await TableFleet.branchTableRows(branch), rows);
    expect(await t.host.select(t.host.tableOrders).get(), hasLength(orders));
    expect(await t.host.select(t.host.workOrders).get(), hasLength(tickets));
    await _unmount(tester);
  });

  testWidgets('the main is gone: opening is refused and no order screen '
      'appears; adding a table is refused outright', (tester) async {
    await _pump(tester, _floor());
    final rows = await TableFleet.branchTableRows(branch);
    await t.fleet.mainDown();
    final gone = TableErrorCode.hostUnreachable.message;

    await _actions!.openOrder(await _table(2));
    await _tap(tester, find.widgetWithText(ElevatedButton, 'فتح'));
    await _until(tester, find.textContaining(gone));
    expect(find.byType(TablePosScreen), findsNothing);

    _actions!.addTable();
    await _until(tester,
        find.text('إضافة الطاولات وتعديلها من الجهاز الرئيسي فقط.'));
    expect(find.byType(AlertDialog), findsNothing);

    // The order screen itself, on a free table: it closes with the message.
    await _actions!.run(await _table(2), TableAction.pay);
    await _until(tester, find.text(gone));
    await _idle(tester);
    expect(find.byType(TablePosScreen), findsNothing);
    expect(await TableFleet.branchTableRows(branch), rows);
    await _unmount(tester);
  });

  testWidgets('the banner appears while the main is gone and clears when it '
      'returns', (tester) async {
    TableHostWatch.interval = const Duration(milliseconds: 500);
    await _pump(tester,
        const Scaffold(body: TableHostWatch(child: SizedBox.expand())));
    expect(find.byKey(TableHostWatch.bannerKey), findsNothing);

    await t.fleet.mainDown();
    await _until(tester, find.byKey(TableHostWatch.bannerKey));
    expect(
        find.textContaining(TableErrorCode.hostUnreachable.message),
        findsOneWidget);

    await t.fleet.mainUp();
    for (var i = 0;
        i < 300 &&
            find.byKey(TableHostWatch.bannerKey).evaluate().isNotEmpty;
        i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byKey(TableHostWatch.bannerKey), findsNothing);
    await _unmount(tester);
  });

  testWidgets('the kitchen screen: a ticket status goes to the main, and is '
      'refused without it', (tester) async {
    Future<List<String>> statuses() async =>
        [for (final w in await t.host.select(t.host.workOrders).get()) w.status];

    await _openFromFloor(tester, 3);
    await _addDish(tester, 0, 1);
    await _tap(tester, find.byKey(const Key('table_send_kitchen')));
    await _unmount(tester);
    await _pump(tester, const KitchenDisplayScreen());
    final before = await statuses();
    final gone = TableErrorCode.hostUnreachable.message;

    await t.fleet.mainDown();
    // The same word labels a counter above the tickets: take the button's.
    final prepare = find.descendant(
        of: find.byWidgetPredicate((w) => w is ButtonStyleButton),
        matching: find.text('تحضير'));
    await _until(tester, prepare);
    await tester.tap(prepare.first);
    await _until(tester, find.text(gone));
    expect(await statuses(), before);

    await t.fleet.mainUp();
    await _atBranch();
    await _tap(tester, prepare);
    expect(await statuses(), contains('preparing'));
    await _unmount(tester);
  });

  testWidgets('a payment another device left pending is released from the '
      'order screen of a branch', (tester) async {
    await _atMain();
    final session = TableSessionService(t.host);
    for (final o in await _hostOrders(3)) {
      await (t.host.update(t.host.tableOrders)
            ..where((x) => x.id.equals(o.id)))
          .write(const TableOrdersCompanion(status: Value('cancelled')));
    }
    await t.host.updateTableStatus(t.seed.tableIds[3], 'available');
    final order = await session.openTable(
        tableId: t.seed.tableIds[3],
        guestCount: 1,
        userId: cashier.user.id,
        userName: 'cashier');
    await t.host.addOrUpdateTableOrderItem(
        orderId: order,
        productId: t.seed.productIds[0],
        quantity: 2,
        unitPrice: 10);
    // Half of the bill: a table held for all of it opens no order screen.
    await session.reservePayment(
        orderId: order,
        amount: 10,
        userId: t.fleet.userIds['accountant'],
        userName: 'المحاسب');
    await _atBranch();
    await TableReplicaSync(branch).refresh();

    await _pump(tester, _floor());
    await _actions!.run(await _table(3), TableAction.addItems);
    await _until(tester, find.byKey(const Key('table_held_resolve')));
    await _idle(tester);
    await _tap(tester, find.byKey(const Key('table_held_resolve')));
    await _until(tester, find.byKey(const Key('held_details')));
    expect(
        tester.widget<Text>(find.byKey(const Key('held_details'))).data,
        allOf(contains('10.000'), contains('المحاسب')));
    await tester.enterText(
        find.byKey(const Key('held_reason')), 'انطفأ الجهاز');
    await tester.pump();
    await _tap(tester, find.byKey(const Key('held_release')));
    await _untilGone(tester, find.byKey(const Key('table_held_payment')));

    for (final db in [t.host, branch]) {
      final payments = await db.select(db.tableOrderPayments).get();
      expect(payments.where((p) => p.status == 'pending'), isEmpty);
    }
    final log = await t.host.select(t.host.activityLogs).get();
    expect(log.map((l) => l.description), contains(contains('انطفأ الجهاز')));
    await _unmount(tester);
  });

  // The opening dialog offers the staff list, and an order belongs to a USER.
  testWidgets('a waiter whose number is no user: the main opens the order for '
      'the signed-in cashier', (tester) async {
    await _hire(branch, 9001, 'سامي');
    await _askToOpen(tester, 4);
    await _pickWaiter(tester, 'سامي');
    await _confirmOpen(tester);
    expect((await _hostOrders(4)).map((o) => o.userId), [cashier.user.id]);
    await _unmount(tester);
  });

  testWidgets('on the main: a waiter who shares his number with another user '
      'does not give that user the order', (tester) async {
    await _hire(t.host, t.fleet.userIds['manager']!, 'سامي');
    await _atMain();
    await _askToOpen(tester, 5, db: t.host);
    await _pickWaiter(tester, 'سامي');
    await _confirmOpen(tester);
    expect((await _hostOrders(5)).map((o) => o.userId), [cashier.user.id]);
    await _unmount(tester);
  });

  testWidgets('N9 on the main: a table cleared on its screen, then another dish: '
      'the cart is not refused as changed by another device', (tester) async {
    t.seed.tableIds.add(await t.host.into(t.host.restaurantTables).insert(
        RestaurantTablesCompanion.insert(
            name: 'T-clear', globalId: const Value('fleet-table-clear'))));
    await _atMain();
    await _askToOpen(tester, t.seed.tableIds.length - 1, db: t.host);
    await _confirmOpen(tester);
    final order = _screen(tester).read(posControllerProvider).orderId!;
    Future<void> save() async {
      final container = _screen(tester);
      await container.read(tableKitchenDispatchProvider).syncOrderToCart(
          order, [
        for (final i in container.read(cartControllerProvider).items)
          KitchenCartLine(
              productId: i.productId,
              productName: '',
              quantity: i.quantity,
              unitPrice: i.unitPrice),
      ]);
    }

    await _addDish(tester, 0, 1);
    await save();
    expect(await t.host.getTableOrderItems(order), hasLength(1));
    await _tap(tester, find.byKey(const Key('table_clear_all')));
    await _tap(tester, find.text('إفراغ وتحويل لمتاحة'));
    expect(await t.host.getTableOrderItems(order), isEmpty);

    await _addDish(tester, 1, 1);
    await save();

    expect((await t.host.getTableOrderItems(order)).map((i) => i.productId),
        [t.seed.productIds[1]]);
    await _unmount(tester);
  });

  testWidgets('in the lite edition the list is of users: the order goes to the '
      'chosen waiter', (tester) async {
    _edition('lite');
    await _atMain();
    await _askToOpen(tester, 2, db: t.host);
    await tester.enterText(
        find.descendant(
            of: find.byType(AlertDialog), matching: find.byType(TextField)),
        'المحاسب');
    await _tap(tester, find.text('المحاسب (نادل)'));
    await _confirmOpen(tester);
    expect((await _hostOrders(2)).map((o) => o.userId),
        [t.fleet.userIds['accountant']]);
    await _unmount(tester);
  });
}
