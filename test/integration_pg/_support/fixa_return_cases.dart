// FIX-A (ث-1): مرتجعُ جهازٍ فرعيّ لفاتورة «عميل نقدي» مقرَّبة (114.070 قُبض
// منها 114.050) يُقبل على الرئيسي، وما يُرفض من الآجل يُرفض بـ422 لا 500.
// الحالاتُ نفسُها على SQLite (`test/integration/fixa_rounded_walk_in_return_test.dart`)
// وPostgreSQL (`test/integration_pg/fixa_rounded_walk_in_return_pg_test.dart`).
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';
import 'package:picpos_erp/services/api/api_sales_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:shelf/shelf.dart';

void defineRoundedWalkInReturnCases({
  required Future<AppDatabase> Function() open,
  required Future<void> Function() close,
}) {
  late AppDatabase db;
  late ApiSalesHandler handler;
  late SalesInvoiceData original;
  late int productId;
  late int warehouseId;
  late int drawerId;
  late int cashId;
  late int userId;

  setUp(() async {
    DiagnosticLogger.enableTestMode();
    db = await open();
    await db.syncDefaultAccounts();
    await db.ensureSystemCashParties();
    await db.setSetting('pos_default_tax_rate', '0');
    await db.setSetting('pos_total_rounding', '1');
    cashId = (await db.systemPartyId(kSystemRoleCashCustomer))!;
    final warehouse = (await db.getDefaultWarehouse())!;
    warehouseId = warehouse.id;
    userId = (await db.select(db.users).get())
        .firstWhere((u) => u.username == 'admin')
        .id;
    // بذرةُ PostgreSQL تضع «صندوق الكاشير» افتراضياً على الفرع نفسِه: درجُ
    // الاختبار هو الافتراضيُّ الوحيد، فالقبضُ والردُّ عليه في القاعدتين.
    await (db.update(db.safes)..where((s) => s.safeType.equals('cash')))
        .write(const SafesCompanion(isDefault: Value(false)));
    drawerId = await db.into(db.safes).insert(SafesCompanion.insert(
        name: 'FIXA drawer',
        safeType: const Value('cash'),
        isDefault: const Value(true),
        branchId: Value(warehouse.branchId), // درجُ الفرع: منه يُصرف المرتجع
        balance: const Value(1000)));
    await db.into(db.shifts).insert(ShiftsCompanion.insert(
        startTime: DateTime.now(),
        userId: userId,
        branchId: Value(warehouse.branchId),
        status: 'open'));
    productId = await db.insertProduct(ProductsCompanion.insert(
        code: 'FIXA-R',
        name: 'صنف',
        salePrice: const Value(114.07),
        trackInventory: const Value(false)));

    final container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)]);
    addTearDown(container.dispose);
    final sold = await container
        .read(completeSaleUseCaseProvider)
        .execute(SaleRequest(
          items: [
            CartItemEntity(
                productId: productId,
                productName: 'صنف',
                productCode: 'FIXA-R',
                quantity: 1,
                unitPrice: 114.07),
          ],
          warehouseId: warehouseId,
          userId: userId,
          paymentMethod: 'cash',
          paidAmount: 114.05,
          cashSafeId: drawerId,
          taxEnabled: false,
        ));
    expect(sold.errorMessage, isNull);
    original = await (db.select(db.salesInvoices)
          ..where((s) => s.id.equals(sold.invoiceId!)))
        .getSingle();
    expect(original.customerId, cashId);
    expect(original.roundingAdjustment, 0.02);
    handler = ApiSalesHandler(db, {});
  });

  tearDown(() => close());

  Request req(String path, Map<String, dynamic> body) => Request(
        'POST',
        Uri.parse('http://localhost/api/sales/$path'),
        body: jsonEncode(body),
        headers: {'Content-Type': 'application/json'},
        context: {ApiUserCtx.userIdKey: userId},
      );

  /// ما يرسله `processSalesReturn` على الجهاز الفرعي: الردُّ = المقبوض فعلاً.
  Map<String, dynamic> returnBody(String gid, {required double paid}) => {
        'globalId': gid,
        'originalInvoiceId': original.id,
        'originalInvoiceGlobalId': original.globalId,
        'isFullReturn': true,
        'customerId': original.customerId,
        'warehouseId': warehouseId,
        'userId': userId,
        'subtotal': 114.07,
        'discount': 0,
        'tax': 0,
        'total': 114.07,
        'paid': paid,
        'paymentMethod': 'cash',
        'items': [
          {
            'productId': productId,
            'quantity': 1,
            'unitPrice': 114.07,
            'discount': 0,
            'total': 114.07,
          },
        ],
      };

  Future<void> expectBalancedRefund() async {
    final ret = await (db.select(db.salesInvoices)
          ..where((s) => s.saleType.equals('return')))
        .getSingle();
    expect(ret.total, 114.07);
    expect(ret.paid, 114.05);
    final drawer = await (db.select(db.safes)
          ..where((s) => s.id.equals(drawerId)))
        .getSingle();
    expect(drawer.balance, 1000, reason: 'دخل 114.050 وخرج 114.050');
    final party = await (db.select(db.parties)
          ..where((p) => p.id.equals(cashId)))
        .getSingle();
    expect(party.balance, 0);
    final lines = await db.select(db.journalEntryLines).get();
    expect(
        lines.fold<double>(0, (s, l) => s + l.debit - l.credit).abs() < 0.0005,
        isTrue);
  }

  test('POST /api/sales/return للفاتورة المقرَّبة يُقبل (كان 500)', () async {
    final response = await handler.postSalesReturn(
        req('return', returnBody('fixa-ret-1', paid: 114.05)));
    expect(response.statusCode, 200, reason: await response.readAsString());
    await expectBalancedRefund();
  });

  test('شقُّ المردود في POST /api/sales/exchange للفاتورة المقرَّبة يُقبل',
      () async {
    final response = await handler.postSalesExchange(req('exchange', {
      'exchangeKey': 'fixa-ex-1',
      'originalInvoiceId': original.id,
      'originalInvoiceGlobalId': original.globalId,
      'isFullReturn': true,
      'returnLegs': [returnBody('fixa-exr-1', paid: 114.05)],
      'sale': {
        'globalId': 'fixa-exs-1',
        'warehouseId': warehouseId,
        'userId': userId,
        'subtotal': 114.07,
        'discount': 0,
        'tax': 0,
        'total': 114.07,
        'paid': 114.07,
        'paymentMethod': 'cash',
        'items': [
          {
            'productId': productId,
            'quantity': 1,
            'unitPrice': 114.07,
            'discount': 0,
            'total': 114.07,
          },
        ],
      },
    }));
    expect(response.statusCode, 200, reason: await response.readAsString());
    final ret = await (db.select(db.salesInvoices)
          ..where((s) => s.saleType.equals('return')))
        .getSingle();
    expect(ret.roundingAdjustment, 0.02);
  });

  test('مرتجعٌ كاملٌ ردَّ الإجماليَّ كلَّه (كاشير الهاتف) يُقبل بلا سطر تقريب',
      () async {
    final response = await handler.postSalesReturn(
        req('return', returnBody('fixa-ret-3', paid: 114.07)));
    expect(response.statusCode, 200, reason: await response.readAsString());
    final ret = await (db.select(db.salesInvoices)
          ..where((s) => s.saleType.equals('return')))
        .getSingle();
    expect(ret.paid, 114.07);
    expect(ret.roundingAdjustment, 0);
  });

  test('باقٍ ليس تقريباً على «عميل نقدي» يُرفض بـ422 بلا أيّ أثر', () async {
    final response = await handler.postSalesReturn(
        req('return', returnBody('fixa-ret-2', paid: 40)));
    final body = await response.readAsString();
    expect(response.statusCode, 422, reason: body);
    expect(jsonDecode(body)['code'], 'customer_required_for_credit');
    expect(await db.select(db.salesInvoices).get(), hasLength(1));
  });
}
