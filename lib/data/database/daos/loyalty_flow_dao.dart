// =======================================================================
// LOYALTY FLOW DAO — كسبُ النقاط وعكسُها وتعديلُها اليدويّ
// مستخرَج من sales_mutations_dao (سقفُ حجم الملفات): كلُّ منطق الولاء هنا.
//
// قواعدٌ ثابتة (اتفاق الإشارة في `loyalty_transactions.points`):
//   • earn    : موجب — مرتبطٌ بفاتورة (saleId).
//   • reverse : سالب — عكسُ كسبٍ عند مرتجع/إلغاء، saleId = الفاتورة الأصلية.
//   • adjust  : بإشارته — تعديلٌ يدويّ.
//   • redeem  : سالب — (غير مفعَّل بعد في POS؛ قرارُ المالك معلَّق).
// الأرصدةُ لا تنزل تحت الصفر صامتةً: يُقصّ العكسُ ويُسجَّل العجزُ في الملاحظة
// وفي السجلّ (debugPrint).
// =======================================================================

part of '../database.dart';

/// معدّلُ الكسب الفعليّ لبرنامجٍ: نقاطٌ لكل 1 عملة.
///
/// مصدرُ الحقيقة هو `pointsPerUnit` (الحقل الذي تكتبه الشاشة). `pointsPerCurrency`
/// حقلٌ قديمٌ افتراضُه 1.0 ولا تكتبه الشاشة، فلا يُقرأ إلا إن كان `pointsPerUnit`
/// غيرَ موجبٍ وقيمتُه قد غُيّرت صراحةً عن الافتراضيّ (بلا تغيير بنية).
double loyaltyEffectiveRate(LoyaltyProgram p) {
  if (p.pointsPerUnit > 0) return p.pointsPerUnit;
  if (p.pointsPerCurrency > 0 && (p.pointsPerCurrency - 1.0).abs() > 1e-9) {
    return p.pointsPerCurrency;
  }
  return 0;
}

/// النقاط بإشارتها الصحيحة للعرض. صفوفٌ قديمة: الخصمُ اليدويّ كان يُسجَّل
/// `redeem` بقيمةٍ موجبةٍ وبلا فاتورة؛ والاستبدالُ الحقيقيّ سالبٌ دائماً.
int loyaltySignedPoints(String type, int points, int? saleId) =>
    (type == 'redeem' && points > 0 && saleId == null) ? -points : points;

/// رفضُ عمليةِ ولاءٍ بسببٍ تعرضه الواجهةُ كما هو.
class LoyaltyException implements Exception {
  const LoyaltyException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// البرنامجُ مرتبطٌ بأرصدةٍ/حركاتٍ فلا يُحذف (يُعطَّل بدلاً من ذلك).
class LoyaltyProgramInUseException extends LoyaltyException {
  LoyaltyProgramInUseException(this.customers)
    : super(
        'لا يمكن حذف البرنامج: مرتبطٌ بنقاط $customers عميل. '
        'عطّله بدلاً من حذفه (تعديل ← إلغاء «نشط»).',
      );
  final int customers;
}

extension LoyaltyFlowDao on AppDatabase {
  /// خطّافُ إنشاء الفاتورة: بيع ⇒ كسب، مرتجع ⇒ عكسٌ نسبيّ (مرتجعٌ مربوطٌ بأصلٍ
  /// عبر ملاحظة الربط، وإلا بالمعدّل).
  Future<void> _loyaltyOnInvoiceCreated(
    int invoiceId,
    String saleType,
    int? customerId,
    double total,
    String? notes,
    String? globalId,
  ) async {
    if (saleType != 'return') {
      await awardLoyaltyForSale(
        invoiceId: invoiceId,
        customerId: customerId,
        total: total,
        invoiceGlobalId: globalId,
      );
      return;
    }
    final origGid = returnOriginalGidFromNote(notes);
    final origId = origGid != null
        ? (await (select(salesInvoices)
                  ..where((s) => s.globalId.equals(origGid))
                  ..limit(1))
                .getSingleOrNull())
            ?.id
        : returnOriginalIdFromNote(notes);
    await reverseLoyaltyForReturn(
      originalInvoiceId: origId,
      customerId: customerId,
      returnInvoiceId: invoiceId,
      returnAmount: total,
      returnRef: globalId ?? 'inv-$invoiceId',
    );
  }
  /// البرنامجُ النشط الوحيد — ترتيبٌ حتميّ (الأقدم) حتى لو وُجد أكثر من واحد.
  Future<LoyaltyProgram?> activeLoyaltyProgramOrdered() =>
      (select(loyaltyPrograms)
            ..where((p) => p.isActive.equals(true))
            ..orderBy([(p) => OrderingTerm.asc(p.id)])
            ..limit(1))
          .getSingleOrNull();

  /// يُعطّل كلَّ البرامج النشطة عدا [exceptId] (برنامجٌ نشطٌ واحد).
  Future<void> deactivateOtherLoyaltyPrograms(int? exceptId) async {
    final q = update(loyaltyPrograms)
      ..where(
        (p) =>
            p.isActive.equals(true) &
            (exceptId == null ? const Constant(true) : p.id.equals(exceptId).not()),
      );
    await q.write(const LoyaltyProgramsCompanion(isActive: Value(false)));
  }

  /// عددُ العملاء الذين لهم رصيدٌ أو حركةٌ على [programId].
  Future<int> loyaltyProgramCustomerCount(int programId) async {
    final row = await customSelect(
      'SELECT COUNT(DISTINCT customer_id) AS c FROM ('
      'SELECT customer_id FROM customer_loyalty_points WHERE program_id = ? '
      'UNION ALL '
      'SELECT customer_id FROM loyalty_transactions WHERE program_id = ?)',
      variables: [Variable<int>(programId), Variable<int>(programId)],
      readsFrom: {customerLoyaltyPoints, loyaltyTransactions},
    ).getSingle();
    return (row.data['c'] as num?)?.toInt() ?? 0;
  }

  Future<CustomerLoyaltyPoint?> _loyaltyBalanceRow(int customerId, int programId) =>
      (select(customerLoyaltyPoints)..where(
            (c) => c.customerId.equals(customerId) & c.programId.equals(programId),
          ))
          .getSingleOrNull();

  Future<bool> _loyaltyGidExists(String gid) async {
    final r = await (select(loyaltyTransactions)
          ..where((t) => t.globalId.equals(gid))
          ..limit(1))
        .getSingleOrNull();
    return r != null;
  }

  /// يكتب حركةً ويحدّث الرصيد بإزاحةٍ [delta] (بإشارتها) داخل المعاملة الحالية.
  Future<void> _loyaltyWrite({
    required int customerId,
    required int programId,
    required String type,
    required int points,
    int? saleId,
    String? notes,
    String? gid,
    int earnedDelta = 0,
    int redeemedDelta = 0,
  }) async {
    await into(loyaltyTransactions).insert(
      LoyaltyTransactionsCompanion.insert(
        customerId: customerId,
        programId: programId,
        type: type,
        points: points,
        saleId: Value(saleId),
        notes: Value(notes),
        globalId: Value(gid),
      ),
    );
    final row = await _loyaltyBalanceRow(customerId, programId);
    if (row == null) {
      await into(customerLoyaltyPoints).insert(
        CustomerLoyaltyPointsCompanion.insert(
          customerId: customerId,
          programId: programId,
          totalEarned: Value(earnedDelta < 0 ? 0 : earnedDelta),
          totalRedeemed: Value(redeemedDelta < 0 ? 0 : redeemedDelta),
          currentBalance: Value(points < 0 ? 0 : points),
        ),
      );
      return;
    }
    final newBalance = row.currentBalance + points;
    final newEarned = row.totalEarned + earnedDelta;
    await (update(customerLoyaltyPoints)..where((c) => c.id.equals(row.id)))
        .write(
      CustomerLoyaltyPointsCompanion(
        currentBalance: Value(newBalance < 0 ? 0 : newBalance),
        totalEarned: Value(newEarned < 0 ? 0 : newEarned),
        totalRedeemed: Value(row.totalRedeemed + redeemedDelta),
      ),
    );
  }

  /// كسبُ نقاط فاتورة بيع. صامتٌ لمن لا يستحقّ: بلا عميل، «عميل نقدي» النظامي،
  /// وضعُ العميل/المرآة (الخادمُ مصدرُ الحقيقة، وإلا ازدوج الكسبُ محلّياً
  /// وعلى الخادم)، أو بلا برنامجٍ نشط. idempotent بمعرّف الفاتورة.
  /// الأساس = إجماليُّ الفاتورة كما كان (قرارُ المالك س2 معلَّق).
  Future<void> awardLoyaltyForSale({
    required int invoiceId,
    required int? customerId,
    required double total,
    String? invoiceGlobalId,
  }) async {
    if (customerId == null || total <= 0.01) return;
    if (SyncInterceptor.isClientMode) return;
    try {
      if (await isCashCustomer(customerId)) return;
      final program = await activeLoyaltyProgramOrdered();
      if (program == null) return;
      // BUG-M08: round (not floor) — قرارُ المالك 2026-06-25؛ س3 معلَّق.
      final points = (total * loyaltyEffectiveRate(program)).round();
      if (points <= 0) return;
      final gid = 'loy-earn-${invoiceGlobalId ?? invoiceId}';
      if (await _loyaltyGidExists(gid)) return;
      await transaction(() async {
        await _loyaltyWrite(
          customerId: customerId,
          programId: program.id,
          type: 'earn',
          points: points,
          saleId: invoiceId,
          notes: 'نقاط مكتسبة — فاتورة #$invoiceId',
          gid: gid,
          earnedDelta: points,
        );
      });
    } catch (e) {
      debugPrint('[LOYALTY] award failed for invoice #$invoiceId: $e');
    }
  }

  /// صافي نقاط الفاتورة المتبقّي (earn + reverse) وبرنامجُها وعميلُها.
  Future<({int earned, int remaining, int programId, int customerId})?>
  _loyaltyInvoiceState(int invoiceId) async {
    final rows = await (select(loyaltyTransactions)..where(
          (t) => t.saleId.equals(invoiceId) & t.type.isIn(const ['earn', 'reverse']),
        ))
        .get();
    if (rows.isEmpty) return null;
    var earned = 0;
    var remaining = 0;
    for (final r in rows) {
      if (r.type == 'earn') earned += r.points;
      remaining += r.points;
    }
    return (
      earned: earned,
      remaining: remaining,
      programId: rows.first.programId,
      customerId: rows.first.customerId,
    );
  }

  Future<void> _loyaltyReverse({
    required int customerId,
    required int programId,
    required int wanted,
    required int? saleId,
    required String gid,
    required String label,
  }) async {
    final row = await _loyaltyBalanceRow(customerId, programId);
    final balance = row?.currentBalance ?? 0;
    final applied = wanted < balance ? wanted : balance;
    final shortfall = wanted - applied;
    if (shortfall > 0) {
      debugPrint(
        '[LOYALTY] reverse shortfall: customer=$customerId sale=$saleId '
        'wanted=$wanted applied=$applied shortfall=$shortfall',
      );
    }
    await _loyaltyWrite(
      customerId: customerId,
      programId: programId,
      type: 'reverse',
      points: -applied,
      saleId: saleId,
      notes: shortfall > 0
          ? 'عكس نقاط — $label (المطلوب $wanted، رصيدٌ غيرُ كافٍ فخُصم $applied، عجز $shortfall)'
          : 'عكس نقاط — $label',
      gid: gid,
      earnedDelta: -applied,
    );
  }

  /// عكسُ نقاط فاتورةٍ بالكامل عند الإلغاء/الحذف. idempotent: ما بقي من
  /// الفاتورة فقط (أي بعد خصم أيّ عكسٍ سابق)، وبمعرّفٍ حتميّ لا يتكرّر.
  Future<void> reverseLoyaltyForInvoiceVoid(
    int invoiceId, {
    String? invoiceGlobalId,
  }) async {
    if (SyncInterceptor.isClientMode) return;
    final st = await _loyaltyInvoiceState(invoiceId);
    if (st == null || st.remaining <= 0) return;
    final gid = 'loy-rev-void-${invoiceGlobalId ?? invoiceId}';
    if (await _loyaltyGidExists(gid)) return;
    await _loyaltyReverse(
      customerId: st.customerId,
      programId: st.programId,
      wanted: st.remaining,
      saleId: invoiceId,
      gid: gid,
      label: 'إلغاء فاتورة #$invoiceId',
    );
  }

  /// عكسُ نقاط مرتجع. [returnRef] مفتاحٌ فريدٌ للمرتجع (رقم SRET أو معرّفه).
  ///
  /// • [originalInvoiceId] موجود: يُعكس بنسبة `قيمة المرتجع ÷ إجمالي الأصل`
  ///   من نقاط تلك الفاتورة، ولا يتجاوز المتبقّي؛ والمرتجعُ الكامل ([isFull])
  ///   يعكس كلَّ المتبقّي (فلا يبقى كسرُ تقريب).
  /// • بلا أصل (مرتجع سريع بعميل): `round(قيمة المرتجع × المعدّل)`.
  Future<void> reverseLoyaltyForReturn({
    int? originalInvoiceId,
    int? customerId,
    int? returnInvoiceId,
    required double returnAmount,
    required String returnRef,
    bool isFull = false,
  }) async {
    if (SyncInterceptor.isClientMode) return;
    final amount = returnAmount.abs();
    if (amount <= 0.01) return;
    try {
      final gid = 'loy-rev-ret-$returnRef';
      if (await _loyaltyGidExists(gid)) return;
      if (originalInvoiceId != null) {
        final st = await _loyaltyInvoiceState(originalInvoiceId);
        if (st == null || st.remaining <= 0) return;
        final orig = await getSalesInvoiceById(originalInvoiceId);
        final base = orig?.total ?? 0;
        var wanted = st.remaining;
        if (!isFull && base > 0.01) {
          final ratio = (amount / base).clamp(0.0, 1.0);
          wanted = (st.earned * ratio).round();
          if (wanted > st.remaining) wanted = st.remaining;
        }
        if (wanted <= 0) return;
        await transaction(() => _loyaltyReverse(
              customerId: st.customerId,
              programId: st.programId,
              wanted: wanted,
              saleId: originalInvoiceId,
              gid: gid,
              label: 'مرتجع $returnRef',
            ));
        return;
      }
      if (customerId == null || await isCashCustomer(customerId)) return;
      final program = await activeLoyaltyProgramOrdered();
      if (program == null) return;
      final wanted = (amount * loyaltyEffectiveRate(program)).round();
      if (wanted <= 0) return;
      await transaction(() => _loyaltyReverse(
            customerId: customerId,
            programId: program.id,
            wanted: wanted,
            saleId: returnInvoiceId,
            gid: gid,
            label: 'مرتجع سريع $returnRef',
          ));
    } catch (e) {
      debugPrint('[LOYALTY] return reversal failed ($returnRef): $e');
    }
  }

  /// تعديلٌ يدويّ: النوع دائماً `adjust` والنقاط بإشارتها (خصمٌ = سالب).
  /// الخصمُ الذي يُنزل الرصيد تحت الصفر مرفوض.
  Future<void> adjustLoyaltyPointsManual({
    required int customerId,
    required int programId,
    required int points,
    String? notes,
  }) async {
    if (points == 0) {
      throw const LoyaltyException('عدد النقاط يجب ألا يكون صفراً');
    }
    await transaction(() async {
      final row = await _loyaltyBalanceRow(customerId, programId);
      final balance = row?.currentBalance ?? 0;
      if (points < 0 && balance + points < 0) {
        throw LoyaltyException(
          'لا يمكن خصم ${-points} نقطة: رصيد العميل الحالي $balance نقطة فقط.',
        );
      }
      await _loyaltyWrite(
        customerId: customerId,
        programId: programId,
        type: 'adjust',
        points: points,
        notes: notes ?? 'تعديل يدوي',
        earnedDelta: points > 0 ? points : 0,
        redeemedDelta: points < 0 ? -points : 0,
      );
    });
  }

  /// رصيدُ نقاط عميلٍ في البرنامج النشط (للعرض في POS)؛ 0 بلا برنامج/رصيد.
  Future<int> loyaltyBalanceForCustomer(int customerId) async {
    final program = await activeLoyaltyProgramOrdered();
    if (program == null) return 0;
    return (await _loyaltyBalanceRow(customerId, program.id))?.currentBalance ?? 0;
  }
}
