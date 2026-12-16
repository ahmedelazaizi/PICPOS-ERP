// DEFECT-001/002/006/007 — إنفاذ pos_discount / pos_price_edit / pos_return /
// pos_exchange في طبقة الخدمة (لا في الواجهة وحدَها)، وبواباتُ موافقة المسؤول.
//
// لكلّ مدخلٍ: مرفوض (permission_denied:<code> بلا أثر) / مسموح / بموافقة
// مسؤول (approverUserId أو ManagerApprovalLedger) / مدير النظام / خصمُ العرض
// التلقائي لا يُحجب.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/repositories/sale_permission_gate.dart';
import 'package:picpos_erp/services/manager_approval_ledger.dart';

import 'qa_world.dart';

Future<({QaWorld q, QaCatalog cat, QaUser cashier})> _fresh() async {
  final q = await QaWorld.create();
  final cat = await q.seedCatalog();
  final cashier = await q.user(QaRole.cashier);
  await q.grant(cashier, PermissionCodes.posPaymentCredit);
  await q.openShift(cashier, opening: 500);
  return (q: q, cat: cat, cashier: cashier);
}

Future<SaleResult> _sale(
  QaWorld q,
  QaUser u,
  List<CartItemEntity> items, {
  double discountPercent = 0,
  double? invoiceDiscountAmount,
  int? approverUserId,
  bool preVerified = false,
}) {
  var total = items.fold<double>(
      0,
      (s, i) =>
          s + i.quantity * (i.customPrice ?? i.unitPrice) * (1 - i.discountPercent / 100));
  total -= invoiceDiscountAmount ?? total * discountPercent / 100;
  return q.w.sales.completeSalesTransaction(SaleRequest(
    items: items,
    warehouseId: q.warehouseId,
    userId: u.id,
    paymentMethod: 'cash',
    paidAmount: total,
    cashAmount: total,
    taxEnabled: false,
    cashSafeId: q.cashSafeId,
    discountPercent: discountPercent,
    invoiceDiscountAmount: invoiceDiscountAmount,
    approverUserId: approverUserId,
    permissionsPreVerified: preVerified,
  ));
}

