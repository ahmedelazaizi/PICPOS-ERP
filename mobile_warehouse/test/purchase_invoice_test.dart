// T3: purchase invoice from the warehouse phone (users with purchases_create).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'docs_flow_test.dart' show kClerk, openApp, scan, typeQty;
import 'fake_office.dart';
import 'support.dart';

const kBuyer = [...kClerk, 'purchases_create', 'purchases_cost_edit'];

Future<void> openForm(WidgetTester tester, FakeOffice office) async {
  await openApp(tester, office);
  await tester.tap(find.byKey(const Key('doc.purchase')));
  await tester.pumpAndSettle();
}

Future<void> pickSupplier(WidgetTester tester) async {
  await tester.enterText(find.byKey(const Key('pi.supplier.field')), 'alp');
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
  await tester.tap(find.byType(SearchablePicker<WhSupplier>));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Alpha Foods'));
  await tester.pumpAndSettle();
}

Future<void> addMilk(WidgetTester tester, String qty, {String? cost}) async {
  await scan(tester, '6221234567890');
  await typeQty(tester, qty);
  if (cost != null) await tester.enterText(find.byKey(const Key('pil.cost')), cost);
  await tester.pump();
  await tester.tap(find.byKey(const Key('pil.add')));
  await tester.pumpAndSettle();
}

FilledButton submit(WidgetTester tester) => tester.widget<FilledButton>(find.byKey(const Key('pi.submit')));

