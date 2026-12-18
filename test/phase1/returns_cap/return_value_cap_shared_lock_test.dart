// CON-AH: (1) the office/draft return path enforces the same VALUE cap as the
// server (`returnValueCapViolations`), (2) both paths take ONE per-invoice lock.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/daos/sales_return_leg_posting.dart';
import 'package:picpos_erp/data/database/daos/sales_return_value_cap.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/server_price_discount_guard.dart';
import 'package:picpos_erp/services/api/server_return_exchange_guard.dart';

import '../../scenarios/scenario_world.dart';

void main() {
  late ScenarioWorld w;
  late int pid;

  setUp(() async {
    w = await ScenarioWorld.create();
    pid = await w.addProduct('VAL-CAP', price: 11.375, cost: 6, stock: 40);
  });
  tearDown(() => w.dispose());

  Future<SalesInvoiceData> original(int id) async =>
      (await w.db.getSalesInvoiceById(id))!;

  Future<Object> office(int invoiceId, double qty) async {
    try {
      return await w.returnItems(invoiceId, pid, qty);
    } on Exception catch (error) {
      return error;
    }
  }

  /// Phone/API shape (`api_sales_handler.dart` postSalesReturn): a return
  /// document of [qty] units priced at [price] each.
  Future<int> phone(int invoiceId, double qty, double price) async {
    final orig = await original(invoiceId);
    return w.db.transaction(() async {
      final id = await w.db.createSalesInvoice(
        deferAutoPost: true,
        warehouseId: w.warehouseId,
        userId: w.userId,
        subtotal: qty * price,
        discount: 0,
        tax: 0,
        total: qty * price,
        paid: qty * price,
        paymentMethod: 'cash',
        saleType: 'return',
        notes: localReturnLinkNote(orig.id, originalGlobalId: orig.globalId),
        items: [
          SalesInvoiceItemsCompanion.insert(
            invoiceId: 0,
            productId: pid,
            quantity: qty,
            unitPrice: price,
            total: qty * price,
            costPrice: const Value(6),
          ),
        ],
      );
      await w.db.reverseAndPostReturnLeg(original: orig, returnId: id);
      return id;
    });
  }

  /// The handler's sequence: lock → guard (quantity + value) → insert.
  Future<Object> server(int invoiceId, double qty, double price) async {
    final orig = await original(invoiceId);
    final unlock = await ReturnInvoiceLock.acquire(orig.id);
    try {
      final violations = [
        ...await evaluateReturnAgainstOriginal(
          w.db,
          orig,
          [
            SalesInvoiceItemsCompanion.insert(
              invoiceId: 0,
              productId: pid,
              quantity: qty,
              unitPrice: price,
              total: qty * price,
            ),
          ],
          canEditReturnPrice: true,
        ),
        ...await returnValueCapViolations(w.db, orig, qty * price),
      ];
      if (violations.isNotEmpty) return violations.first.kind;
      // The real handler awaits between its check and its insert (parsing,
      // cost lookup): the window an unshared lock leaves open.
      await Future<void>.delayed(const Duration(milliseconds: 30));
      return await phone(invoiceId, qty, price);
    } finally {
      unlock();
    }
  }

  Future<int> count(String sql) async =>
      (await w.db.customSelect(sql).getSingle()).read<int>('n');

  Future<List<Object>> snapshot() async => [
        await count(
            "SELECT COUNT(*) AS n FROM journal_entries WHERE reference_type = 'sales_return' AND is_deleted = 0"),
        await count(
            "SELECT COUNT(*) AS n FROM stock_movements WHERE reference_type = 'sales_return'"),
        await w.stock(pid),
        await w.safeBalance(),
      ];

  test('(a) office return that would push the total past the invoice value '
      'is rejected and nothing moves', () async {
    final sale = await w.sell([w.line(pid, 2, 11.375)]); // 22.750
    expect((await original(sale.invoiceId!)).total, closeTo(22.75, 0.0001));
    // Legit by quantity (1 of 2) but priced above the sale: 20.000.
    await phone(sale.invoiceId!, 1, 20);
    final before = await snapshot();

    final result = await office(sale.invoiceId!, 1); // 11.375 more → 31.375
    expect(result, isA<ReturnValueOverInvoiceException>());
    expect('$result', 'مجموع المرتجعات على هذه الفاتورة يتجاوز قيمتها');
    expect(await snapshot(), before);
  });

  test('(a2) the server guard also counts office-shape returns', () async {
    final sale = await w.sell([w.line(pid, 2, 11.375)]);
    expect(await office(sale.invoiceId!, 1), isTrue); // 11.375
    final v = await returnValueCapViolations(
        w.db, await original(sale.invoiceId!), 12);
    expect(v.map((e) => e.kind),
        contains(GuardViolationKind.returnValueOverRemaining));
    expect(
        await returnValueCapViolations(
            w.db, await original(sale.invoiceId!), 11.375),
        isEmpty);
  });

  test('(b) legitimate full and partial returns still pass', () async {
    final full = await w.sell([w.line(pid, 2, 11.375)]);
    final stock = await w.stock(pid);
    final safe = await w.safeBalance();
    expect(await office(full.invoiceId!, 2), isTrue);
    expect(await w.stock(pid), stock + 2);
    expect(await w.safeBalance(), closeTo(safe - 22.75, 0.0001));

    final parts = await w.sell([w.line(pid, 3, 7.5)]);
    expect(await office(parts.invoiceId!, 1), isTrue);
    expect(await office(parts.invoiceId!, 1), isTrue);
    expect(await office(parts.invoiceId!, 1), isTrue);
    expect('${await office(parts.invoiceId!, 1)}', contains('المتاح للإرجاع'));

    // A phone return at the sale price followed by the office remainder.
    final mixed = await w.sell([w.line(pid, 2, 11.375)]);
    await phone(mixed.invoiceId!, 1, 11.375);
    expect(await office(mixed.invoiceId!, 1), isTrue);
  });

  test('(c) concurrent office + API returns: exactly one wins, every time',
      () async {
    for (var i = 0; i < 10; i++) {
      final sale = await w.sell([w.line(pid, 1, 11.375)]);
      final id = sale.invoiceId!;
      final stock = await w.stock(pid);
      final results = i.isEven
          ? await Future.wait<Object>([office(id, 1), server(id, 1, 11.375)])
          : await Future.wait<Object>([server(id, 1, 11.375), office(id, 1)]);
      final ok = results.where((r) => r == true || r is int).length;
      expect(ok, 1, reason: 'round $i: $results');
      expect(await w.db.getAlreadyReturnedQty(id, pid), 1,
          reason: 'round $i');
      expect(await w.stock(pid), stock + 1, reason: 'round $i');
    }
  });
}