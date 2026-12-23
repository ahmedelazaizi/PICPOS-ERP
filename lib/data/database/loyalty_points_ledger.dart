// نقاط الولاء — المرحلة 3 (قرار المحاسب المعتمد، بلا تغيير بنية): المعلّق
// (1-ب)، وانتهاء الصلاحية FIFO (1-هـ)، والتقارير. ملفٌّ مستقلّ (سقفُ الحجم)؛
// يُعاد تصديرُه من `sale_cost_resolver.dart` فتراه الـDAO والواجهة.
// القواعدُ الخالصة في `domain/models/loyalty_points_rules.dart`؛ والكتابةُ عبر
// `loyaltyLedgerWrite` في `daos/loyalty_flow_dao.dart`.
import 'dart:async';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show debugPrint;

import '../../core/logging/diagnostic_logger.dart';
import '../../core/utils/financial_utils.dart';
import '../../domain/entities/accounting_entities.dart';
import '../../domain/models/loyalty_points_rules.dart';
import '../../domain/models/loyalty_redeem_rules.dart';
import 'database.dart';
import 'loyalty_redeem_ledger.dart';
import 'sync_interceptor.dart';

/// ما كتبه تشغيلُ الانتهاء.
class LoyaltyExpiryResult {
  const LoyaltyExpiryResult(this.lots, this.points, this.value);
  final int lots;
  final int points;
  final double value;
  static const none = LoyaltyExpiryResult(0, 0, 0);
}

/// بطاقةُ العميل في POS: متاح/معلّق وما ينتهي قريباً.
class LoyaltyCardInfo {
  const LoyaltyCardInfo({
    required this.available,
    required this.pending,
    required this.expiringSoon,
    required this.nextExpiry,
    required this.expiryMonths,
  });
  final int available;
  final int pending;
  final int expiringSoon;
  final DateTime? nextExpiry;
  final int expiryMonths;
}

extension LoyaltyPointsLedger on AppDatabase {
  /// مدّةُ الصلاحية بالأشهر (0 = لا تنتهي). الافتراضيّ 12.
  Future<int> loyaltyExpiryMonths() async {
    final raw = await getSettingValue(kLoyaltyExpiryMonthsKey);
    final v = int.tryParse((raw ?? '').trim());
    if (v == null) return kLoyaltyDefaultExpiryMonths;
    return v < 0 ? 0 : v;
  }

  /// المعلّقُ من نقاط العميل (earn_pending − pending_release − pending_cancel).
  Future<int> loyaltyPendingForCustomer(int customerId, {int? programId}) async {
    final q = select(loyaltyTransactions)
      ..where((t) =>
          t.customerId.equals(customerId) &
          t.type.isIn(const ['earn_pending', 'pending_release', 'pending_cancel']));
    if (programId != null) q.where((t) => t.programId.equals(programId));
    var p = 0;
    for (final r in await q.get()) {
      p += r.type == 'pending_release' ? -r.points : r.points;
    }
    return p < 0 ? 0 : p;
  }

  /// دفعاتُ العميل (محسوبةٌ من الدفتر).
  Future<List<LoyaltyLot>> loyaltyLotsFor(int customerId, {int? programId}) async {
    final q = select(loyaltyTransactions)
      ..where((t) => t.customerId.equals(customerId));
    if (programId != null) q.where((t) => t.programId.equals(programId));
    final rows = await q.get();
    return computeLoyaltyLots([
      for (final r in rows)
        LoyaltyLedgerEntry(
          id: r.id,
          type: r.type,
          points: loyaltySignedPoints(r.type, r.points, r.saleId),
          at: r.createdAt,
          saleId: r.saleId,
          notes: r.notes,
        ),
    ]);
  }

  /// متاحٌ/معلّقٌ/ينتهي خلال 30 يوماً للبرنامج النشط؛ `null` بلا برنامج.
  Future<LoyaltyCardInfo?> loyaltyCardInfo(int customerId, {DateTime? now}) async {
    final program = await activeLoyaltyProgramOrdered();
    if (program == null) return null;
    final bal = await (select(customerLoyaltyPoints)
          ..where((c) => c.customerId.equals(customerId) & c.programId.equals(program.id)))
        .getSingleOrNull();
    final months = await loyaltyExpiryMonths();
    final lots = await loyaltyLotsFor(customerId, programId: program.id);
    return LoyaltyCardInfo(
      available: bal?.currentBalance ?? 0,
      pending: await loyaltyPendingForCustomer(customerId, programId: program.id),
      expiringSoon: loyaltyExpiringWithin(lots, now: now ?? DateTime.now(), months: months),
      nextExpiry: loyaltyNextExpiry(lots, months),
      expiryMonths: months,
    );
  }

