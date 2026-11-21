// DEFECT-096 — أداة إعادة تصنيف أرصدة المخزون (اختيارية، بخطوتين، لا تعمل
// تلقائياً): معاينة بالأرقام ثم قيد واحد متزن بتاريخ اليوم بعد تأكيد صريح.
// قرار المحاسب: بالتكلفة المتوسطة الحالية، بتاريخ اليوم، دون مساس بالفترات
// المغلقة ودون تعديل أي قيد سابق.
//
// الحالة التاريخية تُحاكى بقيد يدوي يعيد ما كان يفعله الكود القديم: يمحو
// دائن الخام/التام ويحمّله كله على 1136.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/inventory_reclassification.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';
import '../helpers/grant_sales_flow_permissions.dart';

void main() {
  late AppDatabase db;
  late int userId;
  late int plainUserId;
  late int warehouseId;
  late int supplierId;
  final ids = <String, int>{};
  const costs = {'raw_material': 3.250, 'finished_goods': 5.125, 'general': 2.250};

  Future<void> journal(List<(String, double, double)> legs) async {
    await db.createJournalEntry(
      description: 'تهيئة اختبار',
      date: DateTime.now(),
      lines: [
        for (final l in legs)
          JournalLine(
            accountId: (await db.getAccountByCode(l.$1))!.id,
            debit: l.$2,
            credit: l.$3,
          ),
      ],
    );
  }

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    warehouseId = (await db.getDefaultWarehouse())!.id;
    supplierId = await db.insertParty(PartiesCompanion.insert(
      name: 'مورد',
      isCustomer: const Value(false),
      isSupplier: const Value(true),
    ));
    final roleId = await db.into(db.roles).insert(
          RolesCompanion.insert(name: 'مالي', isSystemRole: const Value(false)),
        );
    final plainRoleId = await db.into(db.roles).insert(
          RolesCompanion.insert(name: 'عادي', isSystemRole: const Value(false)),
        );
    await grantSalesFlowPermissions(db, plainRoleId);
    final perm = await (db.select(db.permissions)
          ..where((p) => p.code.equals(PermissionCodes.inventoryReclassify)))
        .getSingle();
    await db.addPermissionToRole(roleId, perm.id);
    userId = await db.createUser(
        username: 'fin', password: 'test123', displayName: 'مالي', roleId: roleId);
    plainUserId = await db.createUser(
        username: 'plain', password: 'other456', displayName: 'عادي', roleId: plainRoleId);
    for (final e in costs.entries) {
      ids[e.key] = await db.insertProduct(ProductsCompanion.insert(
        code: 'R-${e.key}',
        name: 'P-${e.key}',
        salePrice: const Value(100),
        costPrice: const Value(0),
        trackInventory: const Value(true),
        productType: Value(e.key),
      ));
      await db.createPurchaseInvoice(
        supplierId: supplierId,
        warehouseId: warehouseId,
        userId: userId,
        paid: 0,
        paymentMethod: 'credit',
        invoiceDate: DateTime.now(),
        items: [
          PurchaseInvoiceItemsCompanion.insert(
            invoiceId: 0,
            productId: ids[e.key]!,
            quantity: 10,
            unitCost: e.value,
            total: 10 * e.value,
          ),
        ],
      );
    }
    // خروج 4 خام و4 تام و6 بضاعة (حركات مخزون فقط — بلا قيد تكلفة):
    // القيمة المتوقعة: 6×3.250=19.500 · 6×5.125=30.750 · 4×2.250=9.000.
    for (final e in {'raw_material': 4.0, 'finished_goods': 4.0, 'general': 6.0}.entries) {
      await db.adjustStock(
        productId: ids[e.key]!,
        warehouseId: warehouseId,
        quantity: -e.value,
        type: 'sale',
        unitCost: costs[e.key],
      );
    }
    // قيدُ «الكود القديم»: Dr 5211 47.000 / Cr 1136 47.000 كله على 1136.
    await journal([('5211', 47.000, 0), ('1136', 0, 47.000)]);
  });

  tearDown(() => db.close());

  Future<double> net(String code) async {
    final acc = (await db.getAccountByCode(code))!;
    final r = await db.customSelect(
      'SELECT COALESCE(SUM(l.debit),0) AS d, COALESCE(SUM(l.credit),0) AS c '
      'FROM journal_entry_lines l JOIN journal_entries e ON e.id = l.entry_id '
      'WHERE l.account_id = ? AND e.is_deleted = 0',
      variables: [Variable.withInt(acc.id)],
    ).getSingle();
    return (r.data['d'] as num).toDouble() - (r.data['c'] as num).toDouble();
  }

  Future<int> jeCount() async =>
      (await db.select(db.journalEntries).get()).length;

  test('المعاينة: الفرق لكل حساب بثلاث خانات، بلا كتابة', () async {
    final before = await jeCount();
    final p = await db.previewInventoryReclassification();
    expect(await jeCount(), before, reason: 'المعاينة للقراءة فقط');
    final byCode = {for (final r in p.rows) r.code: r};
    // 1131: الأستاذ 32.500 − 0 (القيد القديم لم يمسّه) ⇒ المتوقع 19.500 ⇒ −13.000
    expect(byCode['1131']!.glBalance, closeTo(32.500, 0.0005));
    expect(byCode['1131']!.expectedValue, closeTo(19.500, 0.0005));
    expect(byCode['1131']!.movement, closeTo(-13.000, 0.0005));
    expect(byCode['1134']!.glBalance, closeTo(51.250, 0.0005));
    expect(byCode['1134']!.expectedValue, closeTo(30.750, 0.0005));
    expect(byCode['1134']!.movement, closeTo(-20.500, 0.0005));
    // 1136: الأستاذ 22.500 − 47.000 = −24.500 ؛ المتوقع 9.000 ⇒ +33.500
    expect(byCode['1136']!.glBalance, closeTo(-24.500, 0.0005));
    expect(byCode['1136']!.expectedValue, closeTo(9.000, 0.0005));
    expect(byCode['1136']!.movement, closeTo(33.500, 0.0005));
    expect(p.totalMovement, closeTo(0, 0.0005), reason: 'المجموع الكلي لا يتغير');
    expect(p.residualDrift, closeTo(0, 0.0005));
    expect(p.hasWork, isTrue);
    final now = DateTime.now();
    expect(p.date.year, now.year);
    expect(p.date.month, now.month);
    expect(p.date.day, now.day, reason: 'تاريخ اليوم لا تاريخ سابق');
  });

  test('بلا تأكيد صريح أو برمز قديم أو بلا صلاحية: يُرفض ولا يُكتب شيء', () async {
    final p = await db.previewInventoryReclassification();
    final before = await jeCount();
    await expectLater(
      db.postInventoryReclassification(
          userId: userId, userName: 'مالي', confirmed: false, previewToken: p.token),
      throwsA(isA<InventoryReclassException>()
          .having((e) => e.kind, 'kind', InventoryReclassFailure.notConfirmed)),
    );
    await expectLater(
      db.postInventoryReclassification(
          userId: userId, userName: 'مالي', confirmed: true, previewToken: 'stale'),
      throwsA(isA<InventoryReclassException>()
          .having((e) => e.kind, 'kind', InventoryReclassFailure.stalePreview)),
    );
    await expectLater(
      db.postInventoryReclassification(
          userId: plainUserId, userName: 'عادي', confirmed: true, previewToken: p.token),
      throwsA(isA<InventoryReclassException>()
          .having((e) => e.kind, 'kind', InventoryReclassFailure.permissionDenied)),
    );
    expect(await jeCount(), before);
  });

  test('الترحيل: قيد واحد متزن بتاريخ اليوم، R11 يتحقق، المجموع ثابت، وسجل نشاط', () async {
    final totalBefore =
        await net('1131') + await net('1134') + await net('1136');
    final p = await db.previewInventoryReclassification();
    final before = await jeCount();
    final jeId = await db.postInventoryReclassification(
        userId: userId, userName: 'مالي', confirmed: true, previewToken: p.token);
    expect(jeId, isNotNull);
    expect(await jeCount(), before + 1);
    expect(await net('1131'), closeTo(19.500, 0.0005));
    expect(await net('1134'), closeTo(30.750, 0.0005));
    expect(await net('1136'), closeTo(9.000, 0.0005));
    expect(await net('1131') + await net('1134') + await net('1136'),
        closeTo(totalBefore, 0.0005));
    final lines = await (db.select(db.journalEntryLines)
          ..where((l) => l.entryId.equals(jeId!)))
        .get();
    expect(lines.fold<double>(0, (a, l) => a + l.debit),
        closeTo(lines.fold<double>(0, (a, l) => a + l.credit), 0.0005));
    final je = await (db.select(db.journalEntries)..where((e) => e.id.equals(jeId!)))
        .getSingle();
    final now = DateTime.now();
    expect(je.entryDate.year, now.year);
    expect(je.entryDate.month, now.month);
    expect(je.entryDate.day, now.day);
    final log = await (db.select(db.activityLogs)
          ..where((a) => a.action.equals('inventory_reclassification')))
        .get();
    expect(log, hasLength(1));
    expect(log.single.userId, userId);

    // بعد القيد: لا عمل متبقٍّ، وإعادة التشغيل لا تنشئ قيداً.
    final p2 = await db.previewInventoryReclassification();
    expect(p2.hasWork, isFalse);
    expect(
      await db.postInventoryReclassification(
          userId: userId, userName: 'مالي', confirmed: true, previewToken: p2.token),
      isNull,
    );
    expect(await jeCount(), before + 1);
  });

  test('تاريخ اليوم داخل فترة مقفلة: يُرفض ولا يُكتب قيد', () async {
    final p = await db.previewInventoryReclassification();
    await db
        .update(db.accountingPeriods)
        .write(const AccountingPeriodsCompanion(isClosed: Value(true)));
    final before = await jeCount();
    final closed = await db.previewInventoryReclassification();
    expect(closed.periodClosed, isTrue);
    await expectLater(
      db.postInventoryReclassification(
          userId: userId, userName: 'مالي', confirmed: true, previewToken: p.token),
      throwsA(isA<InventoryReclassException>()
          .having((e) => e.kind, 'kind', InventoryReclassFailure.periodClosed)),
    );
    expect(await jeCount(), before);
  });
}
