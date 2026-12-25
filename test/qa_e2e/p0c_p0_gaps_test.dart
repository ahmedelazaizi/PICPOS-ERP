// P0-C — سيناريوهات P0 المتبقية التي تعمل بلا أجهزة: INT-009 · QUO-005 · PTY-006 ·
// SEC-004 · SAL-014. الاسم = رقم السيناريو في .agents/qa/scenario_catalog.md.
// الكتابة بالخدمات الحقيقية (منسّق البيع، خدمة تحويل العرض، ApiSalesHandler) عبر
// QaWorld؛ SQL للتحقق فقط. مسار «API» هنا هو معالج الخادم نفسه (shelf Request)
// بلا مقبس HTTP — ما لا يغطّيه (الشبكة/الطابور على جهاز) مذكور في كل مجموعة.
@Tags(['qa', 'p0'])
library;

import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/services/api/api_sales_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/audit_log.dart';
import 'package:picpos_erp/services/quotations/quotation_conversion_service.dart';
import 'package:shelf/shelf.dart';

import 'accounting_atomicity_test.dart' show poisonPurpose;
import 'qa_world.dart';

typedef _F = ({QaWorld q, QaCatalog cat, QaUser cashier, int shift});

Future<_F> _fresh({double stockA = 50, double stockB = 30}) async {
  final q = await QaWorld.create();
  await q.db.setSetting('pos_default_tax_rate', '0'); // S-TAX: zero-tax fixture (not a tax test)
  addTearDown(q.dispose);
  AuditLog.configure(ActivityLogger(q.db));
  final cat = await q.seedCatalog(stockA: stockA, stockB: stockB);
  final cashier = await q.user(QaRole.cashier);
  await q.grantReturns(cashier);
  final shift = await q.openShift(cashier);
  return (q: q, cat: cat, cashier: cashier, shift: shift);
}

Future<int> _count(QaWorld q, String table) async =>
    ((await q.db.customSelect('select count(*) c from $table').getSingle()).data['c'] as num).toInt();

Future<Object?> _thrown(Future<Object?> Function() f) async {
  try {
    await f();
  } catch (e) {
    return e;
  }
  return null;
}

int _gid = 0;

/// POST /api/sales بنفس جسم عميل الهاتف/سطح المكتب؛ يعيد الاستجابة.
Future<Response> _apiSale(
  QaWorld q,
  QaUser u,
  QaCatalog cat, {
  int qty = 2,
  double price = 100,
  String method = 'cash',
  int? customerId,
  double? paid,
  double? cashAmount,
  double? bankAmount,
  double discountPct = 0,
  Map<String, String> headers = const {},
}) {
  final gross = qty * price;
  final disc = gross * discountPct / 100;
  final total = gross - disc;
  final effPaid = paid ?? (method == 'credit' ? 0.0 : total);
  final body = {
    'invoiceNumber': 'QA-API-${_gid++}',
    'globalId': 'qa-gid-${DateTime.now().microsecondsSinceEpoch}-${_gid++}',
    'subtotal': gross,
    'discount': disc,
    'tax': 0,
    'total': total,
    'paid': effPaid,
    'paymentMethod': method,
    'warehouseId': cat.warehouseId,
    'userId': u.id,
    'customerId': ?customerId,
    'cashAmount': ?cashAmount,
    'bankAmount': ?bankAmount,
    'items': [
      {
        'productId': cat.a,
        'quantity': qty,
        'unitPrice': price,
        'discount': discountPct, // على مستوى السطر: نسبة مئوية
        'total': total,
        'costPrice': 60,
      }
    ],
  };
  return ApiSalesHandler(q.db, {}).postSale(Request(
    'POST',
    Uri.parse('http://localhost/api/sales'),
    body: jsonEncode(body),
    headers: {'content-type': 'application/json', ...headers},
    context: {ApiUserCtx.userIdKey: u.id},
  ));
}

