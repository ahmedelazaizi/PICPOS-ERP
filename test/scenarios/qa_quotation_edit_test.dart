// QA بند ٣ — تعديل أصناف عرض السعر بعد إنشائه (القاعدة الحقيقية).
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/repositories/drift_quotations_repository.dart';
import 'package:picpos_erp/services/quotations/quotation_conversion_service.dart';

import 'scenario_world.dart';

void main() {
  late ScenarioWorld w;
  late int p1;
  late int p2;
  late DriftQuotationsRepository repo;

  setUp(() async {
    w = await ScenarioWorld.create();
    p1 = await w.addProduct('E1', price: 100, cost: 60, stock: 50);
    p2 = await w.addProduct('E2', price: 50, cost: 30, stock: 50);
    repo = DriftQuotationsRepository(w.db);
  });
  tearDown(() => w.dispose());

  Future<int> create() => repo.saveQuotation(
        items: [w.line(p1, 2, 100)],
        customerId: null,
        warehouseId: w.warehouseId,
        userId: w.userId,
        subtotal: 200,
        discount: 0,
        tax: 0,
        total: 200,
      );

  test('إضافة/حذف/تغيير كمية وسعر وخصم وعميل وملاحظة بعد الإنشاء', () async {
    final id = await create();
    final c = await w.addCustomer('عميل جديد');
    await repo.updateFullQuotation(
      id: id,
      items: [
        w.line(p1, 5, 90), // كمية وسعر
        w.line(p2, 1, 50), // صنف مضاف
      ],
      customerId: c,
      userId: w.userId,
      subtotal: 500,
      discount: 25,
      tax: 0,
      total: 475,
      notes: 'معدّل',
      status: 'draft',
    );
    final q = (await repo.getQuotationWithDetails(id))!;
    expect(q.items.length, 2);
    expect(q.items.first.quantity, 5);
    expect(q.items.first.unitPrice, 90);
    expect(q.customerId, c);
    expect(q.notes, 'معدّل');
    expect(q.total, 475);
    expect(q.warehouseId, w.warehouseId,
        reason: 'التعديل لا يكتب مخزناً مخترَعاً (كان ?? 1)');

    // حذف صنف
    await repo.updateFullQuotation(
      id: id,
      items: [w.line(p2, 1, 50)],
      customerId: c,
      userId: w.userId,
      subtotal: 50,
      discount: 0,
      tax: 0,
      total: 50,
      status: 'draft',
    );
    expect((await repo.getQuotationWithDetails(id))!.items.length, 1);
  });

  test('تعديل لا يغيّر منشئ العرض', () async {
    final id = await create();
    final other = await w.db.createUser(
        username: 'user_two', password: 'x', displayName: 'U2', roleId: 1);
    await repo.updateFullQuotation(
      id: id,
      items: [w.line(p1, 1, 100)],
      customerId: null,
      userId: other,
      subtotal: 100,
      discount: 0,
      tax: 0,
      total: 100,
      status: 'draft',
    );
    expect((await w.db.getQuotationById(id))!.userId, w.userId);
  });

  test('عرض محوَّل: التعديل مرفوض برسالة قراءة فقط والبيانات كما هي', () async {
    final id = await create();
    final svc =
        QuotationConversionService(w.db, w.sales.completeSalesTransaction);
    await svc.convertDirect(
        quotationId: id, userId: w.userId, warehouseId: w.warehouseId);
    await expectLater(
      repo.updateFullQuotation(
        id: id,
        items: [w.line(p2, 9, 1)],
        customerId: null,
        userId: w.userId,
        subtotal: 9,
        discount: 0,
        tax: 0,
        total: 9,
        status: 'draft',
      ),
      throwsA(predicate((e) => e.toString().contains('للقراءة فقط'))),
    );
    final q = (await repo.getQuotationWithDetails(id))!;
    expect(q.items.single.productId, p1);
    expect(q.status, 'converted');
  });

  test('عرض معدَّل يُحوَّل بالقيم الجديدة', () async {
    final id = await create();
    await repo.updateFullQuotation(
      id: id,
      items: [w.line(p1, 3, 80)],
      customerId: null,
      userId: w.userId,
      subtotal: 240,
      discount: 0,
      tax: 0,
      total: 240,
      status: 'draft',
    );
    final svc =
        QuotationConversionService(w.db, w.sales.completeSalesTransaction);
    final r = await svc.convertDirect(
        quotationId: id, userId: w.userId, warehouseId: w.warehouseId);
    final inv = await (w.db.select(w.db.salesInvoices)
          ..where((t) => t.id.equals(r.invoiceId)))
        .getSingle();
    expect(inv.total, closeTo(240, kEps));
    expect(await w.stock(p1), closeTo(47, kEps));
    // silence unused
    expect(const Value(1).present, isTrue);
  });
}
