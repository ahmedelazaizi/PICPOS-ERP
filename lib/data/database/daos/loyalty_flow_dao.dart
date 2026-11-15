// =======================================================================
// LOYALTY FLOW DAO — كسبُ النقاط وعكسُها وتعديلُها اليدويّ
// مستخرَج من sales_mutations_dao (سقفُ حجم الملفات): كلُّ منطق الولاء هنا.
//
// قواعدٌ ثابتة (اتفاق الإشارة في `loyalty_transactions.points`):
//   • earn    : موجب — مرتبطٌ بفاتورة (saleId).
//   • reverse : سالب — عكسُ كسبٍ عند مرتجع/إلغاء، saleId = الفاتورة الأصلية.
//   • adjust  : بإشارته — تعديلٌ يدويّ.
//   • redeem  : سالب — استبدالٌ في POS = خصمُ فاتورةٍ قبل الضريبة (ذرّيٌّ مع
//               الفاتورة؛ قيمتُه في وسم `|v=..|` بالملاحظة).
//   • reverse_redeem : موجب — إعادةُ النقاط المصروفة عند مرتجع/إلغاء.
// القيود: الكسبُ مدين 4213 إيراد مؤجل / دائن 2136؛ الاستبدالُ مدين 2136 بدل
// «خصم المبيعات»؛ المرتجعُ دائن 2136 (انظر محرّكَي القيود).
// الأرصدةُ لا تنزل تحت الصفر: يُقصّ العكسُ ويُسجَّل العجزُ في الملاحظة، ومرتجعُ
// `processSalesReturn` يخصم **قيمةَ** العجز من الرد (1-و، `loyaltyReturnShortfall`).
// المرحلة 3: earn_pending/pending_release/pending_cancel/expire — راجع
// `domain/models/loyalty_points_rules.dart` و`loyalty_points_ledger.dart`.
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

  Future<CustomerLoyaltyPoint?> loyaltyBalanceRow(int customerId, int programId) =>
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
  Future<void> loyaltyLedgerWrite({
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
    // المعلّقةُ (1-ب) وإلغاؤها حركاتُ دفترٍ فقط: لا تمسّ الرصيدَ المتاح.
    if (kLoyaltyNonBalanceTypes.contains(type)) return;
    final row = await loyaltyBalanceRow(customerId, programId);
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
  /// الأساس (1-أ، قرارُ المحاسب): الصافي بعد الخصم وقبل الضريبة = الإجمالي −
  /// الضريبة − التوصيل (بعد خصم النقاط نفسِه)، تقريباً **لأسفل**.
  /// 1-ب: فاتورةٌ غيرُ مسدَّدة كاملاً تُكسب `earn_pending` (معلّقة) وتتحرّر
  /// بالسداد الكامل (`loyaltyReleasePendingIfSettled`).
  Future<void> awardLoyaltyForSale({
    required int invoiceId,
    required int? customerId,
    required double total,
    String? invoiceGlobalId,
  }) async {
    if (customerId == null || total <= 0.01) return;
    if (SyncInterceptor.isClientMode) return;
    final awarded = await runNonFatal(this, 'loyalty award invoice #$invoiceId', () async {
      if (await isCashCustomer(customerId)) return;
      final program = await activeLoyaltyProgramOrdered();
      if (program == null) return;
      final inv = await getSalesInvoiceById(invoiceId);
      final base = inv == null
          ? total
          : loyaltyEarnBase(
              total: inv.total, tax: inv.tax, deliveryFee: inv.deliveryFee);
      final points = loyaltyEarnPoints(base, loyaltyEffectiveRate(program));
      if (points <= 0) return;
      final pending =
          inv != null && inv.paid + inv.roundingAdjustment < inv.total - 0.005;
      final gid = 'loy-earn-${invoiceGlobalId ?? invoiceId}';
      if (await _loyaltyGidExists(gid)) return;
      // قيمةُ الالتزام المؤجَّل = نقاط × قيمة النقطة (المذكّرة 1-د، نسبةُ الكسر 0%).
      // تُوسَم في الملاحظة فيُعكس القيدُ لاحقاً بالسعر نفسه لا بسعرٍ تغيّر.
      final deferred = FinancialUtils.round(points * program.redemptionRate);
      await transaction(() async {
        await loyaltyLedgerWrite(
          customerId: customerId,
          programId: program.id,
          type: pending ? 'earn_pending' : 'earn',
          points: points,
          saleId: invoiceId,
          notes: loyaltyNoteWithValue(
              pending
                  ? 'نقاط معلّقة حتى السداد — فاتورة #$invoiceId'
                  : 'نقاط مكتسبة — فاتورة #$invoiceId',
              deferred),
          gid: gid,
          earnedDelta: pending ? 0 : points,
        );
        // عند الكسب: مدين «إيراد مؤجل لنقاط الولاء» (مقابل إيراد) /
        // دائن «التزام برنامج الولاء» — في معاملة الكسب نفسِها.
        await _postLoyaltyDeferralJe(
          refType: 'loyalty_earn',
          refId: invoiceId,
          amount: deferred,
          earn: true,
          description: 'تأجيل إيراد نقاط ولاء — فاتورة #$invoiceId',
        );
      });
    });
    if (!awarded) await noteLoyaltyAwardRepair(this, invoiceId);
  }

  /// صافي نقاط الفاتورة المتبقّي (earn + earn_pending + reverse + pending_cancel)
  /// وما بقي منه **معلّقاً** (earn_pending − pending_release − pending_cancel).
  Future<({int earned, int remaining, int pending, int programId, int customerId})?>
  loyaltyInvoiceState(int invoiceId) async {
    final rows = await (select(loyaltyTransactions)..where(
          (t) =>
              t.saleId.equals(invoiceId) &
              t.type.isIn(const [
                'earn',
                'reverse',
                'earn_pending',
                'pending_release',
                'pending_cancel',
              ]),
        ))
        .get();
    if (rows.isEmpty) return null;
    var earned = 0;
    var remaining = 0;
    var pending = 0;
    for (final r in rows) {
      switch (r.type) {
        case 'earn':
          earned += r.points;
          remaining += r.points;
        case 'earn_pending':
          earned += r.points;
          remaining += r.points;
          pending += r.points;
        case 'pending_release':
          pending -= r.points; // يبقى ضمن remaining (انتقل من معلّق إلى متاح)
        case 'pending_cancel':
          remaining += r.points;
          pending += r.points;
        default: // reverse
          remaining += r.points;
      }
    }
    return (
      earned: earned,
      remaining: remaining,
      pending: pending < 0 ? 0 : pending,
      programId: rows.first.programId,
      customerId: rows.first.customerId,
    );
  }

  /// 1-و: تقسيمُ الرد [base] بعد خصم قيمة عجز النقاط (نقد ← بنك ← ذمّة)؛
  /// `deducted` ما خُصم فعلاً (يُقيَّد دائناً على 4213). معاينةٌ وتنفيذٌ بنفس الحساب.
  Future<({SalesReturnRefundSplit split, double deducted})> loyaltyReturnRefund(
    int originalInvoiceId,
    double returnAmount,
    bool isFull,
    SalesReturnRefundSplit base,
  ) async {
    final sf = await loyaltyReturnShortfall(
      originalInvoiceId: originalInvoiceId,
      returnAmount: returnAmount,
      isFull: isFull,
    );
    return base.withLoyaltyShortfall(sf.value);
  }
  Future<void> _loyaltyReverse({
    required int customerId,
    required int programId,
    required int wanted,
    required int? saleId,
    required String gid,
    required String label,
    double? shortfallDeducted,
  }) async {
    // 1-ب: المعلّقةُ أوّلاً — تُلغى بلا تأثير على الرصيد المتاح ولا عجز.
    var pendingPart = 0;
    if (saleId != null) {
      final st = await loyaltyInvoiceState(saleId);
      if (st != null && st.pending > 0) {
        pendingPart = wanted < st.pending ? wanted : st.pending;
      }
    }
    final availWanted = wanted - pendingPart;
    final row = await loyaltyBalanceRow(customerId, programId);
    final balance = row?.currentBalance ?? 0;
    final applied = availWanted < balance ? availWanted : balance;
    final shortfall = availWanted - applied;
    if (shortfall > 0) {
      debugPrint(
        '[LOYALTY] reverse shortfall: customer=$customerId sale=$saleId '
        'wanted=$availWanted applied=$applied shortfall=$shortfall',
      );
    }
    final unit = await loyaltyEarnUnitValue(saleId, programId);
    // 1-و: العجزُ لا يُقصّ صامتاً — قيمتُه المخصومةُ من الرد في الملاحظة.
    final sfTag = shortfall > 0 && (shortfallDeducted ?? 0) > 0
        ? ' ${loyaltyShortfallTag(shortfall, shortfallDeducted!)}'
        : '';
    await loyaltyLedgerWrite(
      customerId: customerId,
      programId: programId,
      type: 'reverse',
      points: -applied,
      saleId: saleId,
      notes: shortfall > 0
          ? 'عكس نقاط — $label (المطلوب $availWanted، رصيدٌ غيرُ كافٍ فخُصم $applied، عجز $shortfall)$sfTag'
          : 'عكس نقاط — $label',
      gid: gid,
      earnedDelta: -applied,
    );
    // عكسُ قيد الكسب بنسبة ما عُكس فعلاً: مدين الالتزام / دائن الإيراد المؤجل.
    Future<void> postRev(String g, int pts) async {
      if (pts <= 0) return;
      final r = await (select(loyaltyTransactions)
            ..where((t) => t.globalId.equals(g))
            ..limit(1))
          .getSingleOrNull();
      if (r == null) return;
      await _postLoyaltyDeferralJe(
        refType: 'loyalty_earn_reversal',
        refId: r.id,
        amount: FinancialUtils.round(pts * unit),
        earn: false,
        description: 'عكس تأجيل إيراد نقاط ولاء — $label',
      );
    }

    await postRev(gid, applied);
    if (pendingPart > 0) {
      await loyaltyLedgerWrite(
        customerId: customerId,
        programId: programId,
        type: 'pending_cancel',
        points: -pendingPart,
        saleId: saleId,
        notes: 'إلغاء نقاط معلّقة — $label',
        gid: '$gid-p',
      );
      await postRev('$gid-p', pendingPart);
    }
  }

  /// قيمةُ النقطة وقتَ كسب فاتورةٍ (من وسم ملاحظة حركة الكسب)، وإلا قيمةُ
  /// البرنامج الحاليّة.
  Future<double> loyaltyEarnUnitValue(int? saleId, int programId) async {
    if (saleId != null) {
      final earn = await (select(loyaltyTransactions)
            ..where((t) =>
                t.saleId.equals(saleId) & t.type.isIn(const ['earn', 'earn_pending']))
            ..limit(1))
          .getSingleOrNull();
      final v = loyaltyValueFromNote(earn?.notes);
      if (earn != null && earn.points > 0 && v > 0) return v / earn.points;
    }
    final p = await (select(loyaltyPrograms)..where((x) => x.id.equals(programId)))
        .getSingleOrNull();
    return p?.redemptionRate ?? 0;
  }

  /// قيدُ تأجيل الإيراد (الكسب) أو عكسه. الحسابان من سجلّ الأغراض
  /// (`loyalty_deferral` مقابلُ إيراد، `loyalty_liability` التزام). إن لم
  /// يُربطا يُسجَّل تحذيرٌ ولا يُوقَف الكسب (النقاطُ حقُّ العميل بصرف النظر).
  Future<void> _postLoyaltyDeferralJe({
    required String refType,
    required int refId,
    required double amount,
    required bool earn,
    required String description,
  }) async {
    if (amount <= 0.0005) return;
    final liability = await accountingDao.getLeafAccountByPurpose('loyalty_liability');
    final deferral = await accountingDao.getLeafAccountByPurpose('loyalty_deferral');
    if (liability == null || deferral == null) {
      unawaited(DiagnosticLogger.log('AUTOPOST-WARN',
          '$refType #$refId: loyalty accounts UNMAPPED — deferral entry skipped.'));
      return;
    }
    await accountingDao.createJournalEntry(
      description: description,
      date: DateTime.now(),
      lines: [
        JournalLine(
          accountId: earn ? deferral.id : liability.id,
          debit: amount,
          description: earn ? 'إيراد مؤجل لنقاط الولاء' : 'التزام برنامج الولاء',
        ),
        JournalLine(
          accountId: earn ? liability.id : deferral.id,
          credit: amount,
          description: earn ? 'التزام برنامج الولاء' : 'إيراد مؤجل لنقاط الولاء',
        ),
      ],
      referenceType: refType,
      referenceId: refId,
      isAutoPosted: true,
    );
  }

  /// عكسُ نقاط فاتورةٍ بالكامل عند الإلغاء/الحذف. idempotent: ما بقي من
  /// الفاتورة فقط (أي بعد خصم أيّ عكسٍ سابق)، وبمعرّفٍ حتميّ لا يتكرّر.
  Future<void> reverseLoyaltyForInvoiceVoid(
    int invoiceId, {
    String? invoiceGlobalId,
  }) async {
    if (SyncInterceptor.isClientMode) return;
    await transaction(() async {
    // النقاط المصروفة على الفاتورة تعود كلُّها (ما لم يُرجَّع منها) إلى الرصيد؛
    // وقيدُ الإلغاء يعكس سطرَ التزام الولاء مع قيد البيع نفسِه.
    await _loyaltyRestoreRedeemedOnVoid(invoiceId, invoiceGlobalId);
    final st = await loyaltyInvoiceState(invoiceId);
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
    });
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
    // 1-و: قيمةُ عجز النقاط التي خصمها المستدعي فعلاً من الرد (تُسجَّل بالملاحظة).
    double? shortfallDeducted,
  }) async {
    if (SyncInterceptor.isClientMode) return;
    final amount = returnAmount.abs();
    if (amount <= 0.01) return;
    // الاسترداد والعكس يمسّان الرد والالتزام: فشلهما يُرجع المستند كلّه.
    await transaction(() async {
      if (originalInvoiceId != null) {
        // الجزءُ الذي موّلته النقاط يعود **نقاطاً** (لا نقداً) بنسبة المرتجع.
        final orig = await getSalesInvoiceById(originalInvoiceId);
        await transaction(() => _loyaltyReturnRedeemed(
              invoiceId: originalInvoiceId,
              invoiceTotal: orig?.total ?? 0,
              returnAmount: amount,
              returnRef: returnRef,
            ));
      }
      final gid = 'loy-rev-ret-$returnRef';
      if (await _loyaltyGidExists(gid)) return;
      if (originalInvoiceId != null) {
        final w = await loyaltyReturnWanted(originalInvoiceId, amount, isFull);
        if (w == null) return;
        await transaction(() => _loyaltyReverse(
              customerId: w.customerId,
              programId: w.programId,
              wanted: w.wanted,
              saleId: originalInvoiceId,
              gid: gid,
              label: 'مرتجع $returnRef',
              shortfallDeducted: shortfallDeducted,
            ));
        return;
      }
      if (customerId == null || await isCashCustomer(customerId)) return;
      final program = await activeLoyaltyProgramOrdered();
      if (program == null) return;
      // مرتجعٌ سريعٌ بلا أصل: نفسُ الأساس (صافي قبل الضريبة والتوصيل) بتقريب
      // أقرب (عكسٌ لا منح: لا يُحرم العميل نقطةً بسبب كسرٍ).
      final ret = returnInvoiceId == null
          ? null
          : await getSalesInvoiceById(returnInvoiceId);
      final base = ret == null
          ? amount
          : loyaltyEarnBase(
              total: amount, tax: ret.tax.abs(), deliveryFee: ret.deliveryFee.abs());
      final wanted = (base * loyaltyEffectiveRate(program)).round();
      if (wanted <= 0) return;
      await transaction(() => _loyaltyReverse(
            customerId: customerId,
            programId: program.id,
            wanted: wanted,
            saleId: returnInvoiceId,
            gid: gid,
            label: 'مرتجع سريع $returnRef',
          ));
    });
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
      final row = await loyaltyBalanceRow(customerId, programId);
      final balance = row?.currentBalance ?? 0;
      if (points < 0 && balance + points < 0) {
        throw LoyaltyException(
          'لا يمكن خصم ${-points} نقطة: رصيد العميل الحالي $balance نقطة فقط.',
        );
      }
      await loyaltyLedgerWrite(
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

  // ═══════════════════════════════════════════════════════════════════════
  // الاستبدال في نقطة البيع — خصمُ فاتورةٍ قبل الضريبة (قرار المحاسب)
  // ═══════════════════════════════════════════════════════════════════════

  /// يطبّق الاستبدالَ على فاتورةٍ **داخل معاملتها**: حركةُ `redeem` سالبةٌ
  /// مرتبطةٌ بالفاتورة ومعرّفُها حتميٌّ (`loy-redeem-<gid>`) فالإعادةُ لا
  /// تُنقص مرّتين. يُعاد التحقق كاملاً (برنامج/رصيد/حدٌّ أدنى/سقف) من صفّ
  /// الفاتورة نفسِه — فلا يُصدَّق عميلٌ يرسل قيمةً —، وأيُّ رفضٍ يرمي
  /// [LoyaltyException] فتتراجع الفاتورةُ كلُّها. [value] مبلغُ الخصم.
  Future<void> applyLoyaltyRedeem({
    required int invoiceId,
    required int? customerId,
    required double value,
    String? invoiceGlobalId,
  }) async {
    if (value <= 0 || SyncInterceptor.isClientMode) return;
    final gid = 'loy-redeem-${invoiceGlobalId ?? invoiceId}';
    await transaction(() async {
      if (await _loyaltyGidExists(gid)) return;
      if (customerId == null || await isCashCustomer(customerId)) {
        throw LoyaltyException(loyaltyNeedsCustomerMessage());
      }
      final inv = await getSalesInvoiceById(invoiceId);
      if (inv == null) throw StateError('invoice #$invoiceId not found');
      final terms = await loyaltyRedeemTermsFor(customerId);
      if (terms == null) throw LoyaltyException(loyaltyNoProgramMessage());
      // صافي ما قبل خصم النقاط = (إجماليّ − ضريبة − توصيل) + قيمة النقاط.
      final net = FinancialUtils.round(
          inv.total - inv.tax - inv.deliveryFee + value);
      final r = resolveLoyaltyRedeem(
        spec: LoyaltyRedeemSpec(LoyaltyRedeemMode.value, value),
        terms: terms,
        net: net,
      );
      if (r.error != null) throw LoyaltyException(r.error!);
      final plan = r.plan!;
      final program = await activeLoyaltyProgramOrdered();
      await loyaltyLedgerWrite(
        customerId: customerId,
        programId: program!.id,
        type: 'redeem',
        points: -plan.points,
        saleId: invoiceId,
        notes: loyaltyNoteWithValue('استبدال نقاط — فاتورة #$invoiceId', plan.value),
        gid: gid,
        redeemedDelta: plan.points,
      );
    });
  }

  /// يُعيد إلى رصيد العميل حصّةَ المرتجع من النقاط المصروفة: حركةُ
  /// `reverse_redeem` موجبةٌ idempotent بمفتاح المرتجع.
  Future<void> _loyaltyReturnRedeemed({
    required int invoiceId,
    required double invoiceTotal,
    required double returnAmount,
    required String returnRef,
  }) async {
    final gid = 'loy-rev-redeem-$returnRef';
    if (await _loyaltyGidExists(gid)) return;
    final st = await loyaltyRedeemState(invoiceId);
    if (st.customerId == null || st.programId == null) return;
    final share = await loyaltyRedeemShareForReturn(invoiceId, invoiceTotal, returnAmount);
    if (share.points <= 0) return;
    await loyaltyLedgerWrite(
      customerId: st.customerId!,
      programId: st.programId!,
      type: 'reverse_redeem',
      points: share.points,
      saleId: invoiceId,
      notes: loyaltyNoteWithValue('إعادة نقاط مستخدمة — مرتجع $returnRef', share.value),
      gid: gid,
      redeemedDelta: -share.points,
    );
  }

  /// إلغاءُ فاتورةٍ استُبدلت عليها نقاط: تعود كلُّ النقاط التي لم تُرجَّع.
  Future<void> _loyaltyRestoreRedeemedOnVoid(
    int invoiceId,
    String? invoiceGlobalId,
  ) async {
    final gid = 'loy-rev-redeem-void-${invoiceGlobalId ?? invoiceId}';
    if (await _loyaltyGidExists(gid)) return;
    final st = await loyaltyRedeemState(invoiceId);
    final pts = st.points - st.retPoints;
    if (st.customerId == null || st.programId == null || pts <= 0) return;
    await loyaltyLedgerWrite(
      customerId: st.customerId!,
      programId: st.programId!,
      type: 'reverse_redeem',
      points: pts,
      saleId: invoiceId,
      notes: loyaltyNoteWithValue('إعادة نقاط مستخدمة — إلغاء فاتورة #$invoiceId',
          FinancialUtils.round(st.value - st.retValue)),
      gid: gid,
      redeemedDelta: -pts,
    );
  }

  /// رصيدُ نقاط عميلٍ في البرنامج النشط (للعرض في POS)؛ 0 بلا برنامج/رصيد.
  Future<int> loyaltyBalanceForCustomer(int customerId) async {
    final program = await activeLoyaltyProgramOrdered();
    if (program == null) return 0;
    return (await loyaltyBalanceRow(customerId, program.id))?.currentBalance ?? 0;
  }
}
