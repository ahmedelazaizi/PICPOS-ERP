// خزينة يومية (تحصيلات/مصروفات) + إقفال الفترات؛ وتفويض العمليات الدورية إلى sd_ops2.dart.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:picpos_erp/data/database/database.dart';

import 'sd_core.dart';
import 'sd_state.dart';
import 'sd_world.dart';

export 'sd_ops2.dart' show OpsPlan, planOps, runOps, seedOpsReference;

/// تحصيلات العملاء الآجلين وسندات المصروف والإيراد الصغيرة.
Future<void> dailyTreasury(SynthWorld w, SynthState s, Rng rng, DateTime day, int dayIdx) async {
  final db = w.db;
  // تحصيلات: عدد يتناسب مع حجم قاعدة العملاء.
  final maxCollect = (s.customers.length / 60).ceil().clamp(1, 12);
  final todays = rng.range(0, maxCollect);
  for (var k = 0; k < todays; k++) {
    final cands = s.customers.where((c) => c.owed > 20 && c.kind != 'dormant' && (c.kind != 'late' || rng.chance(0.03))).toList();
    if (cands.isEmpty) break;
    final c = rng.pick(cands);
    final amt = r2(c.owed * (rng.chance(0.45) ? 1.0 : 0.3 + rng.nextDouble() * 0.5));
    try {
      await db.createReceiptVoucher(
        amount: amt,
        category: 'sales',
        description: 'تحصيل من ${c.name}',
        partyId: c.id,
        safeId: rng.chance(0.6) ? s.branches.first.bankSafe : s.centralSafe,
        userId: s.adminId,
      );
      c.owed -= amt;
      c.lastPayDay = dayIdx;
      s.bump('customer_receipts');
    } catch (e) {
      s.fail('customer_receipt', e);
    }
  }
  // إيجار شهري في اليوم الأول، ومصروفات متفرقة.
  if (day.day == 1) {
    await _payout(w, s, 'rent', r2(rng.range(8, 14) * 100.0), 'إيجار الشهر', s.branches.first.bankSafe);
    await _payout(w, s, 'rent', r2(rng.range(4, 8) * 100.0), 'إيجار فرع المدينة', s.branches.first.bankSafe);
  }
  if (day.day == 15) await _payout(w, s, 'expense', r2(rng.range(150, 600).toDouble()), 'فواتير كهرباء وماء وإنترنت', s.centralSafe);
  if (rng.chance(0.25)) {
    await _payout(w, s, 'expense', r2(5 + rng.nextDouble() * 75), rng.pick(['نظافة', 'صيانة', 'قرطاسية', 'ضيافة', 'نقل بضاعة']), s.centralSafe);
  }
  if (rng.chance(0.02)) {
    try {
      await db.createReceiptVoucher(amount: r2(20 + rng.nextDouble() * 200), category: 'income', description: 'إيراد متنوع (اصطناعي)', safeId: s.centralSafe, userId: s.adminId);
      s.bump('misc_income');
    } catch (e) {
      s.fail('misc_income', e);
    }
  }
}

Future<void> _payout(SynthWorld w, SynthState s, String cat, double amount, String desc, int safe) async {
  try {
    await w.db.createPaymentVoucher(amount: amount, category: cat, description: desc, safeId: safe, userId: s.adminId);
    s.bump('expense_vouchers');
  } catch (e) {
    s.fail('expense_$cat', e);
  }
}

/// إقفال الفترات الشهرية الأقدم من شهرين، وإقفال السنة المالية المنتهية بالكامل (إن أمكن).
Future<void> closePeriods(SynthWorld w, SynthState s, SimCalendar cal) async {
  final db = w.db;
  final limit = DateTime.now().subtract(const Duration(days: 20));
  final periods = await (db.select(db.accountingPeriods)..orderBy([(x) => OrderingTerm.asc(x.startDate)])).get();
  for (final pr in periods) {
    if (pr.endDate.isBefore(limit) && pr.endDate.isAfter(cal.start.subtract(const Duration(days: 1)))) {
      try {
        await db.closeAccountingPeriod(pr.id, s.adminId);
        s.bump('periods_closed');
      } catch (e) {
        s.fail('close_period', e);
      }
    }
  }
  final years = await db.select(db.fiscalYears).get();
  for (final y in years) {
    if (y.endDate.year >= DateTime.now().year) continue;
    final open = await (db.select(db.accountingPeriods)..where((x) => x.fiscalYearId.equals(y.id) & x.isClosed.equals(false))).get();
    // الفترات قبل بداية المحاكاة لا حركة فيها: تُقفل لتسمح بإقفال السنة.
    for (final pr in open) {
      try {
        await db.closeAccountingPeriod(pr.id, s.adminId);
        s.bump('periods_closed');
      } catch (e) {
        s.fail('close_period_pre', e);
      }
    }
    try {
      await db.closeFiscalYear(y.id, s.adminId);
      s.bump('fiscal_years_closed');
    } catch (e) {
      s.fail('close_fiscal_year', e);
    }
  }
}

