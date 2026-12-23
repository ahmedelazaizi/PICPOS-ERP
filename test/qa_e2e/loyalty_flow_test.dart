// LOY — نقاط الولاء: كسبٌ بالمعدّل المضبوط، عكسٌ نسبيّ عند المرتجع/الاستبدال/
// الإلغاء، idempotency، إشارة التعديل اليدويّ، عميل نقدي، برنامجٌ نشطٌ واحد.
// قاعدة حقيقية في الذاكرة + نفس المنسّقات/المستودعات التي تستعملها الشاشات.
@Tags(['qa', 'p0'])
library;

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart' show SaleRequest;
import 'package:picpos_erp/data/repositories/loyalty_repository_impl.dart';

import 'qa_world.dart';

Future<int> _program(QaWorld q, {double rate = 0.1, bool active = true}) =>
    q.db.into(q.db.loyaltyPrograms).insert(LoyaltyProgramsCompanion.insert(
          name: 'برنامج $rate',
          pointsPerUnit: rate,
          redemptionRate: 0.05,
          isActive: Value(active),
        ));

Future<int> _balance(QaWorld q, int customer) async {
  final rows = await (q.db.select(q.db.customerLoyaltyPoints)
        ..where((c) => c.customerId.equals(customer)))
      .get();
  return rows.fold<int>(0, (s, r) => s + r.currentBalance);
}

Future<List<LoyaltyTransaction>> _txs(QaWorld q, int customer) =>
    (q.db.select(q.db.loyaltyTransactions)
          ..where((t) => t.customerId.equals(customer)))
        .get();