void main() {
  setUpAll(loadTestFonts);

  testWidgets('purchase cost is prefilled and read-only without cost edit permission', (tester) async {
    await openForm(tester, FakeOffice()..permissions = [...kClerk, 'purchases_create']);
    await scan(tester, '6221234567890');
    await typeQty(tester, '2');
    final cost = tester.widget<TextField>(find.byKey(const Key('pil.cost')));
    expect(cost.readOnly, isTrue);
    expect(cost.controller!.text, '33');
    expect(tester.widget<FilledButton>(find.byKey(const Key('pil.add'))).onPressed, isNotNull);
  });

  testWidgets('the option is hidden without purchases_create; the receipt flow stays', (tester) async {
    await openApp(tester, FakeOffice()..permissions = kClerk);
    expect(find.byKey(const Key('doc.purchase')), findsNothing);
    expect(find.byKey(const Key('doc.receive')), findsOneWidget);
  });

  testWidgets('the option is shown with purchases_create', (tester) async {
    await openApp(tester, FakeOffice()..permissions = kBuyer);
    expect(find.byKey(const Key('doc.purchase')), findsOneWidget);
    expect(find.byKey(const Key('doc.receive')), findsOneWidget);
  });

  testWidgets('validation: supplier, then an item with a cost are needed before the button enables', (tester) async {
    final office = FakeOffice()..permissions = kBuyer;
    await openForm(tester, office);
    expect(submit(tester).onPressed, isNull, reason: 'nothing chosen');
    expect(find.byKey(const Key('pi.noLines')), findsOneWidget);

    await pickSupplier(tester);
    expect(submit(tester).onPressed, isNull, reason: 'no items yet');

    await addMilk(tester, '5'); // cost prefilled from the last cost (33)
    expect(find.byKey(const Key('pi.line.5')), findsOneWidget);
    expect(find.text('Estimated total: ${ltrWrap('165.00')}'), findsOneWidget);
    expect(submit(tester).onPressed, isNotNull, reason: 'warehouse is preselected (only one)');
  });

  testWidgets('a cost is required (no prefill, empty cost keeps the dialog closed)', (tester) async {
    final office = FakeOffice()..permissions = kBuyer;
    office.purchaseItems = [
      {'id': 5, 'code': 'P-1', 'barcode': '6221234567890', 'name': 'Milk 1L', 'trackExpiry': false, 'taxRate': 0},
    ];
    await openForm(tester, office);
    await scan(tester, '6221234567890');
    await typeQty(tester, '2');
    expect(tester.widget<FilledButton>(find.byKey(const Key('pil.add'))).onPressed, isNull);
    await tester.enterText(find.byKey(const Key('pil.cost')), '4.5');
    await tester.pump();
    expect(tester.widget<FilledButton>(find.byKey(const Key('pil.add'))).onPressed, isNotNull);
  });

  testWidgets('an expiry-tracked item needs batch and expiry', (tester) async {
    final office = FakeOffice()..permissions = kBuyer;
    await openForm(tester, office);
    await scan(tester, '6229999999999');
    await typeQty(tester, '3');
    await tester.enterText(find.byKey(const Key('pil.cost')), '2');
    await tester.pump();
    expect(tester.widget<FilledButton>(find.byKey(const Key('pil.add'))).onPressed, isNull);
    await tester.enterText(find.byKey(const Key('pil.batch')), 'B1');
    await tester.enterText(find.byKey(const Key('pil.expiry')), '2027-05-01');
    await tester.pump();
    expect(tester.widget<FilledButton>(find.byKey(const Key('pil.add'))).onPressed, isNotNull);
  });

  testWidgets('submit: one command with its own key, the body the office needs, success screen with the invoice number', (tester) async {
    final office = FakeOffice()..permissions = kBuyer;
    await openForm(tester, office);
    await pickSupplier(tester);
    await addMilk(tester, '5');
    await tester.tap(find.byKey(const Key('pi.submit')));
    await tester.pumpAndSettle();

    expect(office.posts, hasLength(1));
    final p = office.posts.single;
    expect(p.path, '/api/m1/wh/purchase-invoices');
    expect(p.key.length, greaterThanOrEqualTo(8));
    expect(p.body['supplierId'], 3);
    expect(p.body['warehouseId'], 1);
    expect(p.body['paymentType'], 'credit');
    expect((p.body['globalId'] as String).length, greaterThanOrEqualTo(8));
    final line = (p.body['lines'] as List).single as Map;
    expect(line['productId'], 5);
    expect(line['quantity'], '5');
    expect(line['unitCost'], '33');
    expect(find.byKey(const Key('pi.done.title')), findsOneWidget);
    expect(find.byKey(const Key('pi.done.number')), findsOneWidget);
    expect(find.textContaining('PUR-00'), findsOneWidget);
  });

  testWidgets('cash payment sends the chosen safe', (tester) async {
    final office = FakeOffice()..permissions = kBuyer;
    await openForm(tester, office);
    await pickSupplier(tester);
    await addMilk(tester, '1');
    await tester.ensureVisible(find.byKey(const Key('pi.payment')));
    await tester.tap(find.text('Cash'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('pi.safe')));
    await tester.tap(find.byKey(const Key('pi.safe')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Till').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pi.submit')));
    await tester.pumpAndSettle();
    expect(office.posts.single.body['paymentType'], 'cash');
    expect(office.posts.single.body['safeId'], 2);
  });

  testWidgets('offline: nothing reaches the office, the screen says saved (queued in the outbox) and shows no number', (tester) async {
    final office = FakeOffice()..permissions = kBuyer;
    await openForm(tester, office);
    await pickSupplier(tester);
    await addMilk(tester, '2');
    for (final tr in office.transports) {
      tr.failWith = const ApiError(kind: ApiErrorKind.network, code: 'network');
    }
    await tester.tap(find.byKey(const Key('pi.submit')));
    await tester.pumpAndSettle();
    expect(office.posts, isEmpty, reason: 'nothing reached the office');
    expect(find.byKey(const Key('pi.done.saved')), findsOneWidget);
    expect(find.byKey(const Key('pi.done.number')), findsNothing, reason: 'no number until the office answers');
  });

  testWidgets('the office refuses (period closed): the reason is shown and no success screen', (tester) async {
    final office = FakeOffice()
      ..permissions = kBuyer
      ..rejectWith = 'supplier_not_found';
    await openForm(tester, office);
    await pickSupplier(tester);
    await addMilk(tester, '2');
    await tester.tap(find.byKey(const Key('pi.submit')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('rejected.snack')), findsOneWidget);
    expect(find.byKey(const Key('pi.done.title')), findsNothing);
    expect(find.textContaining('Supplier not found'), findsOneWidget);
  });

  testWidgets('from a purchase order: supplier, warehouse and lines are prefilled; cost is left to the order', (tester) async {
    final office = FakeOffice()..permissions = [...kBuyer];
    office.orders = [
      {
        'ref': 'PO1', 'id': 1, 'orderNumber': 'PO-0042', 'status': 'sent', 'warehouseId': 1, 'supplierId': 3, 'supplier': 'Alpha Foods',
        'items': [
          {'itemId': 9, 'productId': 5, 'name': 'Milk 1L', 'barcode': '6221234567890', 'trackExpiry': false, 'ordered': '12', 'received': '4'},
        ],
      },
    ];
    await openForm(tester, office);
    await tester.tap(find.byKey(const Key('pi.fromPo')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pi.po.PO1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pi.line.5')), findsOneWidget);
    expect(find.textContaining('× ${ltrWrap('8')}'), findsOneWidget, reason: 'remaining = 12 - 4');
    expect(submit(tester).onPressed, isNotNull);
    await tester.tap(find.byKey(const Key('pi.submit')));
    await tester.pumpAndSettle();
    final b = office.posts.single.body;
    expect(b['sourcePoRef'], 'PO1');
    expect(b['supplierId'], 3);
    expect((b['lines'] as List).single, isNot(contains('unitCost')), reason: 'the office takes the order cost');
  });
}

/// The phone wraps numbers in LRI/PDI isolates (`ltr()`).
String ltrWrap(String v) => '\u2066$v\u2069';
