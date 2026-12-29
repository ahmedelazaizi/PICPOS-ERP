// The two table screens of the company document (tables floor and table order)
// on a main/standalone device with a real database: what each button does. The
// same screens on a branch device are in `tables_branch_screens_test.dart`.
@Timeout(Duration(minutes: 8))
library;

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/models/table_actions.dart';
import 'package:picpos_erp/presentation/pos/dialogs/unit_selection_dialog.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos/providers/pos_controller.dart';
import 'package:picpos_erp/presentation/pos/screens/pos_table_service_screen.dart';
import 'package:picpos_erp/presentation/pos/widgets/modifier_selection_dialog.dart';
import 'package:picpos_erp/presentation/pos/widgets/pos_product_selection_panel.dart';
import 'package:picpos_erp/presentation/tables_picpos/screens/tables_picpos_screen.dart';
import 'package:picpos_erp/presentation/tables_picpos/widgets/table_floor_card.dart';
import 'package:picpos_erp/presentation/tables_picpos/widgets/table_session_panel.dart';
import 'package:picpos_erp/presentation/tables_picpos/widgets/table_status_filters.dart';
import 'package:picpos_erp/services/table_kitchen_dispatch.dart';
import 'package:picpos_erp/services/table_session_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/screenshot_fonts.dart';
import '../support/fleet_harness.dart' show RestaurantSeed;

class _SignedIn extends AuthNotifier {
  _SignedIn(this.who);
  final UserWithRole who;

  @override
  AuthState build() => AuthState(userWithRole: who, isAuthenticated: true);
}

late AppDatabase db;
late RestaurantSeed seed;
late UserWithRole admin;

Future<void> _until(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 200; i++) {
    if (finder.evaluate().isNotEmpty) return;
    await tester.pump(const Duration(milliseconds: 50));
  }
  fail('never appeared: $finder');
}

Future<void> _untilGone(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 200; i++) {
    if (finder.evaluate().isEmpty) return;
    await tester.pump(const Duration(milliseconds: 50));
  }
  fail('still on screen: $finder');
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await _until(tester, finder);
  await tester.ensureVisible(finder.last);
  await tester.tap(finder.last);
  await _settle(tester);
}

Future<void> _pump(WidgetTester tester, Widget home,
    {List<String> permissions = const ['*']}) async {
  await tester.binding.setSurfaceSize(const Size(1366, 768));
  tester.view.physicalSize = const Size(1366, 768);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    key: UniqueKey(),
    overrides: [
      databaseProvider.overrideWithValue(db),
      authProvider.overrideWith(() => _SignedIn(admin)),
      currentUserPermissionsProvider.overrideWith((ref) async => permissions),
    ],
    child: MaterialApp(
      theme: ThemeData(fontFamily: 'Cairo'),
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: home,
    ),
  ));
  await _settle(tester);
}

Future<void> _unmount(WidgetTester tester) async {
  await _settle(tester);
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(milliseconds: 200));
}

Finder _card(int index) =>
    find.byKey(ValueKey('table_floor_card_${seed.tableIds[index]}'));
Finder _action(TableAction action) =>
    find.byKey(TableSessionPanel.actionKey(action));
Finder _product(int index) =>
    find.byKey(Key('catalog_product_${seed.productIds[index]}'));
/// What the scanner's Enter does. The beep opens a channel named after its own
/// player, which no mock can know: that report alone is dropped.
Future<void> _scan(WidgetTester tester, String code) async {
  final report = FlutterError.onError!;
  FlutterError.onError = (details) {
    if (!'${details.exception}'.contains('xyz.luan/audioplayers')) {
      report(details);
    }
  };
  tester
      .widget<PosProductSelectionPanel>(find.byType(PosProductSelectionPanel))
      .onSearchBarcode(code);
  await _settle(tester);
  FlutterError.onError = report;
}

Finder _row(String kind, int index) =>
    find.byKey(Key('cart_row_${kind}_${seed.productIds[index]}'));

bool _enabled(WidgetTester tester, Finder finder) =>
    tester.widget<ButtonStyleButton>(finder).enabled;

ProviderContainer _app(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(TablePosScreen)));

