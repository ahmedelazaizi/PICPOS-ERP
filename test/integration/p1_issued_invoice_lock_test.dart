// P-1 بند ٧ (ح-7): لا تعديل لفاتورة صادرة مهما كانت القيمة المخزَّنة، وحارسُ
// `updateSaleType`، وبقاءُ تصحيح طريقة الدفع (الاستثناء الوحيد).
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/models/return_original_link.dart';

import '../scenarios/scenario_world.dart';

void main() {
  late ScenarioWorld w;
  late int product;
  late int invoiceId;

  setUp(() async {
    // الإنتاج: القيمة open لا أثر لها.
    InvoiceEditPolicy.debugHonorOpenValue = false;
    w = await ScenarioWorld.create(invoiceEditsOpen: false);
    product = await w.addProduct('P1L', price: 100, cost: 60, stock: 50);
    invoiceId = (await w.sell([w.line(product, 2, 100)])).invoiceId!;
  });

  tearDown(() async {
    InvoiceEditPolicy.debugHonorOpenValue = true;
    await w.dispose();
  });

  test('invoice_edit_policy=open المخزَّنة لا تفتح الإلغاء ولا التعديل', () async {
    await w.db.setSetting(kInvoiceEditPolicyKey, kInvoiceEditPolicyOpen);
    expect(await InvoiceEditPolicy.isLocked(w.db.getSettingValue), isTrue);
    await expectLater(w.db.voidSalesInvoice(invoiceId, deletedBy: w.userId),
        throwsA(isA<InvoiceLockedException>()));
    await expectLater(
        w.container.read(salesRepositoryProvider).updateFullSalesInvoice(
              invoiceId: invoiceId,
              userId: w.userId,
              paid: 100,
              paymentMethod: 'cash',
              items: [w.line(product, 1, 100)],
            ),
        throwsA(isA<InvoiceLockedException>()));
    final inv = await w.db.getSalesInvoiceById(invoiceId);
    expect(inv!.status, isNot('voided'));
    expect(inv.total, 200);
  });

  test('updateSaleType يُرفض لفاتورة صادرة ويبقى النوع', () async {
    final before = (await w.db.getSalesInvoiceById(invoiceId))!.saleType;
    await expectLater(
        w.container
            .read(salesRepositoryProvider)
            .updateSaleType(invoiceId, 'table'),
        throwsA(isA<InvoiceLockedException>()));
    expect((await w.db.getSalesInvoiceById(invoiceId))!.saleType, before);
  });

  test('updateSaleType يمر لفاتورة في حالة الإنشاء (draft)', () async {
    await (w.db.update(w.db.salesInvoices)..where((i) => i.id.equals(invoiceId)))
        .write(const SalesInvoicesCompanion(status: Value('draft')));
    await w.container
        .read(salesRepositoryProvider)
        .updateSaleType(invoiceId, 'table');
    expect((await w.db.getSalesInvoiceById(invoiceId))!.saleType, 'table');
  });

  test('تصحيح طريقة الدفع بصلاحيته ما زال يعمل حتى مع open المخزَّنة', () async {
    await w.db.setSetting(kInvoiceEditPolicyKey, kInvoiceEditPolicyOpen);
    await w.grant(PermissionCodes.salesInvoiceCorrectPayment);
    await w.db.updateSalesInvoicePayment(invoiceId, 'card', null,
        reason: 'خطأ وسيلة', userId: w.userId);
    final inv = (await w.db.getSalesInvoiceById(invoiceId))!;
    expect(inv.paymentMethod, 'card');
    expect(inv.bankPaid, 200);
  });
}
