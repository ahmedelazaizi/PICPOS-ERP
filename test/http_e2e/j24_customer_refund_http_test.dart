// J24 (موجة الاسترداد د، م12): منعُ التجاوز المتزامن بين الفروع على PostgreSQL
// الحقيقيّ عبر HTTP: طلباتٌ متوازية على `POST /api/vouchers/payment` بفئة
// `customer_refund` من جهازين (فرعين) لعميلين، **ومجموعُ ما نُفِّذ ≤ السقف**
// لكلّ عميل (السقف = الدائن − غير المحصَّل = ٦٠٠٫٠٠٠).
//
// الضمانُ: `SELECT … FROM parties WHERE id = ? FOR UPDATE` داخل معاملة الصرف
// قبل حساب السقف (`customer_refund_service.dart`)، وترتيبُ الأقفال: الطرف ثمّ
// الخزنة. يُشغَّل بـ`tool/pg/run_http_e2e.ps1 -Only j24_customer_refund_http_test.dart`.
@Tags(['needs_postgres', 'http_e2e'])
@Timeout(Duration(minutes: 20))
library;

import 'dart:io' show HttpOverrides;

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database_barrel.dart';
import 'package:picpos_erp/services/api/api_rate_limiter.dart';

import 'http_dsl.dart';
import 'pg_fleet.dart';