/// Opens a session on table [index] with [dishes]; [sent] of them already in
/// the kitchen.
Future<int> _serve(int index, Map<int, double> dishes,
    {Map<int, double> sent = const {}, String status = 'pending'}) async {
  final order = await TableSessionService(db).openTable(
      tableId: seed.tableIds[index],
      guestCount: 3,
      userId: admin.user.id,
      userName: 'admin');
  for (final e in dishes.entries) {
    await db.addOrUpdateTableOrderItem(
        orderId: order,
        productId: seed.productIds[e.key],
        quantity: e.value,
        unitPrice: RestaurantSeed.prices[e.key]);
  }
  if (sent.isNotEmpty) {
    final id = await db.createWorkOrder(
      orderNumber: await db.generateWorkOrderNumber(),
      tableOrderId: order,
      items: [
        for (final e in sent.entries)
          WorkOrderItemData(
              productId: seed.productIds[e.key],
              productName: 'Fleet dish ${e.key}',
              quantity: e.value),
      ],
    );
    await (db.update(db.workOrders)..where((w) => w.id.equals(id)))
        .write(WorkOrdersCompanion(status: Value(status)));
  }
  return order;
}

Future<Map<int, double>> _saved(int order) async => {
      for (final i in await db.getTableOrderItems(order))
        seed.productIds.indexOf(i.productId): i.quantity,
    };

Future<List<WorkOrder>> _tickets() => db.select(db.workOrders).get();

Future<Map<String, double>> _ticketItems(WorkOrder ticket) async => {
      for (final i in await (db.select(db.workOrderItems)
            ..where((i) => i.workOrderId.equals(ticket.id)))
          .get())
        i.productName: i.quantity,
    };

Future<String> _status(int index) async => (await (db.select(db.restaurantTables)
          ..where((t) => t.id.equals(seed.tableIds[index])))
        .getSingle())
    .status;

