// P3-ج3 (قرار المالك 2026-11-26): الطلبُ الملغى الذي فُوتر بعضُه يُعرض «مفوتر
// جزئياً» (تسميةُ عرضٍ مشتقّة) والملغى بلا مفوتر «ملغى»، في النموذج النقيّ
// وقائمةِ الطلبات القديمة؛ وزرُّ «تحويل إلى فاتورة» في القائمة للمعتمد فقط.
// لقطات 1366 إلى D:\qa\screens\p3c3 عند `P3C3_SNAPSHOTS=1`.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/models/sales_document_line.dart';
import 'package:picpos_erp/domain/models/sales_order_draft.dart';
import 'package:picpos_erp/domain/repositories/i_sales_orders_repository.dart';
import 'package:picpos_erp/domain/repositories/parties_repository.dart';
import 'package:picpos_erp/presentation/sales_orders_picpos/sales_order_form_picpos.dart';
import 'package:picpos_erp/presentation/screens/sales_orders_screen.dart';

import '../helpers/sales_doc_fakes.dart';
import '../helpers/sales_doc_form_harness.dart';
import '../scenarios/scenario_world.dart';

final bool _kSnap = Platform.environment['P3C3_SNAPSHOTS'] == '1';
const _kDir = r'D:\qa\screens\p3c3';

Future<void> _shot(WidgetTester t, GlobalKey key, String name) async {
  if (!_kSnap) return;
  await t.pump(const Duration(milliseconds: 400));
  await t.runAsync(() async {
    final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 1.0);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    final f = File('$_kDir\\$name.png');
    await f.parent.create(recursive: true);
    await f.writeAsBytes(data!.buffer.asUint8List());
  });
}

// ───────────────────────── النموذج النقيّ ─────────────────────────

SalesOrderDraft _cancelled({required bool invoiced}) {
  final base = sampleDocLines();
  return SalesOrderDraft(
    id: 3,
    orderNumber: 'SO-00003',
    orderDate: DateTime(2026, 11, 15),
    customerId: 7,
    warehouseId: 2,
    currencyId: 1,
    paymentMethod: 'credit',
    status: 'cancelled',
    cancelReason: 'العميل اكتفى بما فُوتر',
    convertedToInvoiceId: invoiced ? 900 : null,
    lines: [
      for (var i = 0; i < base.length; i++)
        SalesDocumentLine(
          productId: base[i].productId,
          productName: base[i].productName,
          sku: base[i].sku,
          quantity: base[i].quantity,
          unitPrice: base[i].unitPrice,
          unitName: base[i].unitName,
          discountPercent: base[i].discountPercent,
          taxRate: base[i].taxRate,
          lineId: 100 + i,
          convertedQty: invoiced && i == 0 ? 8 : 0,
        ),
    ],
  );
}

// ───────────────────────── القائمة القديمة ─────────────────────────

class _Repo implements ISalesOrdersRepository {
  _Repo(this.orders, this.invoicedIds);
  final List<SalesOrderData> orders;
  final Set<int> invoicedIds;

  @override
  Stream<List<SalesOrderData>> watchSalesOrders() => Stream.value(orders);

  @override
  Stream<List<SalesOrderData>> watchSalesOrdersByStatus(String status) =>
      Stream.value([for (final o in orders) if (o.status == status) o]);

  @override
  Stream<Set<int>> watchSalesOrderIdsWithInvoicedQty() =>
      Stream.value(invoicedIds);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Parties implements IPartiesRepository {
  @override
  Future<Party?> getPartyById(int id) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

typedef _Seed = ({
  int partial,
  int plain,
  int draft,
  int confirmed,
  List<SalesOrderData> orders,
  Set<int> invoiced,
});

/// قاعدةٌ حقيقية: ملغى مفوترٌ جزئياً، وملغى بلا مفوتر، ومسودة، ومعتمد.
Future<_Seed> _seed() async {
  final w = await ScenarioWorld.create();
  try {
    final c = await w.addCustomer('عميل لقطة');
    final p = await w.addProduct('SNAP', cost: 60, stock: 100);
    Future<int> mk(double q) => w.db.createSalesOrder(
          customerId: c,
          warehouseId: w.warehouseId,
          orderDate: DateTime(2026, 11, 20),
          userId: w.userId,
          items: [
            SalesOrderItemsCompanion.insert(
                orderId: 0,
                productId: p,
                quantity: q,
                unitPrice: 100,
                total: q * 100),
          ],
        );
    final partial = await mk(10);
    await w.db.updateSalesOrderStatus(partial, 'confirmed');
    final item = (await w.db.getSalesOrderItems(partial)).single;
    await w.db.convertSalesOrderToInvoice(partial, lines: {item.id: 4});
    await w.db.cancelSalesOrder(partial, reason: 'العميل اكتفى بـ4');
    final plain = await mk(5);
    await w.db.cancelSalesOrder(plain, reason: 'طلب العميل');
    final draft = await mk(3);
    final confirmed = await mk(2);
    await w.db.updateSalesOrderStatus(confirmed, 'confirmed');
    final orders = [
      for (final id in [partial, plain, draft, confirmed])
        (await w.db.getSalesOrderById(id))!,
    ];
    final invoiced = await w.db.watchSalesOrderIdsWithInvoicedQty().first;
    return (
      partial: partial,
      plain: plain,
      draft: draft,
      confirmed: confirmed,
      orders: orders,
      invoiced: invoiced,
    );
  } finally {
    await w.dispose();
  }
}

void main() {
  setUpAll(loadDocFonts);

  group('النموذج النقيّ', () {
    for (final invoiced in [true, false]) {
      testWidgets(
          invoiced
              ? 'ملغى مفوترٌ جزئياً ⇒ الشارة «مفوتر جزئياً» وبطاقةُ التحويل والبانر'
              : 'ملغى بلا مفوتر ⇒ «ملغى»', (t) async {
        final of = <String>[];
        await pumpDocForm(
            t,
            SalesOrderFormPicpos(
              repository: FakeOrderRepo(),
              lookups: kDocLookups,
              initial: _cancelled(invoiced: invoiced),
            ),
            width: 1166,
            height: 900,
            overflows: of);
        await t.pumpAndSettle();
        final chip = find.byKey(const Key('so_status_chip'));
        expect(
            find.descendant(
                of: chip,
                matching: find.text(invoiced ? 'مفوتر جزئياً' : 'ملغى')),
            findsOneWidget);
        expect(
            find.descendant(
                of: chip,
                matching: find.text(invoiced ? 'ملغى' : 'مفوتر جزئياً')),
            findsNothing);
        expect(find.byKey(const Key('so_cancel_banner')), findsOneWidget);
        expect(of, isEmpty, reason: of.join('\n'));
        await _shot(
            t,
            kDocRootShot,
            invoiced
                ? 'order_cancelled_partially_invoiced_form_1366'
                : 'order_cancelled_no_invoice_form_1366');
      });
    }
  });

  group('قائمة الطلبات القديمة', () {
    late _Seed seed;
    Future<GlobalKey> pump(WidgetTester t, List<SalesOrderData> orders) async {
      final key = GlobalKey();
      t.view.physicalSize = const Size(1366, 800);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);
      await t.pumpWidget(ProviderScope(
        overrides: [
          salesOrdersRepositoryProvider
              .overrideWithValue(_Repo(orders, seed.invoiced)),
          partiesRepositoryProvider.overrideWithValue(_Parties()),
        ],
        child: RepaintBoundary(
          key: key,
          child: const MaterialApp(home: SalesOrdersScreen()),
        ),
      ));
      await t.pumpAndSettle();
      return key;
    }

    SalesOrderData byId(int id) => seed.orders.firstWhere((o) => o.id == id);

    testWidgets(
        'تحت فلتر «ملغي»: المفوترُ جزئياً بشارة «مفوتر جزئياً» والآخر «ملغي»',
        (t) async {
      await t.runAsync(() async => seed = await _seed());
      expect(seed.invoiced, {seed.partial});
      final key = await pump(t, [byId(seed.partial), byId(seed.plain)]);
      await t.tap(find.widgetWithText(FilterChip, 'ملغي'));
      await t.pumpAndSettle();

      expect(find.text('مفوتر جزئياً'), findsOneWidget);
      // «ملغي»: شريحةُ الفلتر + شارةُ الطلب الذي بلا مفوتر فقط.
      expect(find.text('ملغي'), findsNWidgets(2));
      expect(find.text(byId(seed.partial).orderNumber), findsOneWidget,
          reason: 'لا يضيع من فلتر «ملغي»');
      expect(find.text(byId(seed.plain).orderNumber), findsOneWidget);
      await _shot(t, key, 'old_orders_list_cancelled_filter_1366');
    });

    testWidgets('زرُّ «تحويل إلى فاتورة»: للمعتمد فقط، لا للمسودة', (t) async {
      await t.runAsync(() async => seed = await _seed());
      await pump(t, [byId(seed.draft)]);
      await t.tap(find.byType(PopupMenuButton<String>));
      await t.pumpAndSettle();
      expect(find.text('تأكيد'), findsOneWidget);
      expect(find.text('تحويل إلى فاتورة'), findsNothing);
    });

    testWidgets('المعتمد يظهر له «تحويل إلى فاتورة»', (t) async {
      await t.runAsync(() async => seed = await _seed());
      await pump(t, [byId(seed.confirmed)]);
      await t.tap(find.byType(PopupMenuButton<String>));
      await t.pumpAndSettle();
      expect(find.text('تحويل إلى فاتورة'), findsOneWidget);
    });
  });
}