void main() {
  PgFleet.bindEnvironment();
  setUpAll(() => HttpOverrides.global = null);
  late PgFleet f;
  late int branch2;
  var seq = 0;

  setUpAll(() async {
    f = await PgFleet.build();
    // المنح الافتراضيّ لـ`customer_refund` لمدير النظام وحده؛ هنا يُمنح الدوران
    // (مدير الفرع والكاشير) صراحةً كما سيمنحه المالك لأمين الصندوق المخوَّل.
    for (final role in const ['مدير فرع', 'كاشير']) {
      await f.grant(role, const ['customer_refund', 'treasury_payments_create']);
    }
    branch2 = await f.serverDb
        .into(f.serverDb.branches)
        .insert(BranchesCompanion.insert(name: 'الفرع الثاني'));
  });
  tearDownAll(() => f.dispose());

  /// عميلٌ دائنٌ ١٠٠٠ منها شيكٌ واردٌ غير محصَّل ٤٠٠ ⇒ المتاح للاسترداد ٦٠٠.
  Future<({int id, String gid})> customer(String name) async {
    final db = f.serverDb;
    final id = await db.insertParty(PartiesCompanion.insert(
        name: name, isCustomer: const Value(true)));
    await db.adjustPartyBalance(id, -1000);
    await db.into(db.commercialPapers).insert(CommercialPapersCompanion.insert(
        paperNumber: 'J24-$id',
        type: 'cheque',
        direction: 'received',
        partyId: id,
        amount: 400,
        issueDate: DateTime(2026, 8, 1),
        dueDate: DateTime(2026, 9, 1)));
    return (id: id, gid: (await db.getPartyById(id))!.globalId!);
  }

  Map<String, dynamic> body(({int id, String gid}) c, double amount, int branch) => {
        'kind': 'payment',
        'mode': 'standard',
        'globalId': 'j24-${seq++}-${DateTime.now().microsecondsSinceEpoch}',
        'amount': amount,
        'category': 'customer_refund',
        'description': 'استرداد J24',
        'partyId': c.id,
        'partyGlobalId': c.gid,
        'safeId': f.cashSafeId,
        'branchId': branch,
        'reason': 'استرداد عربون J24',
      };

  Future<double> balanceOf(int id) async =>
      f.num1('SELECT balance FROM parties WHERE id=$id');
  Future<double> refundedOf(int id) async => f.num1(
      "SELECT coalesce(sum(amount),0) FROM safe_transactions WHERE party_id=$id AND category='customer_refund'");

  test('J24.1 طلبان متزامنان ٦٠٠ + ٦٠٠ من فرعين على السقف ٦٠٠: ينجح أحدُهما فقط',
      () async {
    ApiRateLimiter.reset();
    final a = await customer('J24 عميل أ');
    final pa = await f.peer(f.cashier);
    final pb = await f.peer(f.manager);
    expect((await pa.login('cashier', kCashPw)).status, 200);
    expect((await pb.login('manager', kMgrPw)).status, 200);
    final dl0 = await f.num1(
        'SELECT deadlocks FROM pg_stat_database WHERE datname=current_database()');
    final safe0 = await f.num1('SELECT balance FROM safes WHERE id=${f.cashSafeId}');

    final r = await Future.wait([
      pa.post('/api/vouchers/payment', body(a, 600, f.branch1)),
      pb.post('/api/vouchers/payment', body(a, 600, branch2)),
    ]);
    // ignore: avoid_print
    print('J24.1 statuses=${r.map((x) => x.status)} '
        'refunded=${await refundedOf(a.id)} balance=${await balanceOf(a.id)}');
    final ok = r.where((x) => x.status == 200 || x.status == 201).length;
    expect(ok, 1, reason: 'statuses: ${r.map((x) => '${x.status} ${x.body}')}');
    expect(r.where((x) => x.status == 422).length, 1);
    expect(await refundedOf(a.id), lessThanOrEqualTo(600.0));
    expect(await refundedOf(a.id), closeTo(600.0, 0.0005));
    expect(await balanceOf(a.id), closeTo(-400.0, 0.0005));
    expect(await f.num1('SELECT balance FROM safes WHERE id=${f.cashSafeId}'),
        closeTo(safe0 - 600, 0.0005));
    expect(
        await f.num1(
            'SELECT deadlocks FROM pg_stat_database WHERE datname=current_database()'),
        dl0,
        reason: 'لا جمودَ في PostgreSQL (الطرف ثمّ الخزنة)');
    await f.checkInvariants(ctx: 'J24.1');
  });

  test('J24.2 عميلان × ٦ طلبات من جهازين وفرعين متوازية: مجموع ما نُفِّذ ≤ ٦٠٠ لكلٍّ',
      () async {
    ApiRateLimiter.reset();
    final b = await customer('J24 عميل ب');
    final c = await customer('J24 عميل ج');
    final pa = await f.peer(f.cashier);
    final pb = await f.peer(f.manager);
    expect((await pa.login('cashier', kCashPw)).status, 200);
    expect((await pb.login('manager', kMgrPw)).status, 200);
    final dl0 = await f.num1(
        'SELECT deadlocks FROM pg_stat_database WHERE datname=current_database()');
    final safe0 = await f.num1('SELECT balance FROM safes WHERE id=${f.cashSafeId}');

    // ٦ × ٢٠٠ = ١٢٠٠ مطلوبة لكلّ عميل والسقف ٦٠٠ ⇒ ٣ تنجح بالضبط لكلٍّ.
    final futures = <Future<ApiResp>>[];
    for (var i = 0; i < 6; i++) {
      futures.add(pa.post('/api/vouchers/payment', body(b, 200, f.branch1)));
      futures.add(pb.post('/api/vouchers/payment', body(b, 200, branch2)));
      futures.add(pb.post('/api/vouchers/payment', body(c, 200, branch2)));
      futures.add(pa.post('/api/vouchers/payment', body(c, 200, f.branch1)));
    }
    final r = await Future.wait(futures);
    final statuses = r.map((x) => x.status).toList()..sort();
    final refundedB = await refundedOf(b.id);
    final refundedC = await refundedOf(c.id);
    // ignore: avoid_print
    print('J24.2 statuses=$statuses refundedB=$refundedB refundedC=$refundedC '
        'balanceB=${await balanceOf(b.id)} balanceC=${await balanceOf(c.id)}');
    expect(refundedB, lessThanOrEqualTo(600.0), reason: 'تجاوز السقف: $refundedB');
    expect(refundedC, lessThanOrEqualTo(600.0), reason: 'تجاوز السقف: $refundedC');
    expect(refundedB, closeTo(600.0, 0.0005));
    expect(refundedC, closeTo(600.0, 0.0005));
    expect(await balanceOf(b.id), closeTo(-400.0, 0.0005));
    expect(await balanceOf(c.id), closeTo(-400.0, 0.0005));
    expect(r.where((x) => x.status == 200 || x.status == 201).length, 6);
    expect(r.where((x) => x.status == 422).length, 18);
    expect(await f.num1('SELECT balance FROM safes WHERE id=${f.cashSafeId}'),
        closeTo(safe0 - 1200, 0.0005));
    expect(
        await f.num1(
            'SELECT deadlocks FROM pg_stat_database WHERE datname=current_database()'),
        dl0,
        reason: 'لا جمودَ في PostgreSQL (الطرف ثمّ الخزنة)');
    await f.checkInvariants(ctx: 'J24.2');
  });

  test('J24.3 طلبٌ واحدٌ ضمن السقف يمرّ فوق السقف يُرفض برسالةٍ حقيقيّة', () async {
    ApiRateLimiter.reset();
    final d = await customer('J24 عميل د');
    final pa = await f.peer(f.cashier);
    expect((await pa.login('cashier', kCashPw)).status, 200);
    final over = await pa.post('/api/vouchers/payment', body(d, 600.001, f.branch1));
    expect(over.status, 422, reason: over.body);
    expect(over.body, contains('600.000'));
    expect(over.body, contains('600.001'));
    expect(await refundedOf(d.id), 0);
    final ok = await pa.post('/api/vouchers/payment', body(d, 600, f.branch1));
    expect(ok.status == 200 || ok.status == 201, isTrue, reason: ok.body);
    expect(await refundedOf(d.id), closeTo(600.0, 0.0005));
  });
}
