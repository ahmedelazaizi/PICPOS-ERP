// P3-أ (و-2): قفل الفاتورة الصادرة على مستوى الـDAO/المستودع + استثناء تصحيح
// طريقة الدفع + ختم `source` + رابط المردود + سطرا الوردية.
// العالَمُ هنا بلا `invoice_edit_policy` أصلاً ⇒ الافتراضيُّ `locked`.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/models/return_original_link.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';

import 'scenario_world.dart';

void main() {
  late ScenarioWorld w;
  late int product;
  late int invoiceId;

  Matcher locked() => throwsA(predicate(
      (e) => e is InvoiceLockedException && e.toString() == kInvoiceLockedMessage));

  Future<List<num>> snap() async {
    Future<int> count(String t) async =>
        (await w.db.customSelect('select count(*) c from $t').getSingle())
            .data['c'] as int;
    return [
      await count('journal_entries'),
      await count('stock_movements'),
      await count('sales_invoices'),
      await count('safe_transactions'),
      await w.safeBalance(),
    ];
  }

  Future<SalesInvoiceData> inv() => (w.db.select(w.db.salesInvoices)
        ..where((i) => i.id.equals(invoiceId)))
      .getSingle();

  setUp(() async {
    w = await ScenarioWorld.create(invoiceEditsOpen: false);
    product = await w.addProduct('P3A', price: 100, cost: 60, stock: 50);
    final s = await w.sell([w.line(product, 2, 100)]);
    invoiceId = s.invoiceId!;
  });

  tearDown(() => w.dispose());

  group('locked: كل مسارات الـDAO والمستودع ترفض ولا يتغير شيء', () {
    test('voidSalesInvoice', () async {
      final before = await snap();
      await expectLater(w.db.voidSalesInvoice(invoiceId, deletedBy: w.userId), locked());
      expect(await snap(), before);
      expect((await inv()).status, isNot('voided'));
    });

    test('deleteSalesInvoice', () async {
      final before = await snap();
      await expectLater(w.db.deleteSalesInvoice(invoiceId, deletedBy: w.userId), locked());
      expect(await snap(), before);
    });

    test('updateSalesInvoice (DAO)', () async {
      final before = await snap();
      await expectLater(
          w.db.updateSalesInvoice(
              invoiceId: invoiceId,
              subtotal: 10,
              discount: 0,
              tax: 0,
              total: 10,
              paid: 10,
              paymentMethod: 'cash',
              items: const [],
              userId: w.userId),
          locked());
      expect(await snap(), before);
    });

    test('updateFullSalesInvoice (المستودع)', () async {
      final before = await snap();
      await expectLater(
          w.container.read(salesRepositoryProvider).updateFullSalesInvoice(
                invoiceId: invoiceId,
                userId: w.userId,
                paid: 100,
                paymentMethod: 'cash',
                items: [w.line(product, 1, 100)],
              ),
          locked());
      expect(await snap(), before);
    });

    test('voidInvoice و cancelInvoice (المستودع)', () async {
      final repo = w.container.read(salesRepositoryProvider);
      final before = await snap();
      await expectLater(repo.voidInvoice(invoiceId, userId: w.userId), locked());
      await expectLater(repo.cancelInvoice(invoiceId, userId: w.userId), locked());
      expect(await snap(), before);
    });

    // قُلب بقرار المحاسب ح-7 (P-1): `open` أُسقطت — كان الاختبار «الإلغاء يعمل».
    test('open المخزَّنة لا تفتح الإلغاء (ح-7)', () async {
      InvoiceEditPolicy.debugHonorOpenValue = false;
      addTearDown(() => InvoiceEditPolicy.debugHonorOpenValue = true);
      await w.db.setSetting(kInvoiceEditPolicyKey, kInvoiceEditPolicyOpen);
      await expectLater(w.db.voidSalesInvoice(invoiceId, deletedBy: w.userId), locked());
      expect((await inv()).status, isNot('voided'));
    });

    test('إنشاء الفواتير والمردود لا يمسّهما المنع', () async {
      final second = await w.sell([w.line(product, 1, 100)]);
      expect(second.isSuccess, isTrue);
      expect(await w.returnItems(invoiceId, product, 1), isTrue);
    });
  });

  group('تصحيح طريقة الدفع (الاستثناء الوحيد)', () {
    Future<void> correct({
      String method = 'mixed',
      double? cash = 100,
      double? bank = 100,
      String? reason = 'أخطأ الكاشير في الوسيلة',
      int? userId,
    }) =>
        w.db.updateSalesInvoicePayment(invoiceId, method, null,
            newCashAmount: cash,
            newBankAmount: bank,
            reason: reason,
            userId: userId ?? w.userId);

    test('بلا صلاحية → مرفوض ولا يتغير شيء', () async {
      final before = await snap();
      await expectLater(correct(), throwsA(isA<PermissionDeniedException>()));
      expect(await snap(), before);
    });

    group('بصلاحية sales_invoice_correct_payment', () {
      setUp(() => w.grant(PermissionCodes.salesInvoiceCorrectPayment));

      test('نقل 100.000 من نقد إلى بطاقة: الوسيلة تتغير والإجمالي لا', () async {
        final bankSafe = (await w.db.getDefaultSafeByType('bank'))!;
        final cashBefore = await w.safeBalance();
        final bankBefore = await w.safeBalance(bankSafe.id);
        final paidBefore = (await inv()).paid;

        await correct();

        final after = await inv();
        expect(after.paid, paidBefore); // لا تغيير في إجمالي المدفوع
        expect(after.cashPaid + after.bankPaid + after.clickPaid, closeTo(paidBefore, 0.005));
        expect(after.cashPaid, closeTo(100, 0.005));
        expect(after.bankPaid, closeTo(100, 0.005));
        expect(after.paymentMethod, 'mixed');
        expect(await w.safeBalance(), closeTo(cashBefore - 100, 0.005));
        expect(await w.safeBalance(bankSafe.id), closeTo(bankBefore + 100, 0.005));
        expect(await w.unbalancedEntries(), isEmpty);
        // لا تغيير في مجموع الخزائن: نقلٌ لا قبضٌ جديد.
        final logs = await (w.db.select(w.db.fieldAuditLogs)
              ..where((l) => l.entityType.equals('sales_invoice') & l.entityId.equals(invoiceId)))
            .get();
        expect(logs, isNotEmpty);
        expect(logs.every((l) => l.changeReason == 'أخطأ الكاشير في الوسيلة'), isTrue);
        expect(logs.map((l) => l.fieldKey), contains('payment_method'));
      });

      test('كل المبلغ إلى بطاقة (وسيلة واحدة)', () async {
        await correct(method: 'card', cash: null, bank: null);
        final after = await inv();
        expect(after.paymentMethod, 'card');
        expect(after.bankPaid, closeTo(200, 0.005));
        expect(after.paid, closeTo(200, 0.005));
      });

      test('بلا سبب أو بسبب فارغ → مرفوض', () async {
        final before = await snap();
        await expectLater(correct(reason: null), throwsA(isA<StateError>()));
        await expectLater(correct(reason: '   '), throwsA(isA<StateError>()));
        expect(await snap(), before);
      });

      test('credit هدفاً → مرفوض', () async {
        final before = await snap();
        await expectLater(correct(method: 'credit', cash: null, bank: null),
            throwsA(isA<StateError>()));
        expect(await snap(), before);
      });

      test('مجموع السيقان يخالف المدفوع الأصلي → مرفوض', () async {
        final before = await snap();
        await expectLater(correct(cash: 50, bank: 100), throwsA(isA<StateError>()));
        await expectLater(correct(cash: 150, bank: 100), throwsA(isA<StateError>()));
        expect(await snap(), before);
      });

      test('credit مصدراً (فاتورة آجلة) → مرفوض', () async {
        final c = await w.addCustomer('عميل آجل');
        final credit = await w.sell([w.line(product, 1, 100)],
            customerId: c, method: 'credit', paid: 0);
        await expectLater(
            w.db.updateSalesInvoicePayment(credit.invoiceId!, 'card', null,
                reason: 'x', userId: w.userId),
            throwsA(isA<StateError>()));
      });

      test('غياب خزنة الهدف → خطأ صريح لا تخطٍّ صامت، ولا يتغير شيء', () async {
        await (w.db.update(w.db.safes)..where((s) => s.safeType.equals('bank')))
            .write(const SafesCompanion(isActive: Value(false)));
        final before = await snap();
        final paidBefore = await inv();
        await expectLater(
            correct(),
            throwsA(predicate((e) => e.toString().contains('لم يُصحَّح الدفع'))));
        expect(await snap(), before);
        expect((await inv()).cashPaid, paidBefore.cashPaid);
        expect((await inv()).paymentMethod, paidBefore.paymentMethod);
      });

      test('لا تغيير فعلي → مرفوض', () async {
        await expectLater(correct(method: 'cash', cash: null, bank: null),
            throwsA(isA<StateError>()));
      });

      test('تحت locked يبقى الإلغاء والتعديل مرفوضين رغم الصلاحية', () async {
        await expectLater(w.db.voidSalesInvoice(invoiceId, deletedBy: w.userId), locked());
      });
    });
  });

  group('source', () {
    test('سطح المكتب المحلي → desktop', () async {
      expect((await inv()).source, 'desktop');
    });

    test('المندوب السحابي → cloud_rep (طلب موثوق من الخادم)', () async {
      final r = await w.sales.completeSalesTransaction(SaleRequest(
          items: [w.line(product, 1, 100)],
          warehouseId: w.warehouseId,
          userId: w.userId,
          paymentMethod: 'cash',
          paidAmount: 100,
          taxEnabled: false,
          cashSafeId: w.cashSafeId,
          source: 'cloud_rep'));
      expect(r.isSuccess, isTrue, reason: r.errorMessage);
      final row = (await w.db.getSalesInvoiceById((r as SaleSuccess).invoiceId))!;
      expect(row.source, 'cloud_rep');
    });
  });

  group('original_invoice_id وسطرا الوردية', () {
    test('المردود المرتبط يكتب original_invoice_id ويظهر في سطر «مردود تصحيحي»', () async {
      final orig = await inv();
      final start = DateTime.now().subtract(const Duration(hours: 1));
      final retId = await w.db.createSalesInvoice(
        warehouseId: w.warehouseId,
        userId: w.userId,
        subtotal: 100,
        discount: 0,
        tax: 0,
        total: 100,
        paid: 100,
        paymentMethod: 'cash',
        saleType: 'return',
        notes: buildReturnOriginalLinkNote(orig.id, originalGlobalId: orig.globalId),
        items: [
          SalesInvoiceItemsCompanion.insert(
              invoiceId: 0,
              productId: product,
              quantity: 1,
              unitPrice: 100,
              total: 100,
              costPrice: const Value(60)),
        ],
      );
      final ret = (await w.db.getSalesInvoiceById(retId))!;
      expect(ret.originalInvoiceId, orig.id);
      expect(ret.source, 'desktop');

      final agg = await w.db.getShiftClosingAggregates(
          userId: w.userId, includeAllUsers: false, shiftStart: start);
      expect(agg.sameShiftCorrectiveReturnCount, 1);
      expect(agg.sameShiftCorrectiveReturnValue, closeTo(100, 0.005));
      // الأرقامُ القائمة لا تُمسّ.
      expect(agg.returnsCount, 1);
      expect(agg.salesCount, 1);
      expect(agg.paymentCorrectionCount, 0);
    });

    test('تصحيح الدفع يظهر في سطره المستقل ولا يغيّر عدد المبيعات والمردودات', () async {
      await w.grant(PermissionCodes.salesInvoiceCorrectPayment);
      final start = DateTime.now().subtract(const Duration(hours: 1));
      await w.db.updateSalesInvoicePayment(invoiceId, 'mixed', null,
          newCashAmount: 100, newBankAmount: 100, reason: 'تصحيح', userId: w.userId);
      final agg = await w.db.getShiftClosingAggregates(
          userId: w.userId, includeAllUsers: false, shiftStart: start);
      expect(agg.paymentCorrectionCount, 1);
      expect(agg.paymentCorrectionAmount, closeTo(100, 0.005));
      expect(agg.salesCount, 1);
      expect(agg.returnsCount, 0);
      expect(agg.sameShiftCorrectiveReturnCount, 0);
    });
  });
}