  // ═══════════════════════════════════════════════════════════════════════
  // 1-و — مرتجعٌ بعد صرف النقاط: المطلوبُ عكسُه وعجزُه
  // ═══════════════════════════════════════════════════════════════════════

  /// المطلوبُ عكسُه لمرتجعٍ على أصلٍ (مشتركٌ بين التنفيذ والمعاينة): نسبةُ
  /// المرتجع من نقاط الفاتورة، والمرتجعُ الكامل يعكس كلَّ المتبقّي. الأساسُ
  /// إجماليُّ الأصل بلا التوصيل (التوصيلُ لا يكسب نقاطاً).
  Future<({int wanted, int pending, int programId, int customerId, int earnedAll})?>
  loyaltyReturnWanted(int originalInvoiceId, double amount, bool isFull) async {
    final st = await loyaltyInvoiceState(originalInvoiceId);
    if (st == null || st.remaining <= 0) return null;
    final orig = await getSalesInvoiceById(originalInvoiceId);
    final base = (orig?.total ?? 0) - (orig?.deliveryFee ?? 0);
    var wanted = st.remaining;
    if (!isFull && base > 0.01) {
      final ratio = (amount / base).clamp(0.0, 1.0);
      wanted = (st.earned * ratio).round();
      if (wanted > st.remaining) wanted = st.remaining;
    }
    if (wanted <= 0) return null;
    return (
      wanted: wanted,
      pending: st.pending,
      programId: st.programId,
      customerId: st.customerId,
      earnedAll: st.earned,
    );
  }

  /// معاينةُ 1-و: كم نقطةً سيعجز رصيدُ العميل عن عكسها لمرتجعٍ، وقيمتُها
  /// (عجز × قيمة النقطة وقتَ الكسب) التي ستُخصم من الرد. النقاطُ المعلّقة تُلغى
  /// بلا عجز. صفرٌ حين لا عجز (أو لا نقاط/وضعُ العميل).
  Future<({int points, double value})> loyaltyReturnShortfall({
    required int originalInvoiceId,
    required double returnAmount,
    bool isFull = false,
  }) async {
    const none = (points: 0, value: 0.0);
    if (SyncInterceptor.isClientMode || returnAmount.abs() <= 0.01) return none;
    final w = await loyaltyReturnWanted(originalInvoiceId, returnAmount.abs(), isFull);
    if (w == null) return none;
    final availWanted = w.wanted - (w.pending < w.wanted ? w.pending : w.wanted);
    // نقاطُ الفاتورة المصروفة تعود إلى الرصيد قبل العكس (`reverseLoyaltyForReturn`).
    final orig = await getSalesInvoiceById(originalInvoiceId);
    final restored = (await loyaltyRedeemShareForReturn(
            originalInvoiceId, orig?.total ?? 0, returnAmount.abs()))
        .points;
    final balance =
        ((await loyaltyBalanceRow(w.customerId, w.programId))?.currentBalance ?? 0) +
            restored;
    final shortfall = availWanted - (availWanted < balance ? availWanted : balance);
    if (shortfall <= 0) return none;
    final unit = await loyaltyEarnUnitValue(originalInvoiceId, w.programId);
    return (points: shortfall, value: FinancialUtils.round(shortfall * unit));
  }

  // ═══════════════════════════════════════════════════════════════════════
  // 1-ب — تحريرُ المعلّق عند السداد الكامل
  // ═══════════════════════════════════════════════════════════════════════

