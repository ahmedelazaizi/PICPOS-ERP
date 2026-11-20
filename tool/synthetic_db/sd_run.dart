// منسّق التوليد: يمرّ على الأيام المحاكاة بالترتيب الزمني؛ كل يوم داخل نافذة ساعة حقيقية ثم إعادة تأريخ.
// ignore_for_file: avoid_print
import 'sd_catalog.dart';
import 'sd_clock.dart';
import 'sd_core.dart';
import 'sd_infra.dart';
import 'sd_ops.dart';
import 'sd_purchases.dart';
import 'sd_sales.dart';
import 'sd_shifts.dart';
import 'sd_state.dart';
import 'sd_world.dart';

int _nowSec() => DateTime.now().millisecondsSinceEpoch ~/ 1000;

Future<void> runGeneration(SynthWorld w, SynthState s, SimCalendar cal, void Function(String) log) async {
  final db = w.db;
  final sw = Stopwatch()..start();
  final rr = Restamper();
  await rr.init(db);
  final p = s.profile;

  // ───────── الإعداد (قبل اليوم 0) ─────────
  var marks = await rr.marks(db);
  var w0 = _nowSec();
  await seedInfrastructure(w, s, cal);
  await seedCatalog(w, s);
  log('setup: catalog ready (${s.products.length} products, ${s.customers.length} customers, ${s.suppliers.length} suppliers) ${sw.elapsed.inSeconds}s');
  await fundCompany(w, s, cal.start);
  await openingProcurement(w, s, cal.start);
  await seedOpsReference(w, s, cal);
  await rr.apply(db, marks, w0 - 1, _nowSec() + 1, DateTime(cal.start.year, cal.start.month, cal.start.day, 6), spanSeconds: 3600);
  log('setup: opening procurement ${s.counts['purchase_invoices']} purchase invoices ${sw.elapsed.inSeconds}s');

  // ───────── خطة الأيام ─────────
  final n = cal.dayCount;
  final weights = [for (var i = 0; i < n; i++) cal.weight(cal.day(i), dayIndex: i)];
  final salesPlan = allocate(p.salesInvoices, weights);
  final openingPurchases = s.counts['purchase_invoices'] ?? 0;
  final purchasePlan = allocate((p.purchaseInvoices - openingPurchases).clamp(0, 1 << 30), weights);
  final planRng = s.rng.fork('plan');
  final ops = planOps(s, planRng, n);

  final picker = ProductPicker(s.products);
  final rng = s.rng.fork('days');
  final recent = <IssuedInvoice>[];
  final recentPurchases = <int>[];
  // توزيع الزمن على مراحل اليوم (يُطبع مع سجل التقدم لتشخيص البطء).
  final ph = <String, int>{'purch': 0, 'sales': 0, 'treasury': 0, 'ops': 0, 'restamp': 0};
  final lap = Stopwatch()..start();
  void mark(String k) {
    ph[k] = ph[k]! + lap.elapsedMilliseconds;
    lap.reset();
  }

  for (var i = 0; i < n; i++) {
    final day = cal.day(i);
    marks = await rr.marks(db);
    w0 = _nowSec();

    // 1) مشتريات اليوم + مردودات + سداد موردين
    for (var k = 0; k < purchasePlan[i]; k++) {
      await replenish(w, s, rng, day);
    }
    if ((s.counts['purchase_invoices'] ?? 0) > recentPurchases.length) {
      // نحتفظ بآخر فاتورة شراء لمردود محتمل (نجلب أحدث id).
      final r = await db.customSelect('SELECT MAX(id) AS m FROM purchase_invoices').getSingle();
      recentPurchases.add((r.data['m'] as num).toInt());
    }
    final wantReturn = recentPurchases.isNotEmpty && rng.chance(0.09) ? rng.pick(recentPurchases) : null;
    if (rng.chance(0.4)) await paySupplier(w, s, rng, rng.pick(s.suppliers));

    mark('purch');
    // 2) مبيعات الفروع على ورديتين
    var remaining = salesPlan[i];
    for (var bi = 0; bi < s.branches.length; bi++) {
      final b = s.branches[bi];
      final cnt = bi == s.branches.length - 1 ? remaining : (salesPlan[i] * b.share).round().clamp(0, remaining);
      remaining -= cnt;
      final single = p.name == 'small'; // اختبار سريع: وردية واحدة للفرع/اليوم (كل إغلاق وردية ≈ ثانية انتظار)
      final morningN = single ? cnt : (cnt * 0.45).round();
      await _runShift(w, s, rng, picker, b, b.cashiers[i % b.cashiers.length], day, morningN, true, recent,
          extra: bi == 0 && wantReturn != null ? () => purchaseReturn(w, s, rng, wantReturn) : null);
      if (!single) await _runShift(w, s, rng, picker, b, b.cashiers[(i + 1) % b.cashiers.length], day, cnt - morningN, false, recent);
    }

    mark('sales');
    // 3) تحصيلات عملاء ومصروفات
    await dailyTreasury(w, s, rng, day, i);

    mark('treasury');
    // 4) عمليات مخزنية/تصنيع/موارد بشرية/أصول (مخطّطة)
    await runOps(w, s, rng, ops, i, day, cal);

    mark('ops');
    // 5) إعادة التأريخ
    await rr.apply(db, marks, w0 - 1, _nowSec() + 1, DateTime(day.year, day.month, day.day, 7));
    mark('restamp');
    if (i % 15 == 0 || i == n - 1) {
      log('day ${i + 1}/$n ${day.toIso8601String().substring(0, 10)}: sales=${s.counts['sales_invoices']} '
          'purch=${s.counts['purchase_invoices']} fails=${s.failures.length} elapsed=${sw.elapsed.inSeconds}s phases(s)=${ph.map((k, v) => MapEntry(k, v ~/ 1000))} shiftWait=${shiftWaitMs ~/ 1000}s issue=${_issueMs ~/ 1000}s');
    }
  }
  s.bump('restamp_updates', rr.updates);
  await closePeriods(w, s, cal);
  log('generation done in ${sw.elapsed.inSeconds}s');
}

