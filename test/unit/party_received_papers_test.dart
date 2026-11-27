// `getPartyReceivedPapers` — أساسُ قسم «الشيكات غير المحصَّلة» (P4-أ، قراءةٌ فقط).
//
// يقيس: الواردُ وحدَه (الصادرُ للمورد لا يظهر) · المحذوفةُ مستبعَدةٌ (العيب 12) ·
// مستوى الشركة بلا تصفيةٍ بالفرع (قرار المالك 2026-11-27) · التتابعُ بالاستحقاق · وأنّ تصفيةَ
// الحالات غيرِ المحصَّلة بالمجموعة الواحدة تُنتج الأرقامَ الثلاثة المنتظَرة.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/models/party_balance_breakdown.dart';

void main() {
  late AppDatabase db;
  late int customer;
  late int supplier;
  late int branch1;
  late int branch2;

  setUp(() async {
    db = AppDatabase.forTesting();
    customer = await db
        .into(db.parties)
        .insert(PartiesCompanion.insert(name: 'عميل الشيكات'));
    supplier = await db.into(db.parties).insert(
      PartiesCompanion.insert(name: 'مورد', isSupplier: const Value(true)),
    );
    branch1 = await db
        .into(db.branches)
        .insert(BranchesCompanion.insert(name: 'الفرع 1'));
    branch2 = await db
        .into(db.branches)
        .insert(BranchesCompanion.insert(name: 'الفرع 2'));
  });

  tearDown(() async => db.close());

  Future<int> paper({
    required String number,
    required int partyId,
    String direction = 'received',
    String status = 'pending',
    double amount = 100,
    DateTime? due,
    int? branchId,
    DateTime? deletedAt,
  }) => db.into(db.commercialPapers).insert(
    CommercialPapersCompanion.insert(
      paperNumber: number,
      type: 'cheque',
      direction: direction,
      partyId: partyId,
      amount: amount,
      issueDate: DateTime(2026, 8, 1),
      dueDate: due ?? DateTime(2026, 9, 1),
      status: Value(status),
      branchId: Value(branchId),
      deletedAt: Value(deletedAt),
    ),
  );

  test('الواردُ وحدَه — الصادرُ للمورد لا يظهر في قسم العميل', () async {
    await paper(number: 'IN-1', partyId: customer);
    await paper(number: 'OUT-1', partyId: customer, direction: 'issued');
    await paper(number: 'S-OUT', partyId: supplier, direction: 'issued');

    final got = await db.getPartyReceivedPapers(customer);
    expect(got.map((p) => p.paperNumber), ['IN-1']);
    expect(await db.getPartyReceivedPapers(supplier), isEmpty);
  });

  test('🔴 المحذوفةُ (deletedAt) مستبعَدة (العيب 12)', () async {
    await paper(number: 'LIVE', partyId: customer);
    await paper(
      number: 'GONE',
      partyId: customer,
      deletedAt: DateTime(2026, 9, 5),
    );
    final got = await db.getPartyReceivedPapers(customer);
    expect(got.map((p) => p.paperNumber), ['LIVE']);
  });

  // قرار المالك 2026-11-27: غيرُ المحصَّل على مستوى الشركة — لا تصفيةَ بالفرع.
  // (كان الاختبارُ السابقُ يثبّت «بفرعه أو بلا فرع»؛ استُبدل لأنّه يختبر سلوكاً
  // قرّر المالكُ تغييرَه صراحةً.)
  test('🔴 (أ) شيكان في فرعين مختلفين 250 + 150 ⇒ يظهران معاً 400', () async {
    await paper(number: 'B1', partyId: customer, branchId: branch1, amount: 250);
    await paper(number: 'B2', partyId: customer, branchId: branch2, amount: 150);

    final got = await db.getPartyReceivedPapers(customer);
    expect(got.map((p) => p.paperNumber).toSet(), {'B1', 'B2'});
    expect(got.fold<double>(0, (s, p) => s + p.amount), 400.0);
  });

  test('🔴 (د) ورقةٌ بلا فرعٍ تظهر مع أوراق الفروع', () async {
    await paper(number: 'B1', partyId: customer, branchId: branch1, amount: 250);
    await paper(number: 'NOB', partyId: customer, amount: 70);

    final got = await db.getPartyReceivedPapers(customer);
    expect(got.map((p) => p.paperNumber).toSet(), {'B1', 'NOB'});
    expect(got.fold<double>(0, (s, p) => s + p.amount), 320.0);
  });

  test('🔴 (هـ) محذوفةٌ في فرعٍ آخر لا تظهر مع أنّ الفروع كلَّها تدخل', () async {
    await paper(number: 'B1', partyId: customer, branchId: branch1);
    await paper(
      number: 'GONE2',
      partyId: customer,
      branchId: branch2,
      deletedAt: DateTime(2026, 9, 5),
    );
    final got = await db.getPartyReceivedPapers(customer);
    expect(got.map((p) => p.paperNumber), ['B1']);
  });

  test('🔴 (و) صادرٌ في فرعٍ لا يظهر', () async {
    await paper(number: 'IN', partyId: customer, branchId: branch2);
    await paper(
      number: 'OUT',
      partyId: customer,
      branchId: branch1,
      direction: 'issued',
    );
    final got = await db.getPartyReceivedPapers(customer);
    expect(got.map((p) => p.paperNumber), ['IN']);
  });

  test('مرتَّبةٌ بالاستحقاق تصاعديّاً', () async {
    await paper(number: 'LATE', partyId: customer, due: DateTime(2026, 10, 10));
    await paper(number: 'EARLY', partyId: customer, due: DateTime(2026, 9, 1));
    final got = await db.getPartyReceivedPapers(customer);
    expect(got.map((p) => p.paperNumber), ['EARLY', 'LATE']);
  });

  test('🔴 شيكان غير محصَّلان 400 + محصَّلٌ + مرتدٌّ + ملغى ⇒ الأرقامُ الثلاثة', () async {
    await paper(number: 'P1', partyId: customer, amount: 250);
    await paper(
      number: 'P2',
      partyId: customer,
      amount: 150,
      status: 'deposited',
    );
    await paper(number: 'C', partyId: customer, amount: 999, status: 'cashed');
    await paper(number: 'K', partyId: customer, amount: 999, status: 'collected');
    await paper(number: 'X', partyId: customer, amount: 999, status: 'bounced');
    await paper(number: 'Z', partyId: customer, amount: 999, status: 'cancelled');

    final uncollected = (await db.getPartyReceivedPapers(customer))
        .where((p) => isUncollectedChequeStatus(p.status))
        .map((p) => p.amount)
        .toList();
    final b = partyBalanceBreakdown(
      balance: -1000,
      uncollectedAmounts: uncollected,
    );
    expect((b.credit, b.uncollected, b.availableForRefund), (1000.0, 400.0, 600.0));
    expect(b.uncollectedCount, 2);
  });
}