  /// يحرّر نقاطَ فاتورةٍ معلّقةً متى سُدّدت كاملاً: المتبقي المفتوح عليها صفر
  /// بعد المرتجع وفرق التقريب ([OpenInvoiceBalance]).
  /// idempotent بمعرّف `loy-rel-<gid>`؛ لا يُحرّر ملغاةً/مرتجعةً كاملاً. يعيد
  /// عددَ النقاط المحرَّرة.
  Future<int> releasePendingLoyaltyIfSettled(int invoiceId) async {
    if (SyncInterceptor.isClientMode) return 0;
    try {
      return await transaction(() async {
        // قراءةٌ خام: getSalesInvoiceById يتحقّق من توقيع الفاتورة وهي لم تُعَد توقيعها بعد
        // (الخطّافُ يقع بين كتابة paid وإعادة التوقيع).
        final inv = await (select(salesInvoices)..where((i) => i.id.equals(invoiceId))).getSingleOrNull();
        if (inv == null ||
            inv.isDeleted ||
            const {'voided', 'cancelled', 'returned'}.contains(inv.status)) {
          return 0;
        }
        if (await getInvoiceOpenRemaining(invoiceId, supplier: false) > 0) {
          return 0;
        }
        final rows = await (select(loyaltyTransactions)
              ..where((t) =>
                  t.saleId.equals(invoiceId) &
                  t.type.isIn(const ['earn_pending', 'pending_release', 'pending_cancel']))
              ..orderBy([(t) => OrderingTerm.asc(t.id)]))
            .get();
        if (rows.isEmpty) return 0;
        final earn = rows.firstWhere((r) => r.type == 'earn_pending',
            orElse: () => rows.first);
        if (earn.type != 'earn_pending') return 0;
        var pending = 0;
        for (final r in rows) {
          pending += r.type == 'pending_release' ? -r.points : r.points;
        }
        if (pending <= 0) return 0;
        final gid = 'loy-rel-${inv.globalId ?? invoiceId}';
        final dup = await (select(loyaltyTransactions)
              ..where((t) => t.globalId.equals(gid))
              ..limit(1))
            .getSingleOrNull();
        if (dup != null) return 0;
        final unitValue = earn.points > 0
            ? loyaltyValueFromNote(earn.notes) / earn.points
            : 0.0;
        await loyaltyLedgerWrite(
          customerId: earn.customerId,
          programId: earn.programId,
          type: 'pending_release',
          points: pending,
          saleId: invoiceId,
          notes: loyaltyNoteWithValue(
              'تحرير نقاط معلّقة بعد سداد الفاتورة #$invoiceId',
              FinancialUtils.round(pending * unitValue)),
          gid: gid,
          earnedDelta: pending,
        );
        return pending;
      });
    } catch (e) {
      debugPrint('[LOYALTY] release failed for invoice #$invoiceId: $e');
      return 0;
    }
  }

  /// مسحٌ احتياطيٌّ: يحرّر كلَّ معلّقٍ سُدّدت فاتورتُه (يلتقط أيّ مسار سدادٍ لا
  /// يستدعي الخطّاف). يعيد مجموعَ النقاط المحرَّرة.
  Future<int> releaseAllSettledPendingLoyalty() async {
    final ids = await customSelect(
      "SELECT DISTINCT sale_id AS s FROM loyalty_transactions "
      "WHERE type = 'earn_pending' AND sale_id IS NOT NULL",
      readsFrom: {loyaltyTransactions},
    ).get();
    var total = 0;
    for (final r in ids) {
      total += await releasePendingLoyaltyIfSettled((r.data['s'] as num).toInt());
    }
    return total;
  }

  // ═══════════════════════════════════════════════════════════════════════
  // 1-هـ — انتهاء الصلاحية (FIFO من الدفتر) والقيد المحاسبيّ
  // ═══════════════════════════════════════════════════════════════════════

