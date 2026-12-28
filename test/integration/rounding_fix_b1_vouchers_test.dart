// ═══════════════════════════════════════════════════════════════════════════
// ب-1 / DEFECT-210 و211: السندات (قبض، صرف، تحويل بين حسابين) تُقرِّب المبلغ
// والخصم كلاً على حدة ثم تجمع، فالأسطر الثلاثة متوازنة بالبناء قبل الكاتب،
// والمبلغ المخزَّن في السند نفسه = المبلغ المقيَّد.
// ═══════════════════════════════════════════════════════════════════════════
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/utils/financial_utils.dart';

import '../helpers/rounding_inventory_probe.dart';
import '../helpers/shift_drawer_fixture.dart';
import '../scenarios/scenario_world.dart';

typedef Amt = ({double a, double d});

/// أكثر من ثلاث خانات (تولّد باقياً قبل الإصلاح) و3 خانات فأقل (لا يتغيّر الناتج).
const _hostile = <Amt>[
  (a: 0.3334, d: 0.3334),
  (a: 5.5555, d: 2.2225),
  (a: 100.0004, d: 7.0003),
  (a: 12.3456, d: 0.6667),
  (a: 0.0007, d: 0.0007),
  (a: 1000.1236, d: 333.3333),
];
const _clean = <Amt>[
  (a: 333.333, d: 11.111),
  (a: 0.1, d: 0.2),
  (a: 12.345, d: 0.001),
  (a: 99.999, d: 0.0),
  (a: 0.007, d: 0.007),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ScenarioWorld world;
  late RoundingProbe probe;

  setUp(() async {
    world = await ScenarioWorld.create();
    probe = RoundingProbe(world.db);
    // سند التحويل هنا على حساب النقدية العام 1111، وهو لصاحب «إدارة الخزائن».
    await letManageTreasury(world.db, world.userId);
  });
  tearDown(() async => world.dispose());

  int m(double v) => FinancialUtils.writerMinorUnits(v);

  Future<({PathProbe p, int id})> receipt(Amt x) async {
    final c = await world.addCustomer('عميل ${DateTime.now().microsecondsSinceEpoch}');
    var id = 0;
    final p = await probe.run(() async {
      id = await world.db.createReceiptVoucher(
          amount: x.a,
          discount: x.d,
          category: 'customers',
          partyId: c,
          safeId: world.cashSafeId,
          userId: world.userId);
    });
    return (p: p, id: id);
  }

  Future<({PathProbe p, int id})> payment(Amt x) async {
    final s = await world.addSupplier('مورد ${DateTime.now().microsecondsSinceEpoch}');
    var id = 0;
    final p = await probe.run(() async {
      id = await world.db.createPaymentVoucher(
          amount: x.a,
          discount: x.d,
          category: 'suppliers',
          partyId: s,
          safeId: world.cashSafeId,
          userId: world.userId);
    });
    return (p: p, id: id);
  }

  Future<({PathProbe p, int id})> transfer(Amt x, {required bool isReceipt}) async {
    final cash = (await world.db.getAccountByCode('1111'))!;
    final exp = (await world.db.getAccountByCode('6214'))!;
    var id = 0;
    final p = await probe.run(() async {
      id = await world.db.createAccountTransferVoucher(
          isReceipt: isReceipt,
          amount: x.a,
          discount: x.d,
          treasuryAccountId: cash.id,
          beneficiaryAccountId: exp.id,
          category: 'expense',
          userId: world.userId);
    });
    return (p: p, id: id);
  }

  /// يؤكد: قيد واحد، باقٍ صفر، بلا rounding_difference، Σ مدين = Σ دائن = a+d
  /// بعد تقريب كل منهما على حدة، والمبلغ والخصم المخزَّنان في السند = المقرَّبان.
  Future<void> check(({PathProbe p, int id}) r, Amt x, String label) async {
    final p = r.p;
    expect(p.zeroResidual, isTrue, reason: p.describe(label));
    expect(p.roundingLines, 0, reason: p.describe(label));
    final total = m(x.a) + m(x.d);
    expect(p.entries.single.debitMinor, total, reason: p.describe(label));
    expect(p.entries.single.creditMinor, total, reason: p.describe(label));
    final row = await (world.db.select(world.db.safeTransactions)
          ..where((t) => t.id.equals(r.id)))
        .getSingle();
    expect(FinancialUtils.toMinorUnits(row.amount), m(x.a), reason: label);
    expect(FinancialUtils.toMinorUnits(row.discount), m(x.d), reason: label);
    expect(row.amount, FinancialUtils.writerRound(x.a), reason: label);
  }

  group('ب-1 مبالغ عدائية بأكثر من ثلاث خانات: بلا باقٍ ولا rounding_difference', () {
    for (final x in _hostile) {
      test('قبض ${x.a} + خصم ${x.d}', () async => check(await receipt(x), x, 'rv'));
      test('صرف ${x.a} + خصم ${x.d}', () async => check(await payment(x), x, 'pv'));
      test('تحويل (صرف) ${x.a} + خصم ${x.d}',
          () async => check(await transfer(x, isReceipt: false), x, 'tv-p'));
      test('تحويل (قبض) ${x.a} + خصم ${x.d}',
          () async => check(await transfer(x, isReceipt: true), x, 'tv-r'));
    }
  });

  group('ب-1 انحدار: مبالغ بثلاث خانات فأقل ⇒ الناتج كما كان', () {
    for (final x in _clean) {
      test('قبض/صرف/تحويل ${x.a} + ${x.d}', () async {
        // الصيغة القديمة: إجمالي = round(a + d) خام؛ مع ≤3 خانات يساوي m(a)+m(d).
        expect(m(x.a + x.d), m(x.a) + m(x.d), reason: 'نموذج الصيغة القديمة');
        for (final r in [
          await receipt(x),
          await payment(x),
          await transfer(x, isReceipt: false),
        ]) {
          await check(r, x, 'clean');
          // المخزَّن هو المدخل نفسه تماماً (لا تغيير للمبلغ بثلاث خانات).
          final row = await (world.db.select(world.db.safeTransactions)
                ..where((t) => t.id.equals(r.id)))
              .getSingle();
          expect(row.amount, x.a);
          expect(row.discount, x.d);
        }
      });
    }
  });
}
