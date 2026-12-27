// حوارُ «تقسيم الفاتورة» بين الأشخاص: RTL، لا فيضان، شبكةٌ أصنافٌ × أشخاص،
// «توزيع بالتساوي»، تحذيرُ غير المُسنَد، مجموعُ الأشخاص = إجماليُّ الطاولة.
// الخدماتُ مزيَّفةٌ (الحوارُ لا يُركَّب مع قاعدةٍ حقيقيّة في اختبارات الويدجت).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart'
    show TableOrder, TableOrderItem, RestaurantTable;
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/models/table_order_totals.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/domain/repositories/i_products_repository.dart';
import 'package:picpos_erp/domain/repositories/restaurant_repository.dart';
import 'package:picpos_erp/services/table_session_service.dart';
import 'package:picpos_erp/presentation/screens/tables/split_bill_persons_dialog.dart';

final _now = DateTime(2026, 11, 1);

TableOrderItem _item(int id, double q, double price) => TableOrderItem(
      id: id,
      tableOrderId: 1,
      productId: id,
      quantity: q,
      unitPrice: price,
      total: q * price,
      taxRate: 0,
      taxAmount: 0,
      addedAt: _now,
      rowVersion: 0,
      quantityInBase: 1,
    );

final _items = [_item(1, 2, 10), _item(2, 3, 4.5), _item(3, 1, 7)];

class _Repo implements IRestaurantRepository {
  @override
  Future<TableOrder?> getActiveOrderForTable(int tableId) async => TableOrder(
        id: 1,
        tableId: tableId,
        status: 'open',
        total: 40.5,
        guestCount: 3,
        discountValue: 0,
        taxEnabled: false,
        taxRate: 0,
        paidAmount: 0,
        openedAt: _now,
        rowVersion: 0,
        serviceRate: 0,
      );
  @override
  Future<List<TableOrderItem>> getTableOrderItems(int orderId) async => _items;
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

class _Session {
  Future<TableOrderTotals> totalsFor(int orderId) async =>
      TableOrderTotals.compute(lines: [
        for (final i in _items)
          TableOrderLine(quantity: i.quantity, unitPrice: i.unitPrice),
      ]);
  // بلا ضريبةٍ ولا خصم: حصّةُ البند = كميّته × سعره، ولا ضريبةَ داخلة.
  Future<TableLineShares> lineShares(int orderId) async => (
        totals: {for (final i in _items) i.id: i.quantity * i.unitPrice},
        includedTaxes: <int, double>{},
      );
}

class _ProductRepo {
  Future<dynamic> getProductById(int id) async => null;
}

RestaurantTable _table() => RestaurantTable(
      id: 1,
      sectionId: 1,
      name: 'T1',
      capacity: 4,
      status: 'occupied',
      x: 0,
      y: 0,
      shape: 'square',
      lastStatusAt: _now,
      isActive: true,
      createdAt: _now,
      rowVersion: 0,
      rotation: 0,
    );

Future<void> _pump(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      tableSessionServiceProvider.overrideWithValue(_FakeSession()),
      productRepositoryProvider.overrideWithValue(_FakeProducts()),
    ],
    child: MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (ctx) => TextButton(
            onPressed: () => showDialog<bool>(
              context: ctx,
              builder: (_) => SplitBillPersonsDialog(
                  sourceTable: _table(), restaurantRepo: _Repo()),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

// أنواعُ المزوّدات الحقيقيّة تُزيَّف بـnoSuchMethod فتُطابق الأعضاء المستعملة.
class _FakeSession implements TableSessionService {
  @override
  dynamic noSuchMethod(Invocation i) {
    final s = _Session();
    switch (i.memberName) {
      case #totalsFor:
        return s.totalsFor(i.positionalArguments.first as int);
      case #lineShares:
        return s.lineShares(i.positionalArguments.first as int);
    }
    return null;
  }
}

class _FakeProducts implements IProductRepository {
  @override
  dynamic noSuchMethod(Invocation i) {
    if (i.memberName == #getProductById) return Future<ProductEntity?>.value(null);
    return null;
  }
}

void main() {
  for (final size in const [Size(1024, 768), Size(1366, 768), Size(1920, 1080)]) {
    testWidgets('يُرسَم بلا فيضان عند ${size.width.toInt()} وRTL', (tester) async {
      await _pump(tester, size);
      expect(tester.takeException(), isNull);
      final dir = Directionality.of(tester.element(find.byType(AlertDialog)));
      expect(dir, TextDirection.rtl);
      expect(find.byKey(const Key('split_persons_count')), findsOneWidget);
    });
  }

  testWidgets('إسنادٌ يدويٌّ وتحذيرُ غير المُسنَد ثم توزيعٌ بالتساوي', (tester) async {
    await _pump(tester, const Size(1366, 768));
    // مبدئيّاً: ٣ أشخاص (guestCount) وكلُّ شيءٍ غيرُ مُسنَد.
    expect(find.text('3'), findsWidgets);
    expect(find.byKey(const Key('split_unassigned_warning')), findsOneWidget);
    expect(tester.widget<ElevatedButton>(find.byKey(const Key('split_confirm'))).onPressed,
        isNull);

    // بندٌ ١ (كميّة 2): واحدةٌ للشخص ٠.
    await tester.tap(find.byKey(const Key('split_inc_1_0')));
    await tester.pump();
    expect(tester.widget<Text>(find.byKey(const Key('split_qty_1_0'))).data, '1');

    await tester.tap(find.byKey(const Key('split_distribute_evenly')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('split_unassigned_warning')), findsNothing);
    expect(tester.widget<ElevatedButton>(find.byKey(const Key('split_confirm'))).onPressed,
        isNotNull);

    // مجموعُ الأشخاص = إجماليُّ الطاولة (2*10 + 3*4.5 + 7 = 40.5).
    var sum = 0.0;
    for (var p = 0; p < 3; p++) {
      sum += double.parse(tester
          .widget<Text>(find.byKey(Key('split_total_value_$p')))
          .data!);
    }
    expect(sum, closeTo(40.5, 0.0015));
    expect(tester.widget<Text>(find.byKey(const Key('split_table_total'))).data,
        '40.500');
    expect(tester.takeException(), isNull);
  });

  testWidgets('عددُ الأشخاص يقف عند 2 و12', (tester) async {
    await _pump(tester, const Size(1366, 768));
    for (var i = 0; i < 12; i++) {
      await tester.tap(find.byKey(const Key('split_persons_plus')));
      await tester.pump();
    }
    expect(tester.widget<Text>(find.byKey(const Key('split_persons_count'))).data,
        '12');
    for (var i = 0; i < 15; i++) {
      await tester.tap(find.byKey(const Key('split_persons_minus')));
      await tester.pump();
    }
    expect(tester.widget<Text>(find.byKey(const Key('split_persons_count'))).data,
        '2');
    expect(tester.takeException(), isNull);
  });
}