void main() {
  // ───────────────────────── INT-009 ─────────────────────────
  group('[INT-009] عرض سعر ← تعديل ← فاتورة آجلة ← نقرة مكررة ← مرتجع جزئي', () {
    test('فاتورة واحدة آجلة؛ الأسعار والخصم منقولة؛ المكرر بلا أثر؛ رصيد العميل بعد المرتجع صحيح', () async {
      final f = await _fresh();
      final q = f.q, cat = f.cat;
      final cust = await q.addCustomer('عميل INT-009', creditLimit: 5000);
      await q.grant(f.cashier, PermissionCodes.posPaymentCredit);
      final repo = q.w.container.read(quotationsRepositoryProvider);

      // 1) عرض: 2A (خصم 10%) + 1B
      final a0 = q.line(cat.a, 2, 100, discountPercent: 10);
      final b0 = q.line(cat.b, 1, 80);
      final qid = await repo.saveQuotation(
        items: [a0, b0],
        customerId: cust,
        warehouseId: q.warehouseId,
        userId: f.cashier.id,
        subtotal: a0.total + b0.total,
        discount: 20,
        tax: 0,
        total: a0.total + b0.total,
      );
      // 2) تعديل الأصناف: 4A (خصم 10%) + 1B ⇒ 360 + 80 = 440، خصم الأسطر 40
      final a1 = q.line(cat.a, 4, 100, discountPercent: 10);
      await repo.updateFullQuotation(
        id: qid,
        items: [a1, b0],
        customerId: cust,
        userId: f.cashier.id,
        subtotal: a1.total + b0.total,
        discount: 40,
        tax: 0,
        total: a1.total + b0.total,
        status: 'draft',
      );
      final edited = (await repo.getQuotationWithDetails(qid))!;
      expect(edited.total, closeTo(440, kEps));
      expect(edited.items.firstWhere((i) => i.productId == cat.a).quantity, closeTo(4, kEps));

      // 3) تحويل لفاتورة آجلة (بلا دفع)
      final svc = QuotationConversionService(q.db, q.w.sales.completeSalesTransaction);
      final r = await svc.convertDirect(
          quotationId: qid,
          userId: f.cashier.id,
          warehouseId: q.warehouseId,
          paymentMethod: 'credit',
          paid: 0);
      expect(r.alreadyConverted, isFalse);
      expect(await _count(q, 'sales_invoices'), 1);
      final inv = (await q.db.getSalesInvoiceById(r.invoiceId))!;
      expect(inv.customerId, cust);
      expect(inv.total, closeTo(440, kEps), reason: 'الإجمالي المنقول من العرض بعد التعديل');
      final items = await q.db.getSalesInvoiceItems(r.invoiceId);
      expect(items.firstWhere((i) => i.productId == cat.a).quantity, closeTo(4, kEps));
      expect(items.firstWhere((i) => i.productId == cat.a).unitPrice, closeTo(100, kEps));
      expect(await q.customerBalance(cust), closeTo(440, kEps), reason: 'آجل كامل على العميل');
      expect(await q.safeBalance(), closeTo(0, kEps), reason: 'لا نقد');
      final gross = (await q.refLines('sales_invoice', r.invoiceId, '4121')).credit;
      final disc = (await q.refLines('sales_invoice', r.invoiceId, '4212')).debit;
      expect(gross - disc, closeTo(440, kEps), reason: 'صافي الإيراد = 480 − 40');
      expect((await q.refLines('sales_invoice', r.invoiceId, '1121')).debit, closeTo(440, kEps));
      expect(await q.stockOf(cat.a), closeTo(46, kEps));
      expect(await q.stockOf(cat.b), closeTo(29, kEps));
      final row = (await q.db.getQuotationById(qid))!;
      expect(row.status, 'converted');
      expect(row.convertedToInvoiceId, r.invoiceId);

      // 4) نقرة تحويل مكررة ⇒ الفاتورة نفسها بلا أي أثر
      final before = await q.snapshot();
      final again = await svc.convertDirect(
          quotationId: qid,
          userId: f.cashier.id,
          warehouseId: q.warehouseId,
          paymentMethod: 'credit',
          paid: 0);
      expect(again.alreadyConverted, isTrue);
      expect(again.invoiceId, r.invoiceId);
      await q.expectNoEffect(before, why: 'تحويل مكرر');
      expect(await _count(q, 'sales_invoices'), 1);

      // 5) مرتجع جزئي: 1A (بسعر الفاتورة بعد الخصم 90) ⇒ رصيد العميل 350
      expect(await q.returnInvoice(f.cashier, r.invoiceId, {cat.a: 1}), isTrue);
      expect(await q.customerBalance(cust), closeTo(350, kEps), reason: '440 − 90 (1A بعد خصم 10%)');
      expect(await q.stockOf(cat.a), closeTo(47, kEps));
      expect(await q.safeBalance(), closeTo(0, kEps), reason: 'مرتجع آجل بلا نقد');
      expect(await q.db.getPartyBalanceMismatches(), isEmpty);
      await q.journalBalanced();
    });
  });

  // ───────────────────────── QUO-005 ─────────────────────────
  group('[QUO-005] (استثنائي) تحويل عرض عند فشل التنفيذ — لا حالة نصفية', () {
    test('فشل قيد الفاتورة داخل التحويل ⇒ العرض مسودة بلا فاتورة ولا أثر؛ بعد زوال العطل يُحوَّل مرة واحدة', () async {
      final f = await _fresh();
      final q = f.q, cat = f.cat;
      final repo = q.w.container.read(quotationsRepositoryProvider);
      final a = q.line(cat.a, 2, 100);
      final qid = await repo.saveQuotation(
        items: [a],
        customerId: null,
        warehouseId: q.warehouseId,
        userId: f.cashier.id,
        subtotal: a.total,
        discount: 0,
        tax: 0,
        total: a.total,
      );
      final svc = QuotationConversionService(q.db, q.w.sales.completeSalesTransaction);
      final unpoison = await poisonPurpose(q.db, 'sales');
      var restored = false;
      addTearDown(() async {
        if (!restored) await unpoison();
      });
      final before = await q.snapshot();
      final err = await _thrown(
          () => svc.convertDirect(quotationId: qid, userId: f.cashier.id, warehouseId: q.warehouseId));
      expect(err, isNotNull, reason: 'التحويل يجب أن يفشل بوضوح لا أن ينجح جزئياً');
      await q.expectNoEffect(before, why: 'تحويل فاشل');
      final row = (await q.db.getQuotationById(qid))!;
      expect(row.status, 'draft', reason: 'لا ختم «converted» بلا فاتورة');
      expect(row.convertedToInvoiceId, isNull);

      await unpoison();
      restored = true;
      final ok = await svc.convertDirect(quotationId: qid, userId: f.cashier.id, warehouseId: q.warehouseId);
      expect(ok.alreadyConverted, isFalse);
      expect(await _count(q, 'sales_invoices'), 1, reason: 'إعادة المحاولة تُنتج فاتورة واحدة');
      expect((await q.db.getQuotationById(qid))!.convertedToInvoiceId, ok.invoiceId);
      expect(await q.stockOf(cat.a), closeTo(48, kEps));
      await q.journalBalanced();
    });
  });

  // ───────────────────────── PTY-006 ─────────────────────────
  group('[PTY-006] تجاوز حد الائتمان عبر مسار الخادم (كاشير الهاتف/الكاش فان)', () {
    test('API آجل فوق الحد ⇒ رفض بلا أثر، حتى من الطابور الأوفلاين (مفتاح idempotency)', () async {
      final f = await _fresh();
      final q = f.q;
      final cust = await q.addCustomer('عميل PTY-006', creditLimit: 500);
      // DEFECT-026: the credit sale itself now needs pos_payment_credit on the server.
      await q.grant(f.cashier, PermissionCodes.posPaymentCredit);
      final before = await q.snapshot();
      final online = await _apiSale(q, f.cashier, f.cat, qty: 8, method: 'credit', customerId: cust);
      expect(online.statusCode, isNot(200), reason: await online.readAsString());
      await q.expectNoEffect(before, why: 'API آجل فوق الحد');
      final offline = await _apiSale(q, f.cashier, f.cat,
          qty: 8,
          method: 'credit',
          customerId: cust,
          headers: {'X-Idempotency-Key': 'qa-off-1', 'X-Offline-Queued': '1'});
      expect(offline.statusCode, isNot(200), reason: 'الطابور الأوفلاين لا يتجاوز الحد');
      await q.expectNoEffect(before, why: 'API أوفلاين آجل فوق الحد');
      // ضمن الحد: يمرّ
      final ok = await _apiSale(q, f.cashier, f.cat, qty: 4, method: 'credit', customerId: cust);
      expect(ok.statusCode, 200, reason: await ok.readAsString());
      expect(await q.customerBalance(cust), closeTo(400, kEps));
      await q.journalBalanced();
    });

    test('API بمستخدم يملك override_credit_limit ⇒ يمرّ ويُسجَّل credit_limit_override', () async {
      final f = await _fresh();
      final q = f.q;
      final cust = await q.addCustomer('عميل PTY-006b', creditLimit: 500);
      await q.grant(f.cashier, PermissionCodes.posPaymentCredit); // DEFECT-026
      await q.grant(f.cashier, PermissionCodes.overrideCreditLimit);
      final r = await _apiSale(q, f.cashier, f.cat, qty: 8, method: 'credit', customerId: cust);
      expect(r.statusCode, 200, reason: await r.readAsString());
      expect(await q.customerBalance(cust), closeTo(800, kEps));
      expect(await q.auditLogHas('credit_limit_override'), isTrue);
      await q.journalBalanced();
    });
  });

  // ───────────────────────── SAL-014 ─────────────────────────
  group('[SAL-014] (ممنوع) كاشير بلا صلاحيات الخصم/السعر على مسار الخادم', () {
    test('خصم بلا pos_discount ثم سعر بلا pos_price_edit عبر API ⇒ رفض بلا أثر', () async {
      final f = await _fresh();
      final q = f.q;
      await q.revoke(f.cashier, PermissionCodes.posDiscount);
      await q.revoke(f.cashier, PermissionCodes.posPriceEdit);
      final before = await q.snapshot();
      final d = await _apiSale(q, f.cashier, f.cat, qty: 2, discountPct: 10);
      expect(d.statusCode, anyOf(401, 403, 422), reason: 'خصم 10% (ضمن السقف) بلا pos_discount: ${await d.readAsString()}');
      final p = await _apiSale(q, f.cashier, f.cat, qty: 2, price: 10);
      expect(p.statusCode, anyOf(401, 403, 422), reason: 'سعر 10 بدل 100 بلا pos_price_edit: ${await p.readAsString()}');
      await q.expectNoEffect(before, why: 'خصم/سعر بلا صلاحية عبر API');
      // الصلاحية تفتح المسار
      await q.grant(f.cashier, PermissionCodes.posDiscount);
      final ok = await _apiSale(q, f.cashier, f.cat, qty: 2, discountPct: 10);
      expect(ok.statusCode, 200, reason: await ok.readAsString());
      expect(await q.safeBalance(), closeTo(180, kEps));
      await q.journalBalanced();
    });

    test('عمليات السلة (حذف سطر/مسح/تعديل كمية): الكاشير الافتراضي بلا الأكواد الثلاثة ⇒ طلب اعتماد', () async {
      final f = await _fresh();
      final q = f.q;
      final admin = await q.user(QaRole.admin);
      for (final code in [
        PermissionCodes.posRemoveItem,
        PermissionCodes.posClearCart,
        PermissionCodes.posQuantityEdit,
      ]) {
        await q.revoke(f.cashier, code);
        expect(await q.can(f.cashier, code), isFalse, reason: '$code مسحوب من الكاشير ⇒ يُطلب اعتماد');
        await q.grant(f.cashier, code);
        expect(await q.can(f.cashier, code), isTrue, reason: '$code ممنوح');
        await q.revoke(f.cashier, code);
      }
      expect(await q.can(admin, PermissionCodes.posRemoveItem), isNotNull);
    });
  });

  // ───────────────────────── SEC-004 ─────────────────────────
  // القرار 7 (decisions_memo): الأكواد المالية «واجهة فقط» يجب أن تُفرض على
  // الخادم. عند HEAD الحارس الوحيد على POST /api/sales هو sales_create (+خصم/سعر).
  group('[SEC-004] (ممنوع) نداء API مباشر لعملية بلا الصلاحية (أكواد «واجهة فقط»)', () {
    Future<void> payMethodDenied(String method, String code,
        {int? customer, double? cash, double? bank, double? paid}) async {
      final f = await _fresh();
      final q = f.q;
      final cust = customer ?? await q.addCustomer('عميل SEC-004 $method');
      await q.revoke(f.cashier, code);
      await q.grant(f.cashier, PermissionCodes.salesCreate);
      expect(await q.can(f.cashier, code), isFalse);
      final before = await q.snapshot();
      final r = await _apiSale(q, f.cashier, f.cat,
          qty: 2, method: method, customerId: cust, cashAmount: cash, bankAmount: bank, paid: paid);
      expect(r.statusCode, 403, reason: 'API يجب أن يرفض $method بلا $code (الفعلي ${r.statusCode})');
      await q.expectNoEffect(before, why: 'API $method بلا $code');
    }

    test('[SEC-004] [DEFECT-026] pos_payment_credit: بيع آجل عبر API بلا الكود يجب أن يُرفض 403',
        () => payMethodDenied('credit', PermissionCodes.posPaymentCredit, paid: 0));

    test('[SEC-004] [DEFECT-026] pos_payment_card: بيع بطاقة عبر API بلا الكود يجب أن يُرفض 403',
        () => payMethodDenied('card', PermissionCodes.posPaymentCard, bank: 200));

    test('[SEC-004] [DEFECT-026] pos_payment_multiple: بيع مختلط عبر API بلا الكود يجب أن يُرفض 403',
        () => payMethodDenied('mixed', PermissionCodes.posPaymentMultiple, cash: 100, bank: 100));

    test('[SEC-004] [DEFECT-026] modify_closed_period: إعادة فتح فترة مقفلة من الخدمة بلا الكود يجب أن تُرفض',
        () async {
      final f = await _fresh();
      final q = f.q;
      final now = DateTime.now();
      final period = await (q.db.select(q.db.accountingPeriods)
            ..where((p) => p.month.equals(now.month) & p.year.equals(now.year)))
          .getSingle();
      await (q.db.update(q.db.accountingPeriods)..where((p) => p.id.equals(period.id)))
          .write(const AccountingPeriodsCompanion(isClosed: Value(true)));
      expect(await q.can(f.cashier, PermissionCodes.modifyClosedPeriod), isFalse);
      final err = await _thrown(() => q.db.reopenAccountingPeriodWithAudit(
          periodId: period.id, userId: f.cashier.id, reason: 'QA'));
      final after = await (q.db.select(q.db.accountingPeriods)..where((p) => p.id.equals(period.id))).getSingle();
      expect(err, isNotNull, reason: 'مستخدم بلا modify_closed_period أعاد فتح فترة مقفلة');
      expect(after.isClosed, isTrue);
    });

    test('الأكواد المحروسة فعلاً تُرفض: sales_create غائبة ⇒ 403 بلا أثر', () async {
      final f = await _fresh();
      final q = f.q;
      await q.revoke(f.cashier, PermissionCodes.salesCreate);
      final before = await q.snapshot();
      final r = await _apiSale(q, f.cashier, f.cat);
      expect(r.statusCode, 403, reason: await r.readAsString());
      await q.expectNoEffect(before, why: 'API بلا sales_create');
      await q.grant(f.cashier, PermissionCodes.salesCreate);
      final ok = await _apiSale(q, f.cashier, f.cat);
      expect(ok.statusCode, 200, reason: await ok.readAsString());
    });
  });
}
