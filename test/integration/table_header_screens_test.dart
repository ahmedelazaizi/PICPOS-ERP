// The head of the table order, the merge confirmation and bookings on the two
// table screens of a main/standalone device, with a real database.
//
// SB8_SHOTS=<folder> also saves what each scene looks like at 1366x768 and
// 1100x700.
@Timeout(Duration(minutes: 8))
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/table_desk_providers.dart';
import 'package:picpos_erp/domain/models/table_actions.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/presentation/pos/providers/table_cart_loader.dart';
import 'package:picpos_erp/presentation/pos/screens/pos_table_service_screen.dart';
import 'package:picpos_erp/presentation/screens/tables/floor_plan_designer.dart';
import 'package:picpos_erp/presentation/screens/tables_screen.dart'
    show billCustomerLine;
import 'package:picpos_erp/presentation/tables_picpos/screens/tables_picpos_screen.dart';
import 'package:picpos_erp/presentation/tables_picpos/widgets/table_floor_card.dart';
import 'package:picpos_erp/presentation/tables_picpos/widgets/table_session_panel.dart';
import 'package:picpos_erp/services/table_booking_service.dart';
import 'package:picpos_erp/services/table_session_meta_service.dart';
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

/// What the screens' booking clock says.
late DateTime clock;

final _frame = GlobalKey();

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _until(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 200; i++) {
    if (finder.evaluate().isNotEmpty) return;
    await tester.pump(const Duration(milliseconds: 50));
  }
  fail('never appeared: $finder');
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await _until(tester, finder);
  await tester.ensureVisible(finder.last);
  await tester.tap(finder.last);
  await _settle(tester);
}

Future<void> _pump(WidgetTester tester, Widget home,
    {Size size = const Size(1366, 768), bool v2 = true}) async {
  await tester.binding.setSurfaceSize(size);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    key: UniqueKey(),
    overrides: [
      databaseProvider.overrideWithValue(db),
      authProvider.overrideWith(() => _SignedIn(admin)),
      currentUserPermissionsProvider.overrideWith((ref) async => ['*']),
      tableBookingClockProvider.overrideWithValue(() => clock),
      if (!v2) tablesHostV2Provider.overrideWith((ref) async => false),
    ],
    child: RepaintBoundary(
      key: _frame,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(fontFamily: 'Cairo'),
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: home,
      ),
    ),
  ));
  await _settle(tester);
}

Future<void> _unmount(WidgetTester tester) async {
  await _settle(tester);
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(milliseconds: 200));
}