int _issueMs = 0;

Future<void> _runShift(SynthWorld w, SynthState s, Rng rng, ProductPicker picker, SBranch b, int cashier, DateTime day, int count, bool morning,
    List<IssuedInvoice> recent, {Future<void> Function()? extra}) async {
  final shiftId = await openShiftFor(w, s, cashier, b.id);
  if (shiftId == null) return;
  final times = <DateTime>[];
  for (var k = 0; k < count; k++) {
    var (h, m, sec) = pickTime(rng, morning: morning);
    // حالات حدّية: منتصف الليل/آخر ثانية (تواريخ تلتبس مع اليوم التالي/السابق).
    if (rng.chance(0.004)) {
      (h, m, sec) = rng.chance(0.5) ? (0, 0, 0) : (23, 59, 59);
    }
    times.add(at(day, h, m, sec));
  }
  times.sort();
  for (final when in times) {
    final big = rng.chance(0.02);
    final off = s.offers.isNotEmpty && rng.chance(0.03) ? rng.pick(s.offers) : null;
    final tIssue = DateTime.now().millisecondsSinceEpoch;
    var out = await issueSale(w, s, rng, picker, b, cashier, when, bigBasket: big, offer: off, redeem: rng.chance(0.012));
    _issueMs += DateTime.now().millisecondsSinceEpoch - tIssue;
    if (out.invoice == null) {
      s.bump('sale_skipped:${_bucket(out.error)}');
      continue;
    }
    final inv = out.invoice!;
    if (rng.chance(0.005)) {
      await voidSale(w, s, inv, cashier);
    } else {
      recent.add(inv);
      if (recent.length > 600) recent.removeAt(0);
    }
    if (rng.chance(0.028) && recent.length > 20) {
      final cands = recent.where((x) => !x.returned && !x.voided && x.branch.id == b.id && x.method != 'credit').toList();
      if (cands.isNotEmpty) await returnSale(w, s, rng, rng.pick(cands), cashier, full: rng.chance(0.25));
    }
  }
  if (extra != null) await extra();
  await closeShiftFor(w, s, rng, shiftId);
}

String _bucket(String? e) {
  if (e == null) return 'unknown';
  if (e.contains('credit') || e.contains('حد') || e.contains('ائتمان')) return 'credit_limit';
  if (e.startsWith('no_')) return e;
  return e.length > 40 ? e.substring(0, 40) : e;
}