void main() {
  late QaWorld q;
  late QaCatalog cat;
  late QaUser cashier;
  late QaUser admin;
  late int cust;

  setUp(() async {
    q = await QaWorld.create();
    cat = await q.seedCatalog();
    cashier = await q.user(QaRole.cashier);
    admin = await q.user(QaRole.admin);
    await q.grant(admin, PermissionCodes.voidPaidInvoice);
    // هذه الاختبارات عن نقاط الولاء لا الصلاحيات: دور «كاشير» الافتراضي بيعٌ
    // فقط، فيُمنح المرتجع والاستبدال هنا صراحةً.
    await q.grant(cashier, PermissionCodes.posReturn);
    await q.grant(cashier, PermissionCodes.posExchange);
    await q.openShift(cashier, opening: 100);
    cust = await q.addCustomer('عميل ولاء');
  });
  tearDown(() => q.dispose());

  test('[LOY-002] الكسب بالمعدّل المضبوط في الشاشة (0.1 ⇒ 10 نقاط على 100)', () async {
    await _program(q, rate: 0.1);
    await q.sell(cashier, [q.line(cat.a, 1, 100)], customerId: cust);
    expect(await _balance(q, cust), 10);
    final t = (await _txs(q, cust)).single;
    expect(t.type, 'earn');
    expect(t.points, 10);
  });

  test('[LOY-003] «عميل نقدي» النظامي وبلا عميل لا يكسبان', () async {
    await _program(q, rate: 1);
    final cashId = await q.db.systemPartyId(kSystemRoleCashCustomer);
    expect(cashId, isNotNull);
    await q.sell(cashier, [q.line(cat.a, 1, 100)], customerId: cashId);
    await q.sell(cashier, [q.line(cat.a, 1, 100)]);
    expect(await q.db.select(q.db.loyaltyTransactions).get(), isEmpty);
  });

  test('[LOY-004a] مرتجع جزئي 25% يعكس 25% من النقاط ويظهر في السجلّ', () async {
    await _program(q, rate: 0.1);
    final inv = await q.sell(cashier, [q.line(cat.a, 4, 100)], customerId: cust);
    expect(await _balance(q, cust), 40);
    expect(await q.returnInvoice(cashier, inv, {cat.a: 1}), isTrue);
    expect(await _balance(q, cust), 30);
    final rev = (await _txs(q, cust)).singleWhere((t) => t.type == 'reverse');
    expect(rev.points, -10);
    expect(rev.saleId, inv);
  });

  test('[LOY-004b] مرتجع كامل يعكس كلّ النقاط (بلا كسر تقريب)', () async {
    await _program(q, rate: 0.1);
    final inv = await q.sell(cashier, [q.line(cat.a, 3, 100)], customerId: cust);
    expect(await _balance(q, cust), 30);
    expect(await q.returnInvoice(cashier, inv, {cat.a: 3}, full: true), isTrue);
    expect(await _balance(q, cust), 0);
  });

  test('[LOY-004c] مرتجع سريع بلا فاتورة لعميل يعكس بالمعدّل', () async {
    await _program(q, rate: 0.1);
    await q.sell(cashier, [q.line(cat.a, 5, 100)], customerId: cust);
    expect(await _balance(q, cust), 50);
    final r = await w_quickReturn(q, cashier);
    expect(r, isTrue);
    expect(await _balance(q, cust), 40);
  });

  test('[LOY-005] إلغاء الفاتورة يعكس الكلّ؛ إلغاءٌ ثانٍ لا يعكس مرّتين', () async {
    await _program(q, rate: 0.1);
    final inv = await q.sell(cashier, [q.line(cat.a, 5, 100)], customerId: cust);
    await q.sell(cashier, [q.line(cat.b, 1, 80)], customerId: cust); // 8 نقاط تبقى
    expect(await _balance(q, cust), 58);
    await q.db.voidSalesInvoice(inv, deletedBy: admin.id);
    expect(await _balance(q, cust), 8);
    await expectLater(q.db.voidSalesInvoice(inv, deletedBy: admin.id), throwsA(anything));
    expect(await _balance(q, cust), 8);
    // استدعاءٌ مباشر مكرَّر للعكس: لا أثر.
    await q.db.reverseLoyaltyForInvoiceVoid(inv);
    expect(await _balance(q, cust), 8);
    expect((await _txs(q, cust)).where((t) => t.type == 'reverse'), hasLength(1));
  });

  test('[LOY-006] الاستبدال: شقّ المردود يعكس بنسبته (4A ثم 1A ⇒ −10)', () async {
    await _program(q, rate: 0.1);
    final inv = await q.sell(cashier, [q.line(cat.a, 4, 100)], customerId: cust);
    await q.exchange(cashier, inv, back: {cat.a: 1}, out: [q.line(cat.b, 1, 80)]);
    expect(await _balance(q, cust), 30);
  });

  test('[LOY-007] عكسُ المرتجع idempotent بمفتاح المرتجع', () async {
    await _program(q, rate: 0.1);
    final inv = await q.sell(cashier, [q.line(cat.a, 4, 100)], customerId: cust);
    await q.db.reverseLoyaltyForReturn(
        originalInvoiceId: inv, returnAmount: 100, returnRef: 'R-1');
    await q.db.reverseLoyaltyForReturn(
        originalInvoiceId: inv, returnAmount: 100, returnRef: 'R-1');
    expect(await _balance(q, cust), 30);
  });

  test('[LOY-008] عجز الرصيد: يُقصّ العكس ولا يهبط تحت الصفر ويُسجَّل العجز', () async {
    final pid = await _program(q, rate: 0.1);
    final inv = await q.sell(cashier, [q.line(cat.a, 1, 100)], customerId: cust);
    final repo = LoyaltyRepositoryImpl(q.db);
    await repo.adjustPoints(customerId: cust, programId: pid, points: -8);
    expect(await _balance(q, cust), 2);
    await q.db.voidSalesInvoice(inv, deletedBy: admin.id);
    expect(await _balance(q, cust), 0);
    final rev = (await _txs(q, cust)).singleWhere((t) => t.type == 'reverse');
    expect(rev.points, -2);
    expect(rev.notes, contains('عجز 8'));
  });

  test('[LOY-009] الخصم اليدوي: adjust بإشارة سالبة، ويُرفض لو أنزل الرصيد تحت الصفر', () async {
    final pid = await _program(q, rate: 0.1);
    await q.sell(cashier, [q.line(cat.a, 5, 100)], customerId: cust);
    final repo = LoyaltyRepositoryImpl(q.db);
    await repo.adjustPoints(customerId: cust, programId: pid, points: -20);
    final adj = (await _txs(q, cust)).singleWhere((t) => t.type == 'adjust');
    expect(adj.points, -20);
    expect(await _balance(q, cust), 30);
    await expectLater(
        repo.adjustPoints(customerId: cust, programId: pid, points: -31),
        throwsA(isA<LoyaltyException>()));
    expect(await _balance(q, cust), 30);
    await repo.adjustPoints(customerId: cust, programId: pid, points: 5);
    expect(await _balance(q, cust), 35);
  });

  test('[LOY-001] برنامجٌ نشطٌ واحد: تفعيل آخر يعطّل السابق', () async {
    final repo = LoyaltyRepositoryImpl(q.db);
    await repo.createLoyaltyProgram(LoyaltyProgramsCompanion.insert(
        name: 'أ', pointsPerUnit: 1, redemptionRate: 0.1));
    await repo.createLoyaltyProgram(LoyaltyProgramsCompanion.insert(
        name: 'ب', pointsPerUnit: 2, redemptionRate: 0.1));
    var progs = await q.db.select(q.db.loyaltyPrograms).get();
    expect(progs.where((p) => p.isActive).map((p) => p.name), ['ب']);
    final a = progs.firstWhere((p) => p.name == 'أ');
    await repo.updateLoyaltyProgram(
        a.id, const LoyaltyProgramsCompanion(isActive: Value(true)));
    progs = await q.db.select(q.db.loyaltyPrograms).get();
    expect(progs.where((p) => p.isActive).map((p) => p.name), ['أ']);
    // المعدّل الذي كتبته الشاشة يُنسخ للحقل القديم.
    expect(progs.firstWhere((p) => p.name == 'ب').pointsPerCurrency, 2);
  });

  test('[LOY-010] حذف برنامج له أرصدة يُرفض برسالة وعدد العملاء؛ بلا أرصدة يُحذف', () async {
    final pid = await _program(q, rate: 1);
    final empty = await _program(q, rate: 1, active: false);
    await q.sell(cashier, [q.line(cat.a, 1, 100)], customerId: cust);
    final repo = LoyaltyRepositoryImpl(q.db);
    await expectLater(
        repo.deleteLoyaltyProgram(pid),
        throwsA(isA<LoyaltyProgramInUseException>()
            .having((e) => e.customers, 'customers', 1)));
    await repo.deleteLoyaltyProgram(empty);
    expect((await q.db.select(q.db.loyaltyPrograms).get()).map((p) => p.id), [pid]);
  });

  test('[LOY-011] برنامج قديم: pointsPerUnit=0 وpointsPerCurrency مضبوط يُقرأ منه', () {
    final p = LoyaltyProgram(
        id: 1,
        name: 'x',
        pointsPerUnit: 0,
        redemptionRate: 0,
        pointsPerCurrency: 0.5,
        minRedeemPoints: 100,
        isActive: true,
        createdAt: DateTime(2020),
        rowVersion: 0);
    expect(loyaltyEffectiveRate(p), 0.5);
  });
}

Future<bool> w_quickReturn(QaWorld q, QaUser u) async {
  final cat = await q.db.select(q.db.products).get();
  final a = cat.firstWhere((p) => p.code == 'A');
  // العميل في المرتجع السريع يُمرَّر عبر SaleRequest؛ المساعد القائم بلا عميل،
  // فنستدعي المسار نفسه مباشرةً.
  final r = await q.w.sales.completeSalesTransaction(SaleRequest(
    items: [q.line(a.id, 1, 100)],
    customerId: (await q.db.select(q.db.parties).get())
        .firstWhere((p) => p.name == 'عميل ولاء')
        .id,
    warehouseId: q.warehouseId,
    userId: u.id,
    paymentMethod: 'cash',
    paidAmount: 100,
    cashAmount: 100,
    taxEnabled: false,
    isReturn: true,
    saleType: 'return',
    cashSafeId: q.cashSafeId,
  ));
  return r.isSuccess;
}




