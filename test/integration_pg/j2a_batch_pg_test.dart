// ج2-أ على PostgreSQL مؤقت: رفض الرصيد الافتتاحي عند غياب الحساب (تراجع كامل)،
// تداخل السنة المقفلة، بطاقة المُجيَّر إليه، وخطأ التسوية الضريبية الصريح.
// يُتخطّى بلا PG_TEST_DSN (127.0.0.1:55432/picpos_qa_<suite> فقط).
@Tags(['qa'])
library;

import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/fiscal_year_overlap.dart';
import 'package:picpos_erp/data/database/opening_stock_posting.dart';
import 'package:picpos_erp/data/database/vat_reconciliation_error.dart';

import '../pg_e2e/pg_world.dart';

void main() {
  final skip = (Platform.environment['PG_TEST_DSN'] ?? '').isEmpty
      ? 'يتطلب PG_TEST_DSN.'
      : false;
  const to = Timeout(Duration(minutes: 6));

  Future<int> count(AppDatabase db, String t) async =>
      (await db.customSelect('SELECT COUNT(*) AS c FROM $t').getSingle())
          .read<int>('c');

  test('PG ج2-01: غياب الأرصدة الافتتاحية يرفض ويتراجع؛ الربط الكامل يمرّ متوازناً',
      skip: skip, timeout: to, () async {
    final db = await freshPg();
    await db.syncDefaultAccounts();
    final wh = await db.into(db.warehouses).insert(WarehousesCompanion.insert(
        name: 'مخزن PG', isActive: const Value(true)));
    final p = await db.into(db.products).insert(ProductsCompanion.insert(
        code: 'PGJ201', name: 'صنف PG', costPrice: const Value(50),
        trackInventory: const Value(true)));
    await db.adjustStock(
        productId: p, warehouseId: wh, quantity: 10, type: 'opening_stock');
    expect(await count(db, 'journal_entries'), 1);
    final lines = await db.select(db.journalEntryLines).get();
    expect(lines.fold<double>(0, (a, l) => a + l.debit),
        closeTo(lines.fold<double>(0, (a, l) => a + l.credit), 0.001));

    final p2 = await db.into(db.products).insert(ProductsCompanion.insert(
        code: 'PGJ202', name: 'صنف PG2', costPrice: const Value(50),
        trackInventory: const Value(true)));
    await db.customStatement(
        "DELETE FROM account_mappings WHERE purpose = 'opening_equity'");
    await db.customStatement("UPDATE accounts SET code = '318-x' WHERE code = '318'");
    final movesBefore = await count(db, 'stock_movements');
    await expectLater(
      db.adjustStock(
          productId: p2, warehouseId: wh, quantity: 4, type: 'opening_stock'),
      throwsA(predicate((e) => e.toString().contains('الأرصدة الافتتاحية'))),
    );
    expect(await count(db, 'stock_movements'), movesBefore);
    expect((await db.getProductById(p2))!.currentStock, 0);
    expect(await count(db, 'journal_entries'), 1);

    final p3 = await db.into(db.products).insert(ProductsCompanion.insert(
        code: 'PGJ203', name: 'صفري', costPrice: const Value(0),
        trackInventory: const Value(true)));
    await expectLater(
      db.adjustStock(
          productId: p3, warehouseId: wh, quantity: 1, type: 'opening_stock'),
      throwsA(isA<OpeningStockCostRequiredException>()),
    );
    await db.close();
  });

  test('PG ج2-03: تداخل مع مقفلة يُرفض ومتصلة تُقبل', skip: skip, timeout: to,
      () async {
    final db = await freshPg();
    await db.syncDefaultAccounts();
    await db.customStatement('UPDATE fiscal_years SET deleted_at = 1');
    final id = await db.createFiscalYear(
        name: 'مقفلة PG', startDate: DateTime(2050), endDate: DateTime(2050, 12, 31));
    await (db.update(db.fiscalYears)..where((f) => f.id.equals(id))).write(
        const FiscalYearsCompanion(isClosed: Value(true), isCurrent: Value(false)));
    await expectLater(
      db.createFiscalYear(
          name: 'متداخلة',
          startDate: DateTime(2050, 7, 1),
          endDate: DateTime(2051, 6, 30)),
      throwsA(predicate((e) => e.toString().contains('المقفلة'))),
    );
    await expectLater(
      db.ensureFiscalYear(
          name: 'جزئية',
          startDate: DateTime(2050, 7, 1),
          endDate: DateTime(2051, 6, 30)),
      throwsA(isA<FiscalYearOverlapException>()),
    );
    expect(
        await db.createFiscalYear(
            name: 'تالية', startDate: DateTime(2051), endDate: DateTime(2051, 12, 31)),
        greaterThan(0));
    await db.close();
  });

  test('PG ج2-04: بطاقة المُجيَّر إليه = حسابه الفرعي بعد التجيير', skip: skip,
      timeout: to, () async {
    final db = await freshPg();
    await db.syncDefaultAccounts();
    if (await (db.select(db.users)..where((u) => u.id.equals(1))).getSingleOrNull() ==
        null) {
      await db.into(db.users).insert(UsersCompanion.insert(
          id: const Value(1), username: 'usr1', passwordHash: 'x', displayName: 'U1'));
    }
    final cust = await db.insertParty(PartiesCompanion.insert(
        name: 'عميل PG', isCustomer: const Value(true)));
    final sup = await db.insertParty(PartiesCompanion.insert(
        name: 'مورد PG',
        isCustomer: const Value(false),
        isSupplier: const Value(true)));
    final paper = await db.createCommercialPaper(
      paperNumber: 'PG-CHQ-1',
      type: 'cheque',
      direction: 'received',
      partyId: cust,
      amount: 500,
      issueDate: DateTime.now(),
      dueDate: DateTime.now().add(const Duration(days: 30)),
    );
    await db.changePaperStatus(
        paperId: paper, newStatus: 'endorsed', changedBy: 1, endorsedToPartyId: sup);
    expect((await db.getPartyById(sup))!.balance, closeTo(-500, 0.001));
    expect(await db.getPartyBalanceMismatches(), isEmpty);
    await db.close();
  });

  test('PG ج2-05: فشل استعلام مرتجعات المشتريات خطأ صريح', skip: skip,
      timeout: to, () async {
    final db = await freshPg();
    await db.syncDefaultAccounts();
    await db.customStatement('DROP TABLE purchase_returns CASCADE');
    await expectLater(
      db.getVatReconciliationData(year: 2026, month: 5),
      throwsA(isA<VatReconciliationException>()),
    );
    await db.close();
  });
}