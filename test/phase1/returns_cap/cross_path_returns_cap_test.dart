// CON-AF (defect 377): the quantity cap must see BOTH persisted return shapes —
// the return document of the phone/API path and the standalone `sales_return`
// movements of the office/draft path.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/daos/sales_return_leg_posting.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/services/api/server_price_discount_guard.dart';
import 'package:picpos_erp/services/api/server_return_exchange_guard.dart';

import '../../scenarios/scenario_world.dart';

void main() {
  late ScenarioWorld w;
  late int pid;

  setUp(() async {
    w = await ScenarioWorld.create();
    pid = await w.addProduct('CROSS-CAP', price: 100, cost: 60, stock: 40);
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

  /// Phone/API shape (`api_sales_handler.dart:678-711`).
  Future<int> phone(int invoiceId, double qty, {String? notes}) async {
    final orig = await original(invoiceId);
    return w.db.transaction(() async {
      final id = await w.db.createSalesInvoice(
        deferAutoPost: true,
        warehouseId: w.warehouseId,
        userId: w.userId,
        subtotal: qty * 100,
        discount: 0,
        tax: 0,
        total: qty * 100,
        paid: qty * 100,
        paymentMethod: 'cash',
        saleType: 'return',
        notes: notes ??
            localReturnLinkNote(orig.id, originalGlobalId: orig.globalId),
        items: [
          SalesInvoiceItemsCompanion.insert(
            invoiceId: 0,
            productId: pid,
            quantity: qty,
            unitPrice: 100,
            total: qty * 100,
            costPrice: const Value(60),
          ),
        ],
      );
      await w.db.reverseAndPostReturnLeg(original: orig, returnId: id);
      return id;
    });
  }

  Future<int> count(String sql, [List<Variable> v = const []]) async =>
      (await w.db.customSelect(sql, variables: v).getSingle()).read<int>('n');

  Future<int> returnEntries() => count(
      "SELECT COUNT(*) AS n FROM journal_entries WHERE reference_type = 'sales_return' AND is_deleted = 0");

  test('(a) office return after a phone return of the same unit is rejected',
      () async {
    final sale = await w.sell([w.line(pid, 1, 100)]);
    await phone(sale.invoiceId!, 1);
    expect(await w.db.getAlreadyReturnedQty(sale.invoiceId!, pid), 1);

    final stock = await w.stock(pid);
    final safe = await w.safeBalance();
    final entries = await returnEntries();
    final moves = await count(
        "SELECT COUNT(*) AS n FROM stock_movements WHERE reference_type = 'sales_return'");

    expect('${await office(sale.invoiceId!, 1)}', contains('المتاح للإرجاع'));
    expect(await returnEntries(), entries);
    expect(await w.stock(pid), stock);
    expect(await w.safeBalance(), safe);
    expect(
        await count(
            "SELECT COUNT(*) AS n FROM stock_movements WHERE reference_type = 'sales_return'"),
        moves);
  });

  test('(b) draft-then-phone stays rejected by the server guard', () async {
    final sale = await w.sell([w.line(pid, 1, 100)]);
    expect(await office(sale.invoiceId!, 1), isTrue);
    final violations = await evaluateReturnAgainstOriginal(
      w.db,
      await original(sale.invoiceId!),
      [
        SalesInvoiceItemsCompanion.insert(
          invoiceId: 0,
          productId: pid,
          quantity: 1,
          unitPrice: 100,
          total: 100,
        ),
      ],
      canEditReturnPrice: true,
    );
    expect(violations.map((v) => v.kind),
        contains(GuardViolationKind.returnQtyOverRemaining));
  });

  test('(c) legitimate partial office return after a phone return', () async {
    final sale = await w.sell([w.line(pid, 3, 100)]);
    await phone(sale.invoiceId!, 1);
    expect(await office(sale.invoiceId!, 2), isTrue);
    expect('${await office(sale.invoiceId!, 1)}', contains('المتاح للإرجاع'));
    expect(await w.db.getAlreadyReturnedQty(sale.invoiceId!, pid), 3);
  });

  test('(d) return_cancel is subtracted and availability comes back', () async {
    final sale = await w.sell([w.line(pid, 3, 100)]);
    expect(await office(sale.invoiceId!, 2), isTrue);
    await w.container.read(returnsRepositoryProvider).cancelSalesReturn(
        invoice: await original(sale.invoiceId!),
        userId: w.userId,
        userName: 'مدقق');
    expect(await w.db.getReturnedBaseQtyByProduct(sale.invoiceId!), isEmpty);
    expect(await office(sale.invoiceId!, 3), isTrue);
  });

  test('(d2) a cancelled phone return document is no longer counted', () async {
    final sale = await w.sell([w.line(pid, 2, 100)]);
    await phone(sale.invoiceId!, 1);
    expect(await w.db.getAlreadyReturnedQty(sale.invoiceId!, pid), 1);
    await w.container.read(returnsRepositoryProvider).cancelSalesReturn(
        invoice: await original(sale.invoiceId!),
        userId: w.userId,
        userName: 'مدقق');
    expect(await w.db.getAlreadyReturnedQty(sale.invoiceId!, pid), 0);
    expect(await office(sale.invoiceId!, 2), isTrue);
  });

  test('(f) legacy return documents link by notes, like the server', () async {
    final a = await w.sell([w.line(pid, 2, 100)]);
    final b = await w.sell([w.line(pid, 2, 100)]);
    final origA = await original(a.invoiceId!);
    final byGid = await phone(a.invoiceId!, 1);
    final byNumber = await phone(a.invoiceId!, 1,
        notes: 'Return for invoice #${origA.id} | reason: x');
    await phone(b.invoiceId!, 1); // another original: must not count for A
    await (w.db.update(w.db.salesInvoices)
          ..where((i) => i.id.isIn([byGid, byNumber])))
        .write(const SalesInvoicesCompanion(originalInvoiceId: Value(null)));

    expect(await w.db.getAlreadyReturnedQty(a.invoiceId!, pid), 2);
    expect(await w.db.getAlreadyReturnedQty(b.invoiceId!, pid), 1);
    expect('${await office(a.invoiceId!, 1)}', contains('المتاح للإرجاع'));
    final viaGuard =
        await returnedBaseQtyByProduct(w.db, await original(a.invoiceId!));
    expect(viaGuard[pid], 2);
  });

  test('(e)+guard: ledger equals documents and no product is over-returned',
      () async {
    final one = await w.sell([w.line(pid, 1, 100)]);
    await phone(one.invoiceId!, 1);
    await office(one.invoiceId!, 1); // rejected
    final three = await w.sell([w.line(pid, 3, 100)]);
    await phone(three.invoiceId!, 1);
    expect(await office(three.invoiceId!, 2), isTrue);
    await office(three.invoiceId!, 1); // rejected

    final ledger = (await w.db.customSelect(
      'SELECT COALESCE(SUM(l.debit), 0) AS d FROM journal_entry_lines l '
      'JOIN journal_entries e ON e.id = l.entry_id '
      'JOIN accounts a ON a.id = l.account_id '
      "WHERE e.reference_type = 'sales_return' AND e.is_deleted = 0 "
      "AND a.code IN ('4211', '2121')",
    ).getSingle())
        .read<double>('d');
    final docs = (await w.db.customSelect(
      "SELECT COALESCE(SUM(ABS(total)), 0) AS d FROM sales_invoices "
      "WHERE sale_type = 'return' AND is_deleted = 0",
    ).getSingle())
        .read<double>('d');
    final form = (await w.db.customSelect(
      'SELECT COALESCE(SUM(t.amount), 0) AS d FROM safe_transactions t '
      "JOIN sales_invoices s ON s.id = t.reference_id AND s.sale_type <> 'return' "
      "WHERE t.reference_type = 'sales_return' AND t.category = 'sales_return' "
      "AND t.transaction_type = 'payment'",
    ).getSingle())
        .read<double>('d');
    expect(docs, 200);
    expect(form.abs(), 200);
    expect(ledger, closeTo(docs + form.abs(), 0.001));

    // Audit guard (investigation §5): returned > sold must yield zero rows.
    final rows = await w.db.customSelect(_overReturnedSql).get();
    expect(rows, isEmpty);
  });
}

const _overReturnedSql = '''
with sold as (select invoice_id, product_id, sum(quantity*coalesce(nullif(quantity_in_base,0),1)) q
              from sales_invoice_items where deleted_at is null group by 1,2),
inv_ret as (select r.original_invoice_id oid, i.product_id, sum(i.quantity*coalesce(nullif(i.quantity_in_base,0),1)) q
            from sales_invoices r join sales_invoice_items i on i.invoice_id=r.id and i.deleted_at is null
            where r.sale_type='return' and not r.is_deleted and r.original_invoice_id is not null group by 1,2),
mv_ret as (select reference_id oid, product_id,
                  sum(case when movement_type='return' then quantity else -abs(quantity) end) q
           from stock_movements where deleted_at is null and
             ((reference_type='sales_return' and movement_type='return') or
              (reference_type='return_cancel' and movement_type='return_cancel')) group by 1,2)
select s.invoice_id, s.product_id, s.q sold, coalesce(ir.q,0) via_invoice, coalesce(mr.q,0) via_standalone,
       s.q-coalesce(ir.q,0)-coalesce(mr.q,0) remaining
from sold s
left join inv_ret ir on ir.oid=s.invoice_id and ir.product_id=s.product_id
left join mv_ret mr on mr.oid=s.invoice_id and mr.product_id=s.product_id
join sales_invoices o on o.id=s.invoice_id and o.sale_type<>'return'
where s.q-coalesce(ir.q,0)-coalesce(mr.q,0) < -0.001
''';