  /// تشغيلُ الانتهاء: لكلّ دفعةٍ انتهت مدّتُها وفيها رصيدٌ تُكتب حركةُ `expire`
  /// واحدةٌ بمعرّف `loy-exp-<دفعة>` (idempotent: لا تتكرّر مهما أُعيد التشغيل)
  /// وقيدٌ مدين 2136 / دائن إيراد النقاط المنتهية (`loyalty_breakage_revenue`)
  /// بقيمة النقاط وقتَ كسبها. للخادم/المستقلّ فقط. [now] للاختبار.
  Future<LoyaltyExpiryResult> runLoyaltyExpiry({DateTime? now}) async {
    if (SyncInterceptor.isClientMode) return LoyaltyExpiryResult.none;
    final months = await loyaltyExpiryMonths();
    if (months <= 0) return LoyaltyExpiryResult.none;
    final at = now ?? DateTime.now();
    await releaseAllSettledPendingLoyalty();
    final pairs = await customSelect(
      'SELECT DISTINCT customer_id AS c, program_id AS p FROM loyalty_transactions',
      readsFrom: {loyaltyTransactions},
    ).get();
    var lotsN = 0, points = 0;
    var value = 0.0;
    for (final pr in pairs) {
      final customerId = (pr.data['c'] as num).toInt();
      final programId = (pr.data['p'] as num).toInt();
      final lots = await loyaltyLotsFor(customerId, programId: programId);
      for (final lot in lots) {
        if (lot.remaining <= 0 || lot.expiresAt(months).isAfter(at)) continue;
        final gid = 'loy-exp-${lot.entryId}';
        try {
          final v = await transaction(() async {
            final dup = await (select(loyaltyTransactions)
                  ..where((t) => t.globalId.equals(gid))
                  ..limit(1))
                .getSingleOrNull();
            if (dup != null) return -1.0;
            final unit = lot.initial > 0 ? loyaltyValueFromNote(lot.notes) / lot.initial : 0.0;
            final amount = FinancialUtils.round(lot.remaining * unit);
            await loyaltyLedgerWrite(
              customerId: customerId,
              programId: programId,
              type: 'expire',
              points: -lot.remaining,
              notes: loyaltyNoteWithValue(
                  'انتهاء صلاحية نقاط — دفعة #${lot.entryId} '
                  '(كُسبت ${lot.earnedAt.toIso8601String().substring(0, 10)}، '
                  '$months شهراً)',
                  amount),
              gid: gid,
            );
            final row = await (select(loyaltyTransactions)
                  ..where((t) => t.globalId.equals(gid))
                  ..limit(1))
                .getSingle();
            await _postLoyaltyExpiryJe(row.id, amount, lot.entryId);
            return amount;
          });
          if (v >= 0) {
            lotsN++;
            points += lot.remaining;
            value += v;
          }
        } catch (e) {
          debugPrint('[LOYALTY] expiry failed for lot #${lot.entryId}: $e');
        }
      }
    }
    return LoyaltyExpiryResult(lotsN, points, FinancialUtils.round(value));
  }

  /// نسخةٌ لا ترمي (للمجدوِل/الإقلاع).
  Future<LoyaltyExpiryResult> runLoyaltyExpirySafe({DateTime? now}) async {
    try {
      // الإقلاع اختياري، لكن كل قراءاته وكتاباته يجب أن تُعزل عن المعاملة الأم.
      return await transaction(() => runLoyaltyExpiry(now: now));
    } catch (e) {
      debugPrint('[LOYALTY] expiry run failed: $e');
      return LoyaltyExpiryResult.none;
    }
  }

  /// مدين التزام الولاء / دائن إيراد النقاط المنتهية. حسابٌ غيرُ مربوط ⇒ تحذيرٌ
  /// والحركةُ تبقى (حقُّ العميل انتهى بصرف النظر عن القيد).
  Future<void> _postLoyaltyExpiryJe(int ledgerId, double amount, int lotId) async {
    if (amount <= 0.0005) return;
    final liability = await accountingDao.getLeafAccountByPurpose('loyalty_liability');
    final breakage =
        await accountingDao.getLeafAccountByPurpose('loyalty_breakage_revenue');
    if (liability == null || breakage == null) {
      unawaited(DiagnosticLogger.log('AUTOPOST-WARN',
          'loyalty_expire #$ledgerId: loyalty accounts UNMAPPED — entry skipped.'));
      return;
    }
    await accountingDao.createJournalEntry(
      description: 'انتهاء صلاحية نقاط ولاء — دفعة #$lotId',
      date: DateTime.now(),
      lines: [
        JournalLine(
            accountId: liability.id,
            debit: amount,
            description: 'التزام برنامج الولاء'),
        JournalLine(
            accountId: breakage.id,
            credit: amount,
            description: 'إيراد نقاط ولاء منتهية'),
      ],
      referenceType: 'loyalty_expire',
      referenceId: ledgerId,
      isAutoPosted: true,
    );
  }
}