void main() {
  tearDown(() => ManagerApprovalLedger.instance.clear());

  group('DEFECT-001 — pos_discount في الخدمة', () {
    test('خصم سطر / نسبة فاتورة / مبلغ فاتورة بلا الصلاحية ⇒ permission_denied:pos_discount بلا أثر', () async {
      final f = await _fresh();
      addTearDown(f.q.dispose);
      final before = await f.q.snapshot();
      for (final r in [
        await _sale(f.q, f.cashier, [f.q.line(f.cat.a, 1, 100, discountPercent: 10)]),
        await _sale(f.q, f.cashier, [f.q.line(f.cat.a, 1, 100)], discountPercent: 5),
        await _sale(f.q, f.cashier, [f.q.line(f.cat.a, 1, 100)], invoiceDiscountAmount: 7),
      ]) {
        expect(r.isFailure, isTrue);
        expect(permissionDeniedCodeOf(r.errorMessage), PermissionCodes.posDiscount, reason: r.errorMessage);
        expect(r.errorMessage, startsWith('permission_denied:'));
      }
      await f.q.expectNoEffect(before, why: 'خصم مرفوض');
    });

    test('مسموح: كاشير متقدم يملك pos_discount، ومدير النظام، وبعد المنح', () async {
      final f = await _fresh();
      addTearDown(f.q.dispose);
      final senior = await f.q.user(QaRole.seniorCashier);
      final admin = await f.q.user(QaRole.admin);
      for (final u in [senior, admin]) {
        final r = await _sale(f.q, u, [f.q.line(f.cat.a, 1, 100, discountPercent: 10)]);
        expect(r.isSuccess, isTrue, reason: '${u.role}: ${r.errorMessage}');
      }
      await f.q.grant(f.cashier, PermissionCodes.posDiscount);
      expect((await _sale(f.q, f.cashier, [f.q.line(f.cat.a, 1, 100, discountPercent: 10)])).isSuccess, isTrue);
    });

    test('بموافقة مسؤول: approverUserId يملك الكود يمرّ؛ بلا الكود أو هو الطالب نفسُه يُرفض', () async {
      final f = await _fresh();
      addTearDown(f.q.dispose);
      final manager = await f.q.user(QaRole.branchManager);
      final accountant = await f.q.user(QaRole.accountant);
      expect(await f.q.can(manager, PermissionCodes.posDiscount), isTrue);
      final items = [f.q.line(f.cat.a, 1, 100, discountPercent: 10)];
      expect((await _sale(f.q, f.cashier, items, approverUserId: manager.id)).isSuccess, isTrue);
      final noPerm = await _sale(f.q, f.cashier, items, approverUserId: accountant.id);
      expect(permissionDeniedCodeOf(noPerm.errorMessage), PermissionCodes.posDiscount);
      final self = await _sale(f.q, f.cashier, items, approverUserId: f.cashier.id);
      expect(self.isFailure, isTrue, reason: 'لا يوافق الطالب على نفسه');
    });

    test('موافقة الواجهة عبر ManagerApprovalLedger تُقبل للطالب نفسِه فقط وتنتهي بالمسح', () async {
      final f = await _fresh();
      addTearDown(f.q.dispose);
      final other = await f.q.user(QaRole.cashier);
      final items = [f.q.line(f.cat.a, 1, 100, discountPercent: 10)];
      ManagerApprovalLedger.instance.record(PermissionCodes.posDiscount, requesterId: f.cashier.id, approverId: 99);
      expect((await _sale(f.q, other, items)).isFailure, isTrue, reason: 'موافقةٌ لطالبٍ آخر');
      expect((await _sale(f.q, f.cashier, items)).isSuccess, isTrue);
      ManagerApprovalLedger.instance.clear();
      expect((await _sale(f.q, f.cashier, items)).isFailure, isTrue);
    });

    test('خصمٌ تلقائيّ للعرض (سطر ملاحظته «عرض:») لا يُحجب بلا pos_discount', () async {
      final f = await _fresh();
      addTearDown(f.q.dispose);
      final offer = CartItemEntity(
          productId: f.cat.a, productName: 'p', productCode: 'c', quantity: 1,
          unitPrice: 100, customPrice: 70, note: 'عرض: خصم الموسم (-30%)');
      final free = CartItemEntity(
          productId: f.cat.b, productName: 'p', productCode: 'c', quantity: 1,
          unitPrice: 80, customPrice: 0, note: 'عرض: اشترِ ٢ واحصل ١ (مجاني)');
      final r = await _sale(f.q, f.cashier, [offer, free]);
      expect(r.isSuccess, isTrue, reason: r.errorMessage);
    });

    test('permissionsPreVerified (مستند مندوب السحابة) يتجاوز الفحص', () async {
      final f = await _fresh();
      addTearDown(f.q.dispose);
      final r = await _sale(f.q, f.cashier, [f.q.line(f.cat.a, 1, 100, discountPercent: 10)], preVerified: true);
      expect(r.isSuccess, isTrue, reason: r.errorMessage);
    });
  });

  group('DEFECT-002 — pos_price_edit في الخدمة', () {
    CartItemEntity priced(int p, double unit, double? custom, {String? note}) => CartItemEntity(
        productId: p, productName: 'p', productCode: 'c', quantity: 1,
        unitPrice: unit, customPrice: custom, note: note);

    test('سعر يخالف الكتالوج مرفوض بلا أثر؛ سعر الكتالوج ومستوى الجملة وسعر العرض لا يُحجَبون', () async {
      final f = await _fresh();
      addTearDown(f.q.dispose);
      await (f.q.db.update(f.q.db.products)..where((p) => p.id.equals(f.cat.a)))
          .write(const ProductsCompanion(wholesalePrice: Value(80)));
      final before = await f.q.snapshot();
      final denied = await _sale(f.q, f.cashier, [priced(f.cat.a, 100, 90)]);
      expect(permissionDeniedCodeOf(denied.errorMessage), PermissionCodes.posPriceEdit);
      // حتى لو كذب العميلُ في unitPrice: المرجعُ هو الكتالوج لا الطلب.
      final lie = await _sale(f.q, f.cashier, [priced(f.cat.a, 90, null)]);
      expect(permissionDeniedCodeOf(lie.errorMessage), PermissionCodes.posPriceEdit);
      await f.q.expectNoEffect(before, why: 'تعديل سعر مرفوض');

      expect((await _sale(f.q, f.cashier, [priced(f.cat.a, 100, 100)])).isSuccess, isTrue);
      expect((await _sale(f.q, f.cashier, [priced(f.cat.a, 100, 80)])).isSuccess, isTrue,
          reason: 'مستوى سعر الجملة سعرُ كتالوج');
      expect((await _sale(f.q, f.cashier, [priced(f.cat.a, 100, 55, note: 'عرض: عرض سعر ثابت')])).isSuccess, isTrue,
          reason: 'سعر العرض التلقائي');
    });

    test('مسموح: بعد المنح، ومدير النظام، وبموافقة مسؤول يملك pos_price_edit', () async {
      final f = await _fresh();
      addTearDown(f.q.dispose);
      final admin = await f.q.user(QaRole.admin);
      final manager = await f.q.user(QaRole.branchManager);
      expect((await _sale(f.q, admin, [priced(f.cat.a, 100, 90)])).isSuccess, isTrue);
      expect((await _sale(f.q, f.cashier, [priced(f.cat.a, 100, 90)], approverUserId: manager.id)).isFailure, isTrue,
          reason: 'المدير بلا pos_price_edit لا يوافق');
      await f.q.grant(manager, PermissionCodes.posPriceEdit);
      expect((await _sale(f.q, f.cashier, [priced(f.cat.a, 100, 90)], approverUserId: manager.id)).isSuccess, isTrue);
    });
  });

  group('DEFECT-006 — pos_return في المرتجع (فاتورة وسريع بلا فاتورة)', () {
    test('بعد سحب pos_return: processSalesReturn يرمي permission_denied:pos_return؛ وبموافقة مسؤول يمرّ', () async {
      final f = await _fresh();
      addTearDown(f.q.dispose);
      final manager = await f.q.user(QaRole.branchManager);
      final inv = await f.q.sell(f.cashier, [f.q.line(f.cat.a, 2, 100)]);
      await f.q.revoke(f.cashier, 'pos_return');
      final before = await f.q.snapshot();
      await expectLater(
          f.q.returnInvoice(f.cashier, inv, {f.cat.a: 1}),
          throwsA(isA<PermissionDeniedException>().having((e) => e.code, 'code', 'pos_return')));
      await f.q.expectNoEffect(before, why: 'مرتجع بلا صلاحية');

      ManagerApprovalLedger.instance.record('pos_return', requesterId: f.cashier.id, approverId: manager.id);
      expect(await f.q.returnInvoice(f.cashier, inv, {f.cat.a: 1}), isTrue);
    });

    test('مرتجع سريع بلا فاتورة يتبع نفس الكود', () async {
      final f = await _fresh();
      addTearDown(f.q.dispose);
      await f.q.sell(f.cashier, [f.q.line(f.cat.b, 1, 80)]);
      await f.q.revoke(f.cashier, 'pos_return');
      await f.q.revoke(f.cashier, 'pos_exchange');
      final before = await f.q.snapshot();
      final r = await f.q.quickReturn(f.cashier, f.cat.b, 1, 80);
      expect(permissionDeniedCodeOf(r.errorMessage), 'pos_return', reason: r.errorMessage);
      await f.q.expectNoEffect(before, why: 'مرتجع سريع بلا صلاحية');
    });
  });

  group('DEFECT-007 — pos_exchange في الاستبدال', () {
    test('بعد سحب pos_exchange يُرفض بلا أثر؛ وبموافقة الواجهة يمرّ ولو بلا pos_return', () async {
      final f = await _fresh();
      addTearDown(f.q.dispose);
      final inv = await f.q.sell(f.cashier, [f.q.line(f.cat.a, 2, 100)]);
      await f.q.revoke(f.cashier, 'pos_exchange');
      final before = await f.q.snapshot();
      await expectLater(
          f.q.exchange(f.cashier, inv, back: {f.cat.a: 1}, out: [f.q.line(f.cat.b, 1, 80)]),
          throwsA(isA<PermissionDeniedException>().having((e) => e.code, 'code', 'pos_exchange')));
      await f.q.expectNoEffect(before, why: 'استبدال بلا صلاحية');

      ManagerApprovalLedger.instance.record('pos_exchange', requesterId: f.cashier.id, approverId: 99);
      final ok = await f.q.exchange(f.cashier, inv, back: {f.cat.a: 1}, out: [f.q.line(f.cat.b, 1, 80)]);
      expect(ok, isA<ExchangeResult>());
    });

    test('كاشير يملك pos_exchange بلا pos_return يستبدل (شقّ المردود يقبل pos_exchange)', () async {
      final f = await _fresh();
      addTearDown(f.q.dispose);
      final inv = await f.q.sell(f.cashier, [f.q.line(f.cat.a, 2, 100)]);
      // CON-U: owner decision 2026-12-16 («كاشير للبيع فقط») — the default cashier no
      // longer holds pos_exchange, so the fixture grants it explicitly to model the
      // exchange-only holder this case is about; the assertion itself is unchanged.
      await f.q.grant(f.cashier, 'pos_exchange');
      await f.q.revoke(f.cashier, 'pos_return');
      final ok = await f.q.exchange(f.cashier, inv, back: {f.cat.a: 1}, out: [f.q.line(f.cat.b, 1, 80)]);
      expect(ok, isA<ExchangeResult>());
    });
  });
}
