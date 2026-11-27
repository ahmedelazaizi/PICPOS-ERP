// P3-ج2 تصحيح: الشاشة القديمة «طلبات البيع» تعرض حوار سبب إلزامي عند الإلغاء
// (`showPicPosCancelDialog`) وتمرّر السبب إلى المستودع. لقطة: D:\qa\screens\p3c2
// عند `P3C2_SNAPSHOTS=1`.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/repositories/i_sales_orders_repository.dart';
import 'package:picpos_erp/domain/repositories/parties_repository.dart';
import 'package:picpos_erp/presentation/screens/sales_orders_screen.dart';

import '../helpers/screenshot_fonts.dart';

final bool _kSnap = Platform.environment['P3C2_SNAPSHOTS'] == '1';

class _Repo implements ISalesOrdersRepository {
  _Repo(this.order);
  final SalesOrderData order;
  final calls = <({String status, String? reason})>[];

  @override
  Stream<List<SalesOrderData>> watchSalesOrders() => Stream.value([order]);

  @override
  Stream<Set<int>> watchSalesOrderIdsWithInvoicedQty() => Stream.value(const {});

  @override
  Future<void> updateSalesOrderStatus(int orderId, String newStatus,
      {String? reason, int? userId}) async {
    calls.add((status: newStatus, reason: reason));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Parties implements IPartiesRepository {
  @override
  Future<Party?> getPartyById(int id) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(loadScreenshotFonts);

  testWidgets('الإلغاء من الشاشة القديمة: الحوار إلزامي والسبب يُمرَّر، والتراجع لا يُلغي', (t) async {
    late SalesOrderData order;
    await t.runAsync(() async {
      final db = AppDatabase.forTesting();
      final wh = (await db.getDefaultWarehouse())!.id;
      final id = await db.createSalesOrder(
        warehouseId: wh,
        orderDate: DateTime(2026, 11, 20),
        items: const [],
      );
      await db.updateSalesOrderStatus(id, 'confirmed');
      order = (await db.getSalesOrderById(id))!;
      await db.close();
    });
    final repo = _Repo(order);
    final key = GlobalKey();
    t.view.physicalSize = const Size(1366, 800);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [
        salesOrdersRepositoryProvider.overrideWithValue(repo),
        partiesRepositoryProvider.overrideWithValue(_Parties()),
      ],
      child: RepaintBoundary(
        key: key,
        child: const MaterialApp(home: SalesOrdersScreen()),
      ),
    ));
    await t.pumpAndSettle();

    await t.tap(find.byType(PopupMenuButton<String>));
    await t.pumpAndSettle();
    await t.tap(find.text('إلغاء').last);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('picpos_doc_cancel_dialog')), findsOneWidget);
    expect(t.widget<FilledButton>(find.byKey(const Key('picpos_doc_cancel_confirm'))).onPressed,
        isNull,
        reason: 'بلا سبب التأكيد معطَّل');
    expect(repo.calls, isEmpty);

    if (_kSnap) {
      await t.pump(const Duration(milliseconds: 400));
      await t.runAsync(() async {
        final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await b.toImage(pixelRatio: 1.0);
        final data = await img.toByteData(format: ui.ImageByteFormat.png);
        final f = File(r'D:\qa\screens\p3c2\old_orders_screen_cancel_reason_dialog_1366.png');
        await f.parent.create(recursive: true);
        await f.writeAsBytes(data!.buffer.asUint8List());
      });
    }

    // التراجع: لا استدعاء.
    await t.tap(find.byKey(const Key('picpos_doc_cancel_back')));
    await t.pumpAndSettle();
    expect(repo.calls, isEmpty);

    await t.tap(find.byType(PopupMenuButton<String>));
    await t.pumpAndSettle();
    await t.tap(find.text('إلغاء').last);
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('picpos_doc_cancel_reason')), 'العميل غيّر رأيه');
    await t.pump();
    await t.tap(find.byKey(const Key('picpos_doc_cancel_confirm')));
    await t.pumpAndSettle();
    expect(repo.calls.single, (status: 'cancelled', reason: 'العميل غيّر رأيه'));
  });
}
