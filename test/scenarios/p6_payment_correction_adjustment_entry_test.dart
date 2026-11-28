// موجة التوفيق (قرار المحاسب 2026-11-28 م6): تصحيح طريقة الدفع = قيد تسوية
// واحد بين حسابي الدفع بتاريخ التصحيح، بلا عكس لقيد البيع ولا إعادة ترحيل،
// ولا يُحتسب بيعاً أو قبضاً جديداً، ويُفحص بتاريخ التصحيح لا بتاريخ الفاتورة.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';

import 'scenario_world.dart';

const _refType = 'sales_invoice_payment_correction';

void main() {
  late ScenarioWorld w;
  late int product;
  late int customer;
  late int invoiceId;

  Future<List<JournalEntryData>> corrections() =>
      (w.db.select(w.db.journalEntries)
            ..where((e) =>
                e.referenceType.equals(_refType) &
                e.referenceId.equals(invoiceId))
            ..orderBy([(e) => OrderingTerm.asc(e.id)]))
          .get();

  Future<List<JournalEntryData>> saleEntries() => (w.db.select(w.db.journalEntries)
        ..where((e) =>
            (e.referenceType.equals('sale') |
                e.referenceType.equals('sales_invoice')) &
            e.referenceId.equals(invoiceId)))
      .get();

  Future<int> count(String sql) async =>
      ((await w.db.customSelect(sql).getSingle()).data.values.first as num).toInt();

  Future<int> acctOf(String type) async {
    final s = (await w.db.getDefaultSafeByType(type))!;
    return s.linkedAccountId ?? (await w.db.getLeafAccountByPurpose(type))!.id;
  }

  /// (accountId → مدين، دائن) لسطور قيدٍ واحد.
  Future<Map<int, ({double d, double c})>> linesOf(int entryId) async {
    final ls = await (w.db.select(w.db.journalEntryLines)
          ..where((l) => l.entryId.equals(entryId)))
        .get();
    final m = <int, ({double d, double c})>{};
    for (final l in ls) {
      final o = m[l.accountId] ?? (d: 0.0, c: 0.0);
      m[l.accountId] = (d: o.d + l.debit, c: o.c + l.credit);
    }
    return m;
  }

  Future<void> correct(String method,
          {double? cash, double? bank, double? click}) =>
      w.db.updateSalesInvoicePayment(invoiceId, method, null,
          newCashAmount: cash,
          newBankAmount: bank,
          newClickAmount: click,
          reason: 'أخطأ الكاشير في الوسيلة',
          userId: w.userId);

  setUp(() async {
    w = await ScenarioWorld.create();
    await w.grant(PermissionCodes.salesInvoiceCorrectPayment);
    product = await w.addProduct('P6A', price: 100, cost: 60, stock: 100);
    customer = await w.addCustomer('عميل التصحيح');
    // دَين سابق ليكون parties.balance رقماً غير صفري يُثبت أن التصحيح لا يمسّه.
    await w.sell([w.line(product, 5, 100)],
        customerId: customer, method: 'credit', paid: 0);
    final s = await w.sell([w.line(product, 10, 100)], customerId: customer);
    invoiceId = s.invoiceId!;
  });

  tearDown(() => w.dispose());

  test('نقد 1000 ← بطاقة: قيد تسوية واحد، قيد البيع كما هو، بلا عكس', () async {
    final bankSafe = (await w.db.getDefaultSafeByType('bank'))!;
    final saleBefore = await saleEntries();
    final cashBefore = await w.safeBalance();
    final bankBefore = await w.safeBalance(bankSafe.id);
    final balBefore = await w.partyBalance(customer);
    final stBefore = await count('select count(*) from safe_transactions');
    final stockBefore = await w.stock(product);
    final jeBefore = await count('select count(*) from journal_entries');
    final beforeInv = (await w.db.getSalesInvoiceById(invoiceId))!;
    // الحالة المقفلة (بعد الترحيل/إقفال الوردية) هي موضوع م6: نقفلها صراحةً.
    await (w.db.update(w.db.salesInvoices)..where((i) => i.id.equals(invoiceId)))
        .write(const SalesInvoicesCompanion(isLocked: Value(true)));
    expect((await w.db.getSalesInvoiceById(invoiceId))!.isLocked, isTrue);
    expect(beforeInv.paid, closeTo(1000, kEps));
    expect(saleBefore, hasLength(1));

    final t0 = DateTime.now();
    await correct('card');
    final t1 = DateTime.now();

    // قيد البيع نفسه: المعرّف والحالة، ولا عكس.
    final saleAfter = await saleEntries();
    expect(saleAfter.map((e) => e.id), saleBefore.map((e) => e.id));
    expect(saleAfter.single.isDeleted, isFalse);
    expect(saleAfter.single.isPosted, isTrue);
    expect(await count("select count(*) from journal_entries where reference_type='reversal'"), 0);
    // عدد القيود: +1 فقط (قيد التسوية).
    expect(await count('select count(*) from journal_entries'), jeBefore + 1);

    final cs = await corrections();
    expect(cs, hasLength(1));
    final e = cs.single;
    expect(e.isPosted, isTrue);
    expect(e.entryDate.isBefore(t0.subtract(const Duration(seconds: 1))), isFalse);
    expect(e.entryDate.isAfter(t1.add(const Duration(seconds: 1))), isFalse);
    expect(e.description, allOf(contains('أخطأ الكاشير'), contains('تصحيح')));
    expect(e.globalId, isNotNull);
    final lines = await linesOf(e.id);
    final cashAcc = await acctOf('cash');
    final bankAcc = await acctOf('bank');
    expect(lines, hasLength(2));
    expect(lines[bankAcc]!.d, closeTo(1000, kEps));
    expect(lines[bankAcc]!.c, closeTo(0, kEps));
    expect(lines[cashAcc]!.c, closeTo(1000, kEps));
    expect(lines[cashAcc]!.d, closeTo(0, kEps));

    // الخزنتان ±1000، والعميل لم يتغير، ولا مخزون، وحركتان فقط payment_adjustment.
    expect(await w.safeBalance(), closeTo(cashBefore - 1000, kEps));
    expect(await w.safeBalance(bankSafe.id), closeTo(bankBefore + 1000, kEps));
    expect(await w.partyBalance(customer), closeTo(balBefore, kEps));
    expect(await w.stock(product), closeTo(stockBefore, kEps));
    expect(await count('select count(*) from safe_transactions'), stBefore + 2);
    expect(
        await count(
            "select count(*) from safe_transactions where category='payment_adjustment'"),
        2);

    // الفاتورة: الوسيلة والساقان تغيّرت، paid وقفلها وبصمتها سليمة.
    final after = (await w.db.getSalesInvoiceById(invoiceId))!;
    expect(after.paymentMethod, 'card');
    expect(after.bankPaid, closeTo(1000, kEps));
    expect(after.cashPaid, closeTo(0, kEps));
    expect(after.paid, closeTo(1000, kEps));
    expect(after.isLocked, isTrue);
    expect(after.total, beforeInv.total);

    // الأستاذ متزن (كل قيد، والمجموع، وميزان المراجعة).
    expect(await w.unbalancedEntries(), isEmpty);
    final jt = await w.journalTotals();
    expect(jt.debit, closeTo(jt.credit, kEps));
    final tb = await w.trialBalanceTotals();
    expect(tb.debit, closeTo(tb.credit, kEps));
  });

  test('مختلط: 600/400 ثم 100/900 ⇒ قيد تسوية بالفروق لكل تصحيح، ومعرّفان مختلفان',
      () async {
    await correct('mixed', cash: 600, bank: 400);
    var cs = await corrections();
    expect(cs, hasLength(1));
    var l = await linesOf(cs.single.id);
    expect(l[await acctOf('bank')]!.d, closeTo(400, kEps));
    expect(l[await acctOf('cash')]!.c, closeTo(400, kEps));

    await correct('mixed', cash: 100, bank: 900);
    cs = await corrections();
    expect(cs, hasLength(2));
    expect(cs[0].globalId, isNot(cs[1].globalId));
    expect(cs[0].entryNumber, isNot(cs[1].entryNumber));
    l = await linesOf(cs[1].id);
    expect(l, hasLength(2));
    expect(l[await acctOf('bank')]!.d, closeTo(500, kEps));
    expect(l[await acctOf('cash')]!.c, closeTo(500, kEps));
    final inv = (await w.db.getSalesInvoiceById(invoiceId))!;
    expect(inv.cashPaid, closeTo(100, kEps));
    expect(inv.bankPaid, closeTo(900, kEps));
    // قيد البيع واحد لم يُعكس.
    expect(await saleEntries(), hasLength(1));
    expect(await w.unbalancedEntries(), isEmpty);
  });

  test('إعادة تشغيل التصحيح نفسه لا تكرر القيد ولا الخزنة', () async {
    await correct('card');
    final je = await count('select count(*) from journal_entries');
    final st = await count('select count(*) from safe_transactions');
    final cash = await w.safeBalance();
    await expectLater(correct('card'), throwsA(isA<StateError>()));
    expect(await corrections(), hasLength(1));
    expect(await count('select count(*) from journal_entries'), je);
    expect(await count('select count(*) from safe_transactions'), st);
    expect(await w.safeBalance(), cash);
  });

  test('الآجل والرصيد الدائن مرفوضان كما كان ولا قيد تسوية', () async {
    final c = await w.addCustomer('آجل');
    final credit = await w.sell([w.line(product, 1, 100)],
        customerId: c, method: 'credit', paid: 0);
    await expectLater(
        w.db.updateSalesInvoicePayment(credit.invoiceId!, 'card', null,
            reason: 'x', userId: w.userId),
        throwsA(isA<StateError>()));
    await expectLater(correct('credit_balance'), throwsA(isA<StateError>()));
    await expectLater(correct('credit'), throwsA(isA<StateError>()));
    expect(await corrections(), isEmpty);
  });

  group('الفترة تُفحص بتاريخ التصحيح لا بتاريخ الفاتورة', () {
    Future<void> setClosed(int year, int month, bool closed) async {
      final upd = await (w.db.update(w.db.accountingPeriods)
            ..where((p) => p.month.equals(month) & p.year.equals(year)))
          .write(AccountingPeriodsCompanion(isClosed: Value(closed)));
      expect(upd, greaterThan(0), reason: 'فترة $year-$month غير مبذورة');
    }

    test('فاتورة في شهر مقفل تُصحَّح بنجاح ما دام اليوم مفتوحاً', () async {
      final now = DateTime.now();
      final old = DateTime(now.year, now.month - 1, 15);
      final s = await w.sell([w.line(product, 10, 100)],
          customerId: customer, date: old);
      invoiceId = s.invoiceId!;
      await setClosed(old.year, old.month, true);

      await correct('card');

      final cs = await corrections();
      expect(cs, hasLength(1));
      expect(cs.single.entryDate.month, now.month); // بتاريخ التصحيح لا الفاتورة
      expect((await w.db.getSalesInvoiceById(invoiceId))!.paymentMethod, 'card');
      expect(await saleEntries(), hasLength(1));
      expect(await w.unbalancedEntries(), isEmpty);
    });

    test('شهر اليوم مقفل ⇒ مرفوض بلا أي تغيير', () async {
      final now = DateTime.now();
      final cashBefore = await w.safeBalance();
      final je = await count('select count(*) from journal_entries');
      final st = await count('select count(*) from safe_transactions');
      await setClosed(now.year, now.month, true);

      await expectLater(correct('card'),
          throwsA(predicate((e) => e.toString().contains('فترة محاسبية مغلقة'))));

      expect(await corrections(), isEmpty);
      expect(await count('select count(*) from journal_entries'), je);
      expect(await count('select count(*) from safe_transactions'), st);
      expect(await w.safeBalance(), cashBefore);
      expect((await w.db.getSalesInvoiceById(invoiceId))!.paymentMethod, 'cash');
    });

    test('سنة اليوم المالية مقفلة ⇒ مرفوض', () async {
      await (w.db.update(w.db.fiscalYears)).write(const FiscalYearsCompanion(isClosed: Value(true)));
      await expectLater(correct('card'),
          throwsA(predicate((e) => e.toString().contains('سنة مالية مغلقة'))));
      expect(await corrections(), isEmpty);
    });
  });
}