/// Saves the frame as `<name>.png` when SB8_SHOTS names a folder.
Future<void> _shot(String name) async {
  final folder = Platform.environment['SB8_SHOTS'] ?? '';
  if (folder.isEmpty) return;
  final boundary =
      _frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = await boundary.toImage();
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  Directory(folder).createSync(recursive: true);
  File('$folder/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
}

Finder _card(int index) =>
    find.byKey(ValueKey('table_floor_card_${seed.tableIds[index]}'));
Finder _action(TableAction action) =>
    find.byKey(TableSessionPanel.actionKey(action));

Future<int> _serve(int index, Map<int, double> dishes) async {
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
  return order;
}

Future<TableOrder> _order(int id) =>
    (db.select(db.tableOrders)..where((o) => o.id.equals(id))).getSingle();

Future<int> _parties() async => (await db.select(db.parties).get()).length;

Future<void> _openOrder(WidgetTester tester, int index,
    {Size size = const Size(1366, 768), bool v2 = true}) async {
  await _pump(tester, const TablesPicposScreen(), size: size, v2: v2);
  await _tap(tester, _card(index));
  await _tap(tester, _action(TableAction.addItems));
  await _until(tester, find.byType(TablePosScreen));
  await _until(tester, find.byKey(const Key('table_send_kitchen')));
  await _settle(tester);
}

String _subtitle(WidgetTester tester) => tester
    .widget<Text>(find.byKey(const Key('table_order_subtitle')))
    .textSpan!
    .toPlainText();

Future<int> _book(int index, DateTime start, {String name = 'أحمد'}) async {
  await TableBookingService(db, now: () => clock).book(
    TableBookingDraft(
        tableId: seed.tableIds[index],
        guestName: name,
        guestCount: 4,
        startsAt: start,
        durationMin: 90,
        phone: '0790001122'),
    userId: admin.user.id,
    userName: 'admin',
  );
  return (await db.select(db.tableBookings).get()).last.id;
}

String _shownStatus(WidgetTester tester, int index) => tester
    .widget<TableFloorCard>(_card(index))
    .table
    .status;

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
    clock = DateTime(2030, 5, 20, 18, 30);
    final user = (await db.select(db.users).get()).first;
    final roles = await db.select(db.roles).get();
    admin = UserWithRole(
        user: user, role: roles.where((r) => r.id == user.roleId).firstOrNull);
  });
  tearDown(() =>
      db.close().timeout(const Duration(seconds: 10), onTimeout: () {}));

  testWidgets('six guests on a table of four: a warning, then six are saved '
      'and shown', (tester) async {
    final order = await _serve(0, {0: 1});
    await _openOrder(tester, 0);
    expect(_subtitle(tester), contains('جلسة ${(await _order(order)).sessionNo}'));

    await _tap(tester, find.byKey(const Key('table_order_guests')));
    expect(find.byKey(const Key('guests_over_capacity')), findsNothing);
    for (var i = 0; i < 3; i++) {
      await _tap(tester, find.byKey(const Key('guests_plus')));
    }
    expect(find.text('العدد 6 يتجاوز سعة الطاولة (4).'), findsOneWidget);
    expect(find.text('اعتماد رغم تجاوز السعة'), findsOneWidget);
    expect((await _order(order)).guestCount, 3);
    await _shot('guests_1366x768');
    await _tap(tester, find.byKey(const Key('guests_save')));

    expect((await _order(order)).guestCount, 6);
    expect(_subtitle(tester), contains('6 ضيوف (السعة 4)'));
    await _shot('order_1366x768');
    await _unmount(tester);
  });

  testWidgets('a name typed for the customer stays on the order after leaving, '
      'reaches the cart that is invoiced, and makes no party', (tester) async {
    final order = await _serve(0, {0: 1});
    final parties = await _parties();
    await _openOrder(tester, 0, size: const Size(1100, 700));

    await _tap(tester, find.byKey(const Key('table_order_customer')));
    await _tap(tester, find.text('اسم نصي يُطبع على الفاتورة فقط'));
    await tester.enterText(
        find.byKey(const Key('picpos_pos_one_time_name')), 'أبو سامي');
    await _tap(tester, find.widgetWithText(FilledButton, 'حفظ'));
    expect((await _order(order)).customerName, 'أبو سامي');
    expect(_subtitle(tester), contains('أبو سامي'));
    await _shot('order_1100x700');
    await _tap(tester, find.byKey(const Key('table_order_back')));
    await _shot('floor_session_1100x700');
    expect(find.byKey(const Key('table_panel_customer')), findsOneWidget);

    await _tap(tester, _action(TableAction.addItems));
    await _until(tester, find.byType(TablePosScreen));
    await _settle(tester);
    expect(_subtitle(tester), contains('أبو سامي'));
    final app =
        ProviderScope.containerOf(tester.element(find.byType(TablePosScreen)));
    await fillCartFromTableOrder(app.read,
        order: await _order(order), rows: await db.getTableOrderItems(order));
    final cart = app.read(cartControllerProvider);
    expect([cart.adhocCustomerName, cart.selectedCustomerId],
        ['أبو سامي', null]);
    expect(await _parties(), parties);
    expect(billCustomerLine('T1', 'أبو سامي'), 'T1 · أبو سامي');

    await _tap(tester, find.byKey(const Key('table_order_customer')));
    await _tap(tester, find.widgetWithText(PopupMenuItem<Future<void> Function()>, 'عميل نقدي'));
    expect((await _order(order)).customerName, isNull);
    await _unmount(tester);
  });

  testWidgets('a registered customer on the order is chosen when it opens, and '
      'its lines keep their price', (tester) async {
    final order = await _serve(0, {0: 2});
    final party = await db.into(db.parties).insert(PartiesCompanion.insert(
        name: 'شركة النور', priceLevel: const Value('wholesale')));
    await (db.update(db.products)
          ..where((p) => p.id.equals(seed.productIds[0])))
        .write(const ProductsCompanion(wholesalePrice: Value(7)));
    await TableSessionMetaService(db).setCustomer(
        orderId: order, customerId: party, userId: 1, userName: 'admin');

    await _openOrder(tester, 0);

    expect(_subtitle(tester), contains('شركة النور'));
    final cart = ProviderScope.containerOf(
            tester.element(find.byType(TablePosScreen)))
        .read(cartControllerProvider);
    expect([cart.selectedCustomerId, cart.priceLevel, cart.total],
        [party, 'wholesale', 20.0]);
    await _unmount(tester);
  });

  testWidgets('merging shows both totals, what is paid and what is left before '
      'it is confirmed', (tester) async {
    final source = await _serve(0, {0: 1, 1: 1});
    final invoice = await db.into(db.salesInvoices).insert(
        SalesInvoicesCompanion.insert(
            invoiceNumber: 'PART-1',
            warehouseId: (await db.select(db.warehouses).get()).first.id,
            userId: admin.user.id,
            invoiceDate: clock));
    await TableSessionService(db)
        .recordPayment(orderId: source, invoiceId: invoice, amount: 10);
    final target = await _serve(1, {2: 1});
    await _pump(tester, const TablesPicposScreen());
    await _tap(tester, _card(0));
    await _tap(tester, _action(TableAction.merge));
    await _tap(tester, find.widgetWithText(ListTile, 'T2'));

    expect(find.text('T1: الإجمالي 25.000 · المدفوع 10.000 · المتبقي 15.000'),
        findsOneWidget);
    expect(find.text('T2: الإجمالي 2.000 · المدفوع 0.000 · المتبقي 2.000'),
        findsOneWidget);
    await _shot('merge_1366x768');
    await _tap(tester, find.byKey(const Key('merge-confirm-button')));

    final merged = await _order(target);
    expect(merged.paidAmount, 10);
    expect(await TableSessionService(db).amountDue(target), 17);
    await _unmount(tester);
  });

  testWidgets('cancelling what reached the kitchen needs a reason, and keeps '
      'it', (tester) async {
    final order = await _serve(0, {0: 1});
    await db.createWorkOrder(
      orderNumber: await db.generateWorkOrderNumber(),
      tableOrderId: order,
      items: [
        WorkOrderItemData(
            productId: seed.productIds[0], productName: 'x', quantity: 1),
      ],
    );
    await _pump(tester, const TablesPicposScreen());
    await _tap(tester, _card(0));
    await _tap(tester, _action(TableAction.cancelOrder));
    final confirm = find.byKey(const Key('table_reason_confirm'));
    expect(tester.widget<ElevatedButton>(confirm).enabled, isFalse);
    await tester.enterText(find.byKey(const Key('table_reason')), 'غادر الضيوف');
    await _settle(tester);
    await _tap(tester, confirm);

    final cancelled = await _order(order);
    expect([cancelled.status, cancelled.cancelReason],
        ['cancelled', 'غادر الضيوف']);
    await _unmount(tester);
  });

  testWidgets('booked for 19:00 for 90 minutes: reserved from 19:00 until '
      '20:30, free before and after', (tester) async {
    await _book(0, DateTime(2030, 5, 20, 19));
    for (final (at, status) in [
      (DateTime(2030, 5, 20, 18, 59), 'available'),
      (DateTime(2030, 5, 20, 19), 'reserved'),
      (DateTime(2030, 5, 20, 20, 29), 'reserved'),
      (DateTime(2030, 5, 20, 20, 30), 'available'),
    ]) {
      clock = at;
      await _pump(tester, const TablesPicposScreen());
      expect(_shownStatus(tester, 0), status, reason: '$at');
      expect(_shownStatus(tester, 1), 'available');
    }
    clock = DateTime(2030, 5, 20, 19, 30);
    await _pump(tester, const TablesPicposScreen());
    await _tap(tester, find.byKey(const Key('tables_toggle_map')));
    expect(
        find.descendant(
            of: find.byType(FloorPlanDesigner), matching: find.text('محجوزة')),
        findsOneWidget);
    // Shown, never written: no table is left reserved when its time is over.
    expect(
        (await db.select(db.restaurantTables).get()).map((t) => t.status).toSet(),
        {'available'});
    await _unmount(tester);
  });

  testWidgets('a booking is taken from the floor; a second one over it is '
      'refused inside the dialog; the guests are seated once', (tester) async {
    await _pump(tester, const TablesPicposScreen());
    await _tap(tester, _card(0));
    Future<void> fill(String name) async {
      await _tap(tester, find.byKey(const Key('table_action_book')));
      await tester.enterText(find.byKey(const Key('booking_name')), name);
      await _settle(tester);
    }

    await fill('أحمد');
    await _shot('booking_1366x768');
    await _tap(tester, find.byKey(const Key('booking_save')));
    var booking = (await db.select(db.tableBookings).get()).single;
    expect([booking.guestName, booking.guestCount, booking.durationMin],
        ['أحمد', 4, 90]);
    expect(booking.startsAt, DateTime(2030, 5, 20, 18, 45));

    await fill('سعاد');
    await _tap(tester, find.byKey(const Key('booking_save')));
    expect(find.byKey(const Key('booking_refusal')), findsOneWidget);
    expect(find.textContaining('باسم أحمد'), findsWidgets);
    await _shot('booking_refused_1366x768');
    await _tap(tester, find.widgetWithText(TextButton, 'إلغاء'));
    expect(await db.select(db.tableBookings).get(), hasLength(1));

    clock = DateTime(2030, 5, 20, 18, 50);
    await _pump(tester, const TablesPicposScreen());
    await _tap(tester, _card(0));
    expect(_shownStatus(tester, 0), 'reserved');
    expect(_action(TableAction.open), findsNothing);
    await _shot('floor_reserved_1366x768');
    await _tap(tester, find.byKey(Key('booking_seat_${booking.id}')));

    final order = (await db.getActiveOrderForTable(seed.tableIds[0]))!;
    booking = (await db.select(db.tableBookings).get()).single;
    expect([booking.status, booking.tableOrderId], ['seated', order.id]);
    expect([order.guestCount, order.customerName], [4, 'أحمد']);
    expect(_shownStatus(tester, 0), 'occupied');
    await _unmount(tester);
  });

  testWidgets('a booking is cancelled with a reason from its menu; no-show is '
      'offered only after its time began', (tester) async {
    final id = await _book(0, DateTime(2030, 5, 20, 19));
    await _pump(tester, const TablesPicposScreen(),
        size: const Size(1100, 700));
    await _tap(tester, _card(0));
    await _shot('floor_booking_1100x700');
    await _tap(tester, find.byKey(Key('booking_more_$id')));
    expect(find.text('لم يحضر الضيف'), findsNothing);
    await _tap(tester, find.text('إلغاء الحجز'));
    await tester.enterText(find.byKey(const Key('table_reason')), 'اعتذر');
    await _settle(tester);
    await _tap(tester, find.byKey(const Key('table_reason_confirm')));

    final booking = (await db.select(db.tableBookings).get()).single;
    expect([booking.status, booking.cancelReason], ['cancelled', 'اعتذر']);
    expect(find.byKey(const Key('table_bookings')), findsNothing);
    await _unmount(tester);
  });

  testWidgets('a main that does not know these commands: no guest or booking '
      'button, and the reservation is not shown', (tester) async {
    await _serve(0, {0: 1});
    await _book(1, clock.subtract(const Duration(minutes: 5)));
    await _openOrder(tester, 0, v2: false);
    expect(find.byKey(const Key('table_order_guests')), findsNothing);
    expect(find.byKey(const Key('table_order_customer')), findsOneWidget);
    await _tap(tester, find.byKey(const Key('table_order_back')));

    await _tap(tester, _card(1));
    expect(find.byKey(const Key('table_action_book')), findsNothing);
    expect(find.byKey(const Key('table_bookings')), findsNothing);
    expect(_shownStatus(tester, 1), 'available');
    await _unmount(tester);
  });
}
