// ═══════════════════════════════════════════════════════════════════════════
// جرد التقريب (ح-5 الخطوة أ) — إعادة تقييم العملات الأجنبية غير المحققة
// (fx_revaluation_dao.dart:183-361).
// ═══════════════════════════════════════════════════════════════════════════
//
// المولِّد يتجاهل فرق الفاتورة الواحدة دون 0.01 (`:261,:290`) ثم يتجاهل مجموع
// الحساب دون 0.01 (`:313`) بينما يُبقي سطر فروق الصرف (`:323-328`) بكامل مدينه
// ودائنه. فإن اجتمع على حساب مورد واحد فرقان بعملتين بإشارتين متعاكستين وصافيهما
// دون 0.01 بقي سطر فروق الصرف وحده بمدين ≠ دائن. المرجع: .agents/qa/
// rounding_inventory_report.md. الإدخال: فاتورتا مورد واحد (دولار +0.012 ويورو −0.011).
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../helpers/rounding_inventory_probe.dart';

void main() {
  late AppDatabase db;
  late RoundingProbe probe;
  late int usd;
  late int eur;
  late int supplierId;
  late int userId;
  late int warehouseId;

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    probe = RoundingProbe(db);
    userId = (await (db.select(db.users)..limit(1)).getSingle()).id;
    warehouseId = (await db.getDefaultWarehouse())!.id;
    Future<int> cur(String code, String gid) async => (await db
            .into(db.currencies)
            .insertReturning(CurrenciesCompanion.insert(
              code: code,
              name: code,
              symbol: code,
              exchangeRate: const Value(50),
              globalId: Value(gid),
            )))
        .id;
    usd = await cur('USD', 'rnd-usd');
    eur = await cur('EUR', 'rnd-eur');
    final detail = await (db.select(db.accounts)
          ..where((a) => a.accountNature.equals('detail'))
          ..limit(1))
        .getSingle();
    supplierId = await db.into(db.parties).insert(PartiesCompanion.insert(
          name: 'مورد FX',
          isCustomer: const Value(false),
          isSupplier: const Value(true),
          balance: const Value(1000),
          accountId: Value(detail.id),
          currencyId: Value(usd),
          globalId: const Value('rnd-fx-supplier'),
        ));
  });
  tearDown(() => db.close());

  Future<void> purchase(int currencyId, double outstanding) =>
      db.into(db.purchaseInvoices).insert(PurchaseInvoicesCompanion.insert(
            invoiceNumber: 'FX-$currencyId-${DateTime.now().microsecondsSinceEpoch}',
            supplierId: supplierId,
            warehouseId: warehouseId,
            invoiceDate: DateTime(2026, 1, 31),
            subtotal: Value(outstanding),
            total: Value(outstanding),
            paid: const Value(0),
            status: const Value('pending'),
            currencyId: Value(currencyId),
            exchangeRate: const Value(50),
          ));

  Future<PathProbe> revalue() async {
    // دولار: 50/50 × (50.012 − 50) = +0.012 ؛ يورو: 50/50 × (49.989 − 50) = −0.011
    await purchase(usd, 50);
    await purchase(eur, 50);
    return probe.run(() async {
      await db.revalueOpenForeignBalances(
        asOf: DateTime(2026, 1, 31),
        rates: {usd: 50.012, eur: 49.989},
        userId: userId,
      );
    });
  }

  test('الوضع الحالي: فرقان متعاكسان صافيهما 0.001 ⇒ سطر فروق الصرف وحده '
      'ومعه سطر فرق تقريب في القيد وفي عكسه', () async {
    final p = await revalue();
    // ignore: avoid_print
    print(p.describe('X1 fx revaluation opposite signs'));
    expect(p.posted, isTrue, reason: p.describe('X1'));
    expect(p.entries, hasLength(2), reason: 'القيد وعكسه');
    expect(p.roundingLines, 2, reason: p.describe('X1'));
    expect(p.entries.first.roundingNetCreditMinor.abs(), 1);
  });

  test('المواصفة: إعادة التقييم بلا باقٍ قبل الكاتب', () async {
    final p = await revalue();
    expect(p.zeroResidual, isTrue, reason: p.describe('X1'));
  },
      skip: 'DEFECT-219: إعادة تقييم العملات (fx_revaluation_dao.dart:313-328): '
          'باقٍ ±1 وحدة صغرى في القيد وفي عكسه مع فاتورتي مورد واحد بعملتين '
          '(+0.012 دولار و−0.011 يورو): تجاهل مجموع الحساب دون 0.01 مع إبقاء '
          'سطر فروق الصرف بمدينه ودائنه');
}