/// The order screen of table [index], opened from the floor.
Future<void> _openOrder(WidgetTester tester, int index,
    {List<String> permissions = const ['*']}) async {
  await _pump(tester, const TablesPicposScreen(), permissions: permissions);
  await _tap(tester, _card(index));
  await _tap(tester, _action(TableAction.addItems));
  await _until(tester, find.byType(TablePosScreen));
  await _until(tester, find.byKey(const Key('table_send_kitchen')));
  await _settle(tester);
}

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    await loadScreenshotFonts();
    for (final name in const [
      'xyz.luan/audioplayers.global',
      'xyz.luan/audioplayers.global/events',
      'xyz.luan/audioplayers',
    ]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(MethodChannel(name), (_) async => null);
    }
  });
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    seed = await RestaurantSeed.apply(db);
    final user = (await db.select(db.users).get()).first;
    final roles = await db.select(db.roles).get();
    admin = UserWithRole(
        user: user, role: roles.where((r) => r.id == user.roleId).firstOrNull);
  });
  // A test that failed leaves its screen mounted, and closing waits for the
  // screen's streams: its own failure is the report, not a hang of the file.
  tearDown(() =>
      db.close().timeout(const Duration(seconds: 10), onTimeout: () {}));

  group('the floor', () {
    testWidgets('filters show the tables of one status, with counts of the '
        'section', (tester) async {
      await _serve(1, {0: 1});
      await db.updateTableStatus(seed.tableIds[5], 'out_of_service');
      await _pump(tester, const TablesPicposScreen());

      expect(find.byType(TableFloorCard), findsNWidgets(6));
      String count(String? status) => tester
          .widgetList<Text>(find.descendant(
              of: find.byKey(TableStatusFilters.countKey(status)),
              matching: find.byType(Text)))
          .last
          .data!;
      expect([count('available'), count('occupied'), count('out_of_service')],
          ['4', '1', '1']);

      await _tap(tester, find.byKey(TableStatusFilters.countKey('occupied')));
      expect(find.byType(TableFloorCard), findsOneWidget);
      expect(_card(1), findsOneWidget);
      expect(await _status(1), 'occupied');

      await _tap(tester, find.byKey(TableStatusFilters.countKey('occupied')));
      expect(find.byType(TableFloorCard), findsNWidgets(6));
      await _unmount(tester);
    });

    testWidgets('the panel shows the lines, their kitchen state and the '
        'amounts without opening the order', (tester) async {
      final order =
          await _serve(0, {0: 2, 2: 1}, sent: {0: 2}, status: 'preparing');
      await (db.update(db.tableOrders)..where((o) => o.id.equals(order)))
          .write(const TableOrdersCompanion(paidAmount: Value(5)));
      await _pump(tester, const TablesPicposScreen());
      await _tap(tester, _card(0));

      final panel = find.byType(TableSessionPanel);
      Finder inPanel(String text) =>
          find.descendant(of: panel, matching: find.text(text));
      expect(inPanel('Fleet dish 0'), findsOneWidget);
      expect(inPanel('قيد التحضير'), findsOneWidget);
      expect(inPanel('جديد لم يُرسل'), findsOneWidget);
      final session = (await db.getActiveOrderForTable(seed.tableIds[0]))!;
      expect(inPanel(session.sessionNo!), findsWidgets);
      expect(inPanel('على حساب الضيف T${seed.tableIds[0]}-$order'),
          findsOneWidget);
      expect(
          find.descendant(
              of: find.byKey(const Key('restaurant_due')),
              matching: find.textContaining('17.000', findRichText: true)),
          findsOneWidget);
      expect(find.byType(TablePosScreen), findsNothing);

      for (final a in const [
        TableAction.pay,
        TableAction.addItems,
        TableAction.printBill,
        TableAction.transfer,
        TableAction.merge,
        TableAction.splitBill,
        TableAction.log,
        TableAction.cancelOrder,
      ]) {
        expect(_enabled(tester, _action(a)), isTrue, reason: a.name);
      }
      expect(
          _enabled(tester,
              find.byKey(const Key('table_action_reprint_kitchen'))),
          isTrue);
      await _unmount(tester);
    });

    testWidgets('a paid table offers to end the session, and only then is it '
        'free', (tester) async {
      final order = await _serve(0, {0: 1});
      await (db.update(db.tableOrders)..where((o) => o.id.equals(order)))
          .write(const TableOrdersCompanion(paidAmount: Value(10)));
      await db.updateTableStatus(seed.tableIds[0], 'paid');
      await _pump(tester, const TablesPicposScreen());
      await _tap(tester, _card(0));

      expect(_action(TableAction.pay), findsNothing);
      expect(_enabled(tester, _action(TableAction.cancelOrder)), isFalse);
      expect(_enabled(tester, _action(TableAction.transfer)), isFalse);
      await _tap(tester, _action(TableAction.closeTable));
      expect(await _status(0), 'available');
      await _until(tester, _action(TableAction.open));
      await _unmount(tester);
    });

    testWidgets('a free table offers a session; out of service offers none',
        (tester) async {
      await _pump(tester, const TablesPicposScreen());
      await _tap(tester, _card(3));
      expect(_enabled(tester, _action(TableAction.open)), isTrue);
      await _tap(tester, _action(TableAction.changeStatus));
      await _tap(tester, find.widgetWithText(ElevatedButton, 'خارج الخدمة'));
      expect(await _status(3), 'out_of_service');
      await _untilGone(tester, _action(TableAction.open));
      expect(_action(TableAction.changeStatus), findsOneWidget);
      await _unmount(tester);
    });

    testWidgets('cancelling asks first, then frees the table', (tester) async {
      await _serve(2, {0: 1});
      await _pump(tester, const TablesPicposScreen());
      await _tap(tester, _card(2));
      await _tap(tester, _action(TableAction.cancelOrder));
      expect(await _status(2), 'occupied');
      await _tap(tester, find.widgetWithText(ElevatedButton, 'إلغاء الطلب'));
      expect(await _status(2), 'available');
      await _unmount(tester);
    });

    testWidgets('a button without its permission is there, and does nothing',
        (tester) async {
      await _serve(0, {0: 1});
      await _pump(tester, const TablesPicposScreen(), permissions: [
        PermissionCodes.tablesView,
        PermissionCodes.tablesAddItems,
      ]);
      await _tap(tester, _card(0));
      expect(_enabled(tester, _action(TableAction.addItems)), isTrue);
      for (final a in const [
        TableAction.pay,
        TableAction.transfer,
        TableAction.cancelOrder,
      ]) {
        expect(_enabled(tester, _action(a)), isFalse, reason: a.name);
      }
      await _unmount(tester);
    });

    testWidgets('a waiter holding tables_pos_access opens a table and ends a '
        'paid one; taking it out of service stays with tables_manage',
        (tester) async {
      const waiter = [
        PermissionCodes.tablesView,
        PermissionCodes.tablesPosAccess,
      ];
      final order = await _serve(0, {0: 1});
      await (db.update(db.tableOrders)..where((o) => o.id.equals(order)))
          .write(const TableOrdersCompanion(paidAmount: Value(10)));
      await db.updateTableStatus(seed.tableIds[0], 'paid');
      await _pump(tester, const TablesPicposScreen(), permissions: waiter);

      await _tap(tester, _card(0));
      await _tap(tester, _action(TableAction.closeTable));
      expect(await _status(0), 'available');

      await _tap(tester, _card(3));
      expect(_enabled(tester, _action(TableAction.changeStatus)), isFalse);
      await _tap(tester, _action(TableAction.open));
      await _tap(tester, find.widgetWithText(ElevatedButton, 'فتح'));
      await _until(tester, find.byType(TablePosScreen));
      expect(await _status(3), 'occupied');
      await _unmount(tester);
    });

    testWidgets('a new order on a paid table is an opening: tables_add_items '
        'alone does not start it, as on the main', (tester) async {
      final order = await _serve(0, {0: 1});
      await (db.update(db.tableOrders)..where((o) => o.id.equals(order)))
          .write(const TableOrdersCompanion(paidAmount: Value(10)));
      await db.updateTableStatus(seed.tableIds[0], 'paid');
      for (final (code, allowed) in const [
        (PermissionCodes.tablesAddItems, false),
        (PermissionCodes.tablesPosAccess, true),
      ]) {
        await _pump(tester, const TablesPicposScreen(),
            permissions: [PermissionCodes.tablesView, code]);
        await _tap(tester, _card(0));
        expect(_enabled(tester, _action(TableAction.addItems)), allowed,
            reason: code);
      }
      await _unmount(tester);
    });

    testWidgets('the status bar says what was checked, never «connected» by '
        'default', (tester) async {
      await _pump(tester, const TablesPicposScreen());
      Finder status(String key, String text) => find.descendant(
          of: find.byKey(Key('status_$key')), matching: find.text(text));
      await _until(
          tester, status('kitchen_printer', 'طابعة المطبخ: غير مضبوطة'));
      expect(status('receipt_printer', 'طابعة الحساب: غير مضبوطة'),
          findsOneWidget);
      expect(status('server', 'الخادم: جهاز مستقل'), findsOneWidget);
      expect(status('kitchen', 'المطبخ: لا تذاكر مفتوحة'), findsOneWidget);
      await _unmount(tester);
    });
  });

  group('the order', () {
    testWidgets('real categories only; an added item is new until it is sent, '
        'and saving sends nothing', (tester) async {
      final order = await _serve(0, {0: 2}, sent: {0: 2});
      await _openOrder(tester, 0);

      expect(find.text('Fleet category 0'), findsWidgets);
      expect(find.text('Fleet category 1'), findsWidgets);
      expect(find.text('الكل'), findsNothing);
      expect(find.text('كل التصنيفات'), findsNothing);
      expect(_row('sent', 0), findsOneWidget);
      expect(_enabled(tester, find.byKey(const Key('table_send_kitchen'))),
          isFalse);

      await _tap(tester, _product(0));
      await _tap(tester, _product(1));
      expect(_row('sent', 0), findsOneWidget);
      expect(_row('fresh', 0), findsOneWidget);
      expect(_row('fresh', 1), findsOneWidget);
      expect(find.text('إرسال الجديد للمطبخ · 2'), findsOneWidget);

      await _tap(tester, find.byKey(const Key('table_save_back')));
      await _untilGone(tester, find.byType(TablePosScreen));
      expect(await _saved(order), {0: 3.0, 1: 1.0});
      expect(await _tickets(), hasLength(1));
      expect(await _status(0), 'occupied');
      await _unmount(tester);
    });

    testWidgets('sending: a ticket with the new quantities alone',
        (tester) async {
      final order = await _serve(0, {0: 2}, sent: {0: 2});
      await _openOrder(tester, 0);
      await _tap(tester, _product(0));
      await _tap(tester, _product(1));
      // Pressed twice: one batch.
      final send = find.byKey(const Key('table_send_kitchen'));
      await tester.tap(send);
      await tester.tap(send, warnIfMissed: false);
      await _untilGone(tester, find.byType(TablePosScreen));

      final tickets = await _tickets();
      expect(tickets, hasLength(2));
      expect(await _ticketItems(tickets.last),
          {'Fleet dish 0': 1.0, 'Fleet dish 1': 1.0});
      expect(await _saved(order), {0: 3.0, 1: 1.0});
      await _unmount(tester);
    });

    testWidgets('«clear new» removes what was not sent and keeps the rest',
        (tester) async {
      await _serve(0, {0: 2}, sent: {0: 2});
      await _openOrder(tester, 0);
      await _tap(tester, _product(0));
      await _tap(tester, _product(2));
      await _tap(tester, find.byKey(const Key('cart_clear_fresh')));
      await _tap(tester, find.byKey(const Key('confirm_clear_fresh')));
      expect(
          [
            for (final i in _app(tester).read(cartControllerProvider).items)
              (seed.productIds.indexOf(i.productId), i.quantity),
          ],
          [(0, 2.0)]);
      await _unmount(tester);
    });

    testWidgets('a new row: plus, minus and delete never touch the sent part',
        (tester) async {
      await _serve(0, {0: 2}, sent: {0: 2});
      await _openOrder(tester, 0);
      await _tap(tester, _product(0));
      Finder inFresh(String key) =>
          find.descendant(of: _row('fresh', 0), matching: find.byKey(Key(key)));
      double quantity() =>
          _app(tester).read(cartControllerProvider).items.single.quantity;

      await _tap(tester, inFresh('cart_row_plus'));
      expect(quantity(), 4);
      await _tap(tester, inFresh('cart_row_minus'));
      expect(quantity(), 3);
      await _tap(tester, inFresh('cart_row_delete'));
      expect(quantity(), 2);
      expect(_row('fresh', 0), findsNothing);
      await _unmount(tester);
    });

    testWidgets('a sent item is corrected with a reason, and the kitchen gets '
        'a cancel ticket of the difference', (tester) async {
      final order = await _serve(0, {0: 3}, sent: {0: 3});
      await _openOrder(tester, 0);
      await _tap(tester, find.byKey(const Key('cart_row_correct')));
      expect(_enabled(tester, find.byKey(const Key('correct_confirm'))),
          isFalse);
      await tester.enterText(
          find.byKey(const Key('correct_reason')), 'الضيف غيّر رأيه');
      await _settle(tester);
      await _tap(tester, find.byKey(const Key('correct_confirm')));
      expect(_row('cancelled', 0), findsOneWidget);
      expect(find.text('إرسال التصحيح للمطبخ · 1'), findsOneWidget);

      await _tap(tester, find.byKey(const Key('table_send_kitchen')));
      await _untilGone(tester, find.byType(TablePosScreen));
      final cancel = (await _tickets()).last;
      expect(cancel.orderNumber, startsWith(kKitchenCancelPrefix));
      expect(await _ticketItems(cancel), {'Fleet dish 0': 1.0});
      expect(await _saved(order), {0: 2.0});
      final log = await (db.select(db.activityLogs)
            ..where((l) => l.action.equals('table_items')))
          .get();
      // One line of who and why, and the main's own of the totals.
      expect(log.map((l) => l.description),
          contains(contains('الضيف غيّر رأيه')));
      expect(log.map((l) => (l.oldValue, l.newValue)),
          contains(('30.0', '20.0')));
      await _unmount(tester);
    });

    testWidgets('going back with changes asks; leaving without saving leaves '
        'the order as it was', (tester) async {
      final order = await _serve(0, {0: 2}, sent: {0: 2});
      await _openOrder(tester, 0);
      await _tap(tester, _product(1));
      await _tap(tester, find.byKey(const Key('table_order_back')));
      await _tap(tester, find.byKey(const Key('leave_without_saving')));
      await _untilGone(tester, find.byType(TablePosScreen));
      expect(await _saved(order), {0: 2.0});
      expect(await _status(0), 'occupied');
      await _unmount(tester);
    });

    testWidgets('going back without changes asks nothing and empties the '
        'shared cart', (tester) async {
      await _serve(0, {0: 2}, sent: {0: 2});
      await _openOrder(tester, 0);
      final app = _app(tester);
      await _tap(tester, find.byKey(const Key('table_order_back')));
      await _untilGone(tester, find.byType(TablePosScreen));
      expect(app.read(cartControllerProvider).items, isEmpty);
      await _unmount(tester);
    });

    testWidgets('printing the bill saves what is on the screen first',
        (tester) async {
      final order = await _serve(0, {0: 1});
      var savedAtPrint = <int, double>{};
      await _pump(
        tester,
        TablePosScreen(
          tableId: seed.tableIds[0],
          tableName: 'T1',
          onPrintBill: (_) async => savedAtPrint = await _saved(order),
        ),
      );
      await _until(tester, _product(1));
      await _tap(tester, _product(1));
      await _tap(tester, find.byKey(const Key('table_print_bill')));
      expect(savedAtPrint, {0: 1.0, 1: 1.0});
      expect(await _tickets(), isEmpty);
      await _unmount(tester);
    });

    testWidgets('another device changed the order meanwhile: saving is '
        'refused, and nothing of theirs is lost', (tester) async {
      final order = await _serve(0, {0: 1});
      await _openOrder(tester, 0);
      await _tap(tester, _product(1));
      await db.addOrUpdateTableOrderItem(
          orderId: order,
          productId: seed.productIds[2],
          quantity: 1,
          unitPrice: 2);
      await _tap(tester, find.byKey(const Key('table_save_back')));
      await _until(tester, find.byType(AlertDialog));
      expect(find.byType(TablePosScreen), findsOneWidget);
      expect(await _saved(order), {0: 1.0, 2: 1.0});
      await _unmount(tester);
    });

    testWidgets('the quick sale and the table keep their own carts',
        (tester) async {
      final order = await _serve(0, {0: 2}, sent: {0: 2});
      await _pump(tester, const TablesPicposScreen());
      final app = ProviderScope.containerOf(
          tester.element(find.byType(TablesPicposScreen)));
      final dish = await app
          .read(productRepositoryProvider)
          .getProductById(seed.productIds[3]);
      app.read(cartControllerProvider.notifier)
        ..addItem(dish!, quantity: 5)
        ..setCustomer(null, 'زبون البيع السريع');
      List<(int, double)> cart() => [
            for (final i in app.read(cartControllerProvider).items)
              (seed.productIds.indexOf(i.productId), i.quantity),
          ];

      await _tap(tester, _card(0));
      await _tap(tester, _action(TableAction.addItems));
      await _until(tester, _row('sent', 0));
      expect(cart(), [(0, 2.0)]);
      expect(app.read(cartControllerProvider).selectedCustomerName, isNull);
      expect(app.read(posControllerProvider).orderId, order);
      await _tap(tester, _product(1));
      await _tap(tester, find.byKey(const Key('table_save_back')));
      await _untilGone(tester, find.byType(TablePosScreen));
      await _settle(tester);

      expect(cart(), [(3, 5.0)]);
      expect(app.read(cartControllerProvider).selectedCustomerName,
          'زبون البيع السريع');
      expect(await _saved(order), {0: 2.0, 1: 1.0});
      await _unmount(tester);
    });

    testWidgets('searching finds an item by its alternate barcode',
        (tester) async {
      await db.into(db.productBarcodes).insert(ProductBarcodesCompanion.insert(
          productId: seed.productIds[3], barcode: '998877'));
      await _serve(0, {0: 1});
      await _openOrder(tester, 0);
      _app(tester).read(posControllerProvider.notifier).setSearchQuery('9988');
      await _until(tester, find.byKey(const Key('catalog_search_results')));
      await _until(tester, _product(3));
      expect(_product(0), findsNothing);
      await _unmount(tester);
    });

    testWidgets('searching looks in every category, and picking clears it',
        (tester) async {
      await _serve(0, {0: 1});
      await _openOrder(tester, 0);
      final app = _app(tester);
      app.read(posControllerProvider.notifier).setSearchQuery('dish 3');
      await _until(tester, find.byKey(const Key('catalog_search_results')));
      await _until(tester, _product(3));
      expect(_product(0), findsNothing);
      await _tap(tester, _product(3));
      expect(app.read(posControllerProvider).searchQuery, isEmpty);
      expect(_row('fresh', 3), findsOneWidget);
      await _unmount(tester);
    });

    testWidgets('the due is the order\'s, with its discount', (tester) async {
      final order = await _serve(0, {0: 2});
      await TableSessionService(db).setOrderDiscount(
          orderId: order,
          type: 'percent',
          value: 10,
          userId: admin.user.id,
          userName: 'admin');
      await _openOrder(tester, 0);
      expect(
          find.descendant(
              of: find.byKey(const Key('restaurant_due')),
              matching: find.textContaining('18.000', findRichText: true)),
          findsOneWidget);
      await _unmount(tester);
    });

    group('a dish with a mandatory size', () {
      late int size;

      /// Dish 1 (15.000): regular (+0) or large (+1.000), and cheese (+0.500).
      Future<void> sized() async {
        size = await db.createModifierGroup(
            name: 'الحجم', type: 'option', minSelect: 1, isRequired: true);
        await db.createModifierItem(groupId: size, name: 'عادي');
        await db.createModifierItem(
            groupId: size, name: 'كبير', extraPrice: 1, sortOrder: 1);
        final extras =
            await db.createModifierGroup(name: 'إضافات', maxSelect: 0);
        await db.createModifierItem(
            groupId: extras, name: 'جبنة', extraPrice: 0.5);
        for (final group in [size, extras]) {
          await db.linkModifierToProduct(
              productId: seed.productIds[1], modifierGroupId: group);
        }
      }

      List<(int, double, double, String?)> cart(WidgetTester tester) => [
            for (final i in _app(tester).read(cartControllerProvider).items)
              (
                seed.productIds.indexOf(i.productId),
                i.quantity,
                i.effectivePrice,
                i.note,
              ),
          ];

      testWidgets('scanned: it asks for the size, and closing the question '
          'adds nothing', (tester) async {
        await sized();
        await _serve(0, {0: 1});
        await _openOrder(tester, 0);
        await _scan(tester, 'FLEET-DISH-1');
        await _until(tester, find.byType(ModifierSelectionDialog));
        Navigator.of(tester.element(find.byType(ModifierSelectionDialog)))
            .pop();
        await _settle(tester);
        expect(cart(tester), [(0, 1.0, 10.0, null)]);
        await _unmount(tester);
      });

      testWidgets('two sizes are two lines on the screen, on the order and in '
          'the kitchen, and nothing asks to drop their texts', (tester) async {
        await sized();
        final order = await _serve(0, {0: 1});
        await _openOrder(tester, 0);
        for (final name in ['كبير', 'عادي']) {
          await _tap(tester, _product(1));
          await _until(tester, find.byType(ModifierSelectionDialog));
          await _tap(tester, find.textContaining(name));
          await _tap(tester, find.text('تأكيد الاختيارات'));
          await _untilGone(tester, find.byType(ModifierSelectionDialog));
        }
        expect(cart(tester), [
          (0, 1.0, 10.0, null),
          (1, 1.0, 16.0, '(الحجم: كبير)'),
          (1, 1.0, 15.0, '(الحجم: عادي)'),
        ]);

        await _tap(tester, find.byKey(const Key('table_save_back')));
        await _untilGone(tester, find.byType(TablePosScreen));
        expect(await TableSessionService(db).effectiveTotal(order), 41);
        expect(await _tickets(), isEmpty);
        await _unmount(tester);
      });
    });

    testWidgets('a scanned carton and a tapped one are the same line, named by '
        'its unit; the order keeps the factor', (tester) async {
      final pieceId = await db.into(db.productUnits).insert(
          ProductUnitsCompanion.insert(
              productId: seed.productIds[0],
              unitName: 'حبة',
              isBaseUnit: const Value(true),
              salePrice: const Value(10)));
      final cartonId = await db
          .into(db.productUnits)
          .insert(ProductUnitsCompanion.insert(
          productId: seed.productIds[0],
          unitName: 'كرتونة',
          barcode: const Value('6251112223334'),
          quantityInBase: const Value(12),
          salePrice: const Value(100)));
      addTearDown(() => (db.delete(db.productUnits)
            ..where((u) => u.id.isIn([pieceId, cartonId])))
          .go());
      final order = await _serve(0, {0: 1});
      await _openOrder(tester, 0);
      await _scan(tester, '6251112223334');
      await _tap(tester, _product(0));
      await _until(tester, find.byType(UnitSelectionDialog));
      await _tap(
          tester,
          find.descendant(
              of: find.byType(UnitSelectionDialog),
              matching: find.text('كرتونة')));
      await _untilGone(tester, find.byType(UnitSelectionDialog));
      expect(
          [
            for (final i in _app(tester).read(cartControllerProvider).items)
              (i.quantity, i.quantityInBase, i.effectivePrice),
          ],
          [(1.0, 1.0, 10.0), (2.0, 12.0, 100.0)]);
      expect(find.textContaining('(كرتونة ×12)'), findsOneWidget);

      await _tap(tester, find.byKey(const Key('table_save_back')));
      await _untilGone(tester, find.byType(TablePosScreen));
      expect([
        for (final r in await db.getTableOrderItems(order))
          (r.quantity, r.unitName, r.quantityInBase),
      ], unorderedEquals([(1.0, null, 1.0), (2.0, 'كرتونة', 12.0)]));
      await _unmount(tester);
    });

    group('a payment left pending', () {
      Future<int> held(double amount) async {
        final order = await _serve(0, {0: 2});
        await TableSessionService(db).reservePayment(
            orderId: order,
            amount: amount,
            userId: admin.user.id,
            userName: 'سامي');
        return order;
      }

      Future<List<TableOrderPayment>> pending(int order) =>
          TableSessionService(db).pendingReservations(order);

      testWidgets('for the whole bill: the floor says who holds how much, and '
          'releases it with a reason', (tester) async {
        final order = await held(20);
        expect(await _status(0), 'paid');
        await _pump(tester, const TablesPicposScreen());
        await _tap(tester, _card(0));
        await _tap(tester, find.byKey(const Key('table_held_resolve')));
        await _until(tester, find.byKey(const Key('held_details')));
        final details = tester
            .widget<Text>(find.byKey(const Key('held_details')))
            .data!;
        expect(details, allOf(contains('20.000'), contains('سامي')));
        expect(_enabled(tester, find.byKey(const Key('held_release'))),
            isFalse);

        await tester.enterText(
            find.byKey(const Key('held_reason')), 'انطفأ الجهاز');
        await _settle(tester);
        await _tap(tester, find.byKey(const Key('held_release')));
        await _untilGone(tester, find.byKey(const Key('table_held_resolve')));

        expect(await pending(order), isEmpty);
        expect(await _status(0), 'occupied');
        expect(await TableSessionService(db).amountDue(order), 20);
        final log = await db.select(db.activityLogs).get();
        expect(log.map((l) => l.description),
            contains(contains('انطفأ الجهاز')));
        await _unmount(tester);
      });

      testWidgets('without the right to cancel there is a notice and no '
          'button', (tester) async {
        final order = await held(5);
        await _openOrder(tester, 0, permissions: [
          PermissionCodes.tablesView,
          PermissionCodes.tablesPosAccess,
          PermissionCodes.tablesAddItems,
        ]);
        await _until(tester, find.byKey(const Key('table_held_payment')));
        expect(find.byKey(const Key('table_held_resolve')), findsNothing);
        expect(await pending(order), hasLength(1));
        await _unmount(tester);
      });

      testWidgets('for a part of the bill: released from the order screen, '
          'which stays', (tester) async {
        final order = await held(5);
        await _openOrder(tester, 0);
        await _tap(tester, find.byKey(const Key('table_held_resolve')));
        await _until(tester, find.byKey(const Key('held_reason')));
        await tester.enterText(find.byKey(const Key('held_reason')), 'سبب');
        await _settle(tester);
        await _tap(tester, find.byKey(const Key('held_release')));
        await _untilGone(tester, find.byKey(const Key('table_held_payment')));
        expect(await pending(order), isEmpty);
        expect(find.byType(TablePosScreen), findsOneWidget);
        await _unmount(tester);
      });

      testWidgets('no pending payment, no notice', (tester) async {
        await _serve(0, {0: 2});
        await _openOrder(tester, 0);
        expect(find.byKey(const Key('table_held_payment')), findsNothing);
        await _unmount(tester);
      });
    });
  });
}