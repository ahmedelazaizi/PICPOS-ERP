part of '../database.dart';

/// Shift settlement: expected-vs-actual cash and variance posting.
extension TreasuryShiftSettlementDao on AppDatabase {
  /// PIR-06 Step 1: Calculate expected cash and record shift settlement
  /// Own transaction wrapper; nested in the close transaction it is a SAVEPOINT.
  Future<_ShiftSettlementResult> _settleShift({
    required Shift shift,
    required double actualCash,
    required DateTime endTime,
    String? notes,
    String closingMethod = 'normal',
    bool allowNegativeExpected = false,
    String? closingSnapshot,
    String Function(double expectedCash, double variance, DateTime endTime)?
    closingSnapshotBuilder,
  }) async {
    return transaction(() async {
      // DEFECT-027: the drawer-scope math lives in ONE place ([computeShiftDrawerScope])
      // — the stored settlement and the close dialog both read it.
      final scope = await computeShiftDrawerScope(shift, endTime);
      final txs = scope.userTxs;
      final drawerSafeIds = scope.drawerSafeIds;
      final drawerTxs = scope.drawerTxs;
      final expectedCash = scope.expectedCash;
      // Defect 376: an ordinary close of a negative expected would post a
      // phantom cash surplus. Refused BEFORE any write; only the force close
      // (manager + written reason) passes [allowNegativeExpected].
      if (!allowNegativeExpected &&
          ShiftExpectedNegativeException.violates(expectedCash)) {
        throw ShiftExpectedNegativeException(expectedCash);
      }
      final variance = actualCash - expectedCash;
      final effectiveSnapshot =
          closingSnapshotBuilder?.call(expectedCash, variance, endTime) ??
          closingSnapshot;

      await (update(shifts)..where((s) => s.id.equals(shift.id))).write(
        ShiftsCompanion(
          endTime: Value(endTime),
          expectedCash: Value(expectedCash),
          actualCash: Value(actualCash),
          variance: Value(variance),
          status: const Value('closing'),
          notes: Value(notes),
          closingMethod: Value(closingMethod),
          // Absent(), not Value(null): a close path that doesn't supply a
          // snapshot must leave any existing one alone rather than erase it.
          closingSnapshot: effectiveSnapshot == null
              ? const Value.absent()
              : Value(effectiveSnapshot),
        ),
      );

      // موضعٌ واحدٌ لتعريف الدرج — راجع `domain/models/shift_drawer_resolver.dart`.
      final moved = <int, double>{};
      for (final t in drawerTxs) {
        moved[t.safeId] = (moved[t.safeId] ?? 0) + t.amount.abs();
      }
      final primaryDrawer = resolveShiftDrawer(
        cashSafeIdsInBranch: drawerSafeIds,
        movedBySafeId: moved,
      );

      return _ShiftSettlementResult(
        variance: variance,
        transactions: txs,
        drawerSafeId: primaryDrawer,
      );
    });
  }

  /// H2 · الطرفُ الغائب: فرقُ الوردية كان يُقيَّد في الأستاذ وحدَه (‏دائن
  /// نقدية للعجز) بينما `safes.balance` يبقى كما هو ⇒ حسابُ النقدية والخزنةُ
  /// ينفصلان بمقدار الفرق، **وتتراكم الفجوةُ كلَّ وردية**، ولا أثرَ للفرق في
  /// كشف حركة الخزنة يراه مراجع.
  ///
  /// مقيس: عجزُ ٥٠ ⇒ الأستاذ ينزل ٥٠ والخزنةُ لا تنزل شيئاً.
  ///
  /// يُنادى من [closeShiftWithAudit] داخل معاملة الإقفال الواحدة (R5): تعشيش
  /// `transaction()` على SQLite هو SAVEPOINT على الاتصال نفسه (مثبَت في
  /// `test/qa_e2e/tx_semantics_test.dart`) — لا deadlock؛ و517 لا يظهر إلا بين
  /// اتصالين. فشله يُرجع الإقفال كلَّه.
  Future<void> _postVarianceSafeTransaction({
    required int shiftId,
    required int safeId,
    required double variance,
    required DateTime endTime,
    required int userId,
  }) async {
    final safe = await (select(
      safes,
    )..where((s) => s.id.equals(safeId))).getSingleOrNull();
    if (safe == null) return;
    final prior =
        await (select(safeTransactions)
              ..where(
                (t) =>
                    t.safeId.equals(safeId) &
                    t.referenceType.equals('shift_close') &
                    t.referenceId.equals(shiftId) &
                    t.category.equals('shift_variance'),
              )
              ..limit(1))
            .getSingleOrNull();
    if (prior != null) return;

    final isShortage = variance < 0;
    final amount = variance.abs();
    await createSafeTransaction(
      SafeTransactionsCompanion.insert(
        voucherNumber: 'SHV-$shiftId-${safe.id}',
        safeId: safe.id,
        transactionType: isShortage ? 'payment' : 'receipt',
        category: 'shift_variance',
        amount: amount,
        balanceAfter: safe.balance + (isShortage ? -amount : amount),
        referenceType: const Value('shift_close'),
        referenceId: Value(shiftId),
        description: Value(
          isShortage
              ? 'تسوية عجز إقفال وردية #$shiftId'
              : 'تسوية فائض إقفال وردية #$shiftId',
        ),
        userId: Value(userId),
        createdAt: Value(endTime),
      ),
    );
  }

  /// PIR-06 Step 2: Generate journal entry for cash variance (shortage/surplus)
  ///
  /// PHASE-2 FIX: Exceptions here propagate to the parent closeShift transaction.
  /// A failed GL entry must roll back the entire shift-close to prevent
  /// "shift closed but variance unrecorded" silent data corruption.
  ///
  /// EXCEPTION: Accounts that are not yet configured in the Chart of Accounts
  /// produce a safe warning only — the shift close still completes, which is
  /// the correct business behaviour when no variance accounts are mapped.
  Future<void> _postVarianceJournalEntry({
    required int shiftId,
    required double variance,
    required DateTime endTime,
    required int? drawerSafeId,

    /// من أغلق ومن اعتمد الفرق — يُلحَق بوصف القيد (قرار المالك: الفرق لا
    /// يُرفض أبداً، ويُنسَب لأصحابه). `null` يُبقي الوصفَ كما كان.
    String? attribution,
  }) async {
    // ── الدرجُ الذي حُسم فعلاً، لا مفتاحُ إعدادات ────────────────────────
    //
    // 🔴 كان هنا `getSetting('pos_cash_safe_id')` ثمّ `?? '1'`. و`_settleShift`
    // قد حسم الدرجَ سلفاً بـ`resolveShiftDrawer` — وهي الدالّةُ التي يقول
    // توثيقُها إنّها «موضعٌ واحدٌ لتعريف الدرج» وإنّها «ستحلّ محلَّها في
    // تسوية فرقِ الوردية» — وكتب حركةَ الفرق على **ذلك** الدرج
    // (`_postVarianceSafeTransaction(safeId: settlementResult.drawerSafeId!)`).
    //
    // فعلى فرعٍ متعدّدِ الأدراج كانت حركةُ الخزنة تقع على الدرج الثالث
    // بينما وصفُ القيد يسمّي الدرجَ الأوّل — ومع توجيه الحساب إلى الدرج
    // كان القيدُ نفسُه سيقع على الخزنة الخطأ. فيُمرَّر الدرجُ المحسوم.
    final primarySafe = drawerSafeId == null
        ? null
        : await (select(
            safes,
          )..where((s) => s.id.equals(drawerSafeId))).getSingleOrNull();
    final resolvedBranchId = primarySafe?.branchId;

    // ── حسابُ **هذا الدرج** لا حسابُ النقديّة العامّ ──────────────────────
    //
    // العجزُ أو الفائضُ وقع في درجٍ بعينه، وحركةُ الخزنة سُجِّلت عليه. وكان
    // القيدُ يُرحَّل على حساب الغرض العامّ ⇒ رصيدُ الدرج يتحرّك في جدوله
    // وحسابُه في الأستاذ لا يتحرّك، و`1111` يحمل فرقاً لا درجَ يملكه.
    final cashAccount =
        await resolveSafeGlAccount(primarySafe) ??
        await accountingDao.getLeafAccountByPurpose('cash');
    if (cashAccount == null) {
      throw StateError('لا يمكن إغلاق الوردية: حساب النقدية غير مربوط.');
    }

    // Spec 083 — thread the safe name into JE descriptions so multi-safe
    // installs can tell at a glance WHICH till had the shortage/surplus.
    // Pre-spec, every variance JE read "تعديل نقدية — عجز" with no
    // attribution; in branches with several safes the operator couldn't
    // tell which till the entry belonged to without cross-referencing
    // the shift. `primarySafe` may legitimately be null on legacy installs
    // (settings never seeded) — fall back to the unattributed format.
    final safeName = primarySafe?.name;
    final safeSuffix = safeName != null ? ' — $safeName' : '';

    final lines = <JournalLine>[];
    if (variance < 0) {
      // Shortage: Dr Cash Shortage Expense, Cr Cash
      final shortageAccount = await accountingDao.getAccountByCode(
        await accountingDao.getMappedAccountCode(
          'cash_shortage',
          AccountingDao.accountPurposes['cash_shortage']!,
        ),
      );
      if (shortageAccount == null) {
        throw StateError('لا يمكن إغلاق الوردية: حساب عجز النقدية غير مربوط.');
      }
      lines.add(
        JournalLine(
          accountId: shortageAccount.id,
          debit: variance.abs(),
          description: 'عجز صندوق — إقفال وردية #$shiftId$safeSuffix',
        ),
      );
      lines.add(
        JournalLine(
          accountId: cashAccount.id,
          credit: variance.abs(),
          description: 'تعديل نقدية — عجز$safeSuffix',
        ),
      );
    } else {
      // Surplus: Dr Cash, Cr Cash Surplus Revenue
      final surplusAccount = await accountingDao.getAccountByCode(
        await accountingDao.getMappedAccountCode(
          'cash_surplus',
          AccountingDao.accountPurposes['cash_surplus']!,
        ),
      );
      if (surplusAccount == null) {
        throw StateError('لا يمكن إغلاق الوردية: حساب فائض النقدية غير مربوط.');
      }
      lines.add(
        JournalLine(
          accountId: cashAccount.id,
          debit: variance,
          description: 'فائض نقدية — إقفال وردية #$shiftId$safeSuffix',
        ),
      );
      lines.add(
        JournalLine(
          accountId: surplusAccount.id,
          credit: variance,
          description: 'فائض صندوق — إقفال وردية$safeSuffix',
        ),
      );
    }

    if (lines.isNotEmpty) {
      // Phase 5A.8 (Issue 2) — derive a deterministic globalId for the
      // variance JE from the shift's own globalId. Both client and server
      // run this same DAO during shift close (server when reconstructing
      // the missing shift, client when closing locally). Without a stable
      // globalId, each side wrote a JE with a random UUID, and the sync
      // pull duplicated the variance entry in the General Ledger. With
      // the deterministic globalId, JournalSyncStrategy's Tier 1 dedup
      // recognises the match and updates instead of inserting.
      //
      // Older shifts (created before openShift started auto-minting a
      // globalId in commit 7900XXX) may not have one. In that legacy
      // case we fall back to null and accept random globalId — those
      // shifts predate the multi-device era and won't dedupe, but won't
      // duplicate within a single device either.
      final shiftRow =
          await (select(shifts)
                ..where((s) => s.id.equals(shiftId))
                ..limit(1))
              .getSingleOrNull();
      // Spec 129 F5 — canonical schema `je-shiftclose-<shiftGid>-close`.
      // The legacy `je-shift-variance-<shiftGid>` format from Phase 5A.8
      // (Issue 2) served the same dedup goal but didn't follow the F5
      // formula. Existing legacy rows stay in the DB; new posts use the
      // canonical helper. Shifts without a globalId (very old rows) fall
      // back to null and accept random UUID (same behaviour as before).
      final detGlobalId =
          (shiftRow?.globalId != null && shiftRow!.globalId!.isNotEmpty)
          ? JournalEntryGid.compute(
              sourceType: JournalEntryGid.sourceShiftClose,
              sourceGid: shiftRow.globalId!,
              verb: 'close',
            )
          : null;
      if (detGlobalId != null) {
        unawaited(
          DiagnosticLogger.log(
            DiagnosticLogger.gidAutopost,
            'sourceType=shiftclose sourceGid=${shiftRow!.globalId!.substring(0, 8)} '
            'verb=close shiftId=$shiftId',
          ),
        );
      }
      // Throws on DB failure → propagates to parent transaction → rollback
      await accountingDao.createJournalEntry(
        description: _withShiftAttribution(
          description: 'قيد فرق إقفال وردية #$shiftId$safeSuffix',
          attribution: attribution,
        ),
        date: endTime,
        lines: lines,
        referenceType: 'shift_close',
        referenceId: shiftId,
        isAutoPosted: true,
        branchId: resolvedBranchId,
        globalId: detGlobalId,
      );
    }
  }
}

// Appends who closed / approved the shift to a variance JE description.
// A function (not inline) so the base description literal stays intact.
String _withShiftAttribution({required String description, String? attribution}) =>
    attribution == null ? description : '$description — $attribution';

/// DEFECT-027 — the ONE definition of a shift's drawer scope and expected cash.
///
/// Used by the stored settlement ([_settleShift]) and by the shift-close dialog
/// ([getShiftClosingAggregates] with shiftId), so the cashier counts against
/// exactly the number that gets stored. expectedCash is the DRAWER-level
/// figure (everyone who touched the drawer); userTxs stays user-scoped and only
/// drives the sweep of this shift's own money in _closeShiftSafes: its cash rows
/// are those of the shift's drawer, so the close hands over what was counted.
extension TreasuryShiftDrawerScope on AppDatabase {
  Future<({List<SafeTransactionData> userTxs, Set<int> drawerSafeIds, List<SafeTransactionData> drawerTxs, double expectedCash})>
  computeShiftDrawerScope(Shift shift, DateTime endTime) async {
      // ⚠️ نطاقان مختلفان عن قصد، وخلطُهما كان أصلَ عطبٍ ماليّ:
      //
      // [txs] — مفلترةٌ بـ`shift.userId` — تخصّ **التصريف** وحدَه
      //   (`_closeShiftSafes`, Spec 136 ISS-8): الإقفال يرحّل صافيَ ما حرّكته
      //   هذه الوردية فقط، ويترك فلوسَ الورديات الأخرى في الدرج.
      //
      // [drawerTxs] — بلا فلترِ مستخدم — تخصّ **التوقّع**: `expectedCash`
      //   يوصف ما ينبغي أن يكون في الدرج **فعلاً**، والدرجُ واحدٌ يشترك فيه
      //   كلُّ من مسّه. والكاشير يعدّه كلَّه.
      //
      // قبل الفصل كان الاثنان نطاقاً واحداً، فأيُّ إيصالٍ على نفس الدرج
      // بمستخدمٍ آخر يسقط من التوقّع بينما فلوسُه في الدرج:
      //   * بيعةُ مديرٍ بلا وردية (الفورك يتخطّى `_ensureShiftOpen` له)
      //     ⇒ **فائضٌ** بحجمها بالضبط، فيُقيَّد «فائض نقدية» مدين نقدية /
      //     دائن إيراد — والمبلغُ نفسُه كان قد قُيِّد بقيد البيعة. النتيجة:
      //     النقديةُ في الأستاذ مرّتين وإيرادٌ وهميّ. مقيس: فرقُ +٢٠٠.
      //   * سندُ صرفٍ يوقّعه مشرفٌ على درج الكاشير ⇒ **عجزٌ وهميّ** بحجمه.
      // D2 — نافذةُ الوردية = [بدء، نهاية] **بلا** صفوف تصريف الإقفال
      // (`category = 'shift_closing'`: سحبُ الدرج وإيصالُ الخزنة الرئيسية؛ هذا
      // ما يكتبه `_closeShiftSafes`) **وبلا** صفوف الثانية المشتركة مع إقفالٍ
      // مجاور: طابع SQLite بدقة الثانية فتقع صفوفُ الإقفال السابق ومبيعاتُ
      // ثانيةِ الحدّ في نافذتَي الورديتين. الحدّ يُحسم بترتيب id: ما سبق صفَّ
      // تصريف الإقفال في تلك الثانية يخصّ الإقفال، وما تلاه يخصّ الفتح.
      final (:afterId, :beforeId) = await _shiftBoundaryIds(shift);
      Expression<bool> inWindow($SafeTransactionsTable t) =>
          t.createdAt.isBetween(
            Variable(shift.startTime),
            Variable(endTime),
          ) &
          t.category.equals('shift_closing').not() &
          (afterId == null
              ? const Constant(true)
              : (t.createdAt.isBiggerThanValue(shift.startTime) |
                    t.id.isBiggerThanValue(afterId))) &
          (beforeId == null
              ? const Constant(true)
              : (t.createdAt.isSmallerThanValue(endTime) |
                    t.id.isSmallerThanValue(beforeId)));

      final txs =
          await (select(safeTransactions)..where(
                (t) => t.userId.equals(shift.userId) & inWindow(t),
              ))
              .get();

      // Only count transactions that belong to cash-type safes.
      // Bank/visa and click collections are settled electronically — including
      // them in expectedCash inflates it relative to actualCash (physical drawer)
      // and produces a phantom deficit equal to the non-cash collections.
      final cashSafes = await (select(
        safes,
      )..where((s) => s.safeType.equals('cash'))).get();
      final cashSafeIds = {for (final s in cashSafes) s.id};

      // الدرجُ (أو الأدراج) التي تخصّ هذه الوردية: ما لمسَته فعلاً. وإن لم
      // تلمس شيئاً فأدراجُ فرعِها النقدية — وإلا بقيت وردية «بلا حركةٍ خاصة»
      // عمياءَ عن بيعةٍ حصلت على درجها.
      // SAFE-1 (م-9): وما كان صندوقَ زميلٍ حين لمسَته (سندُ مشرفٍ عليه) ليس
      // درجَها: نقدُه يُعدّ في وردية صاحبه وحدها.
      final firstTouch = <int, DateTime>{};
      for (final t in txs) {
        if (!cashSafeIds.contains(t.safeId)) continue;
        final seen = firstTouch[t.safeId];
        if (seen == null || t.createdAt.isBefore(seen)) {
          firstTouch[t.safeId] = t.createdAt;
        }
      }
      var drawerSafeIds = <int>{};
      for (final e in firstTouch.entries) {
        final owner = (await cashDrawerOwners(e.value))[e.key];
        if (owner == null || owner == shift.userId) drawerSafeIds.add(e.key);
      }
      // SAFE-1: صندوقُ صاحب الوردية يومَ فُتحت هو درجُها وحدَه، تحرّك أو لم
      // يتحرّك. وبلا صندوقٍ مخصَّص يبقى التعريفُ السابق، بلا صناديق الزملاء.
      final owners = await cashDrawerOwners(shift.startTime);
      final own = {
        for (final e in owners.entries)
          if (e.value == shift.userId && cashSafeIds.contains(e.key)) e.key,
      };
      if (own.isNotEmpty) {
        drawerSafeIds = own;
      } else if (drawerSafeIds.isEmpty) {
        drawerSafeIds = {
          for (final s in cashSafes)
            if ((shift.branchId == null || s.branchId == shift.branchId) &&
                !owners.containsKey(s.id))
              s.id,
        };
      }

      final drawerTxs = drawerSafeIds.isEmpty
          ? <SafeTransactionData>[]
          : await (select(safeTransactions)..where(
                  (t) => t.safeId.isIn(drawerSafeIds) & inWindow(t),
                ))
                .get();

      double totalReceipts = 0;
      double totalPayments = 0;

      for (final t in drawerTxs) {
        // صفُّ تسوية الفرق (‏[_postVarianceSafeTransaction]) **تصحيحٌ لعدٍّ
        // سابق** لا حركةَ درجٍ حقيقية، فلا يدخل توقّعَ أيّ وردية. وبدون
        // استثنائه يتسرّب إلى الوردية التالية حين يتلامس وقتُ الإقفال مع وقت
        // الفتح (‏`isBetween` شاملُ الطرفين) فيتضاعف الفرقُ المقيس: مقيس
        // ٢٠ بدل ١٠ في `atomicity_variance_test`.
        if (t.category == 'shift_variance') continue;
        if (t.transactionType == 'receipt') {
          totalReceipts += t.amount;
        } else if (t.transactionType == 'payment') {
          totalPayments += t.amount;
        }
      }

      final expectedCash = shift.openingBalance + totalReceipts - totalPayments;
      // م-8: نقدٌ حرّكه صاحبُ الوردية في صندوقٍ غير درجها لم يعدّه ولم يسلّمه.
      final ownTxs = [
        for (final t in txs)
          if (!cashSafeIds.contains(t.safeId) || drawerSafeIds.contains(t.safeId))
            t,
      ];
      return (userTxs: ownTxs, drawerSafeIds: drawerSafeIds, drawerTxs: drawerTxs, expectedCash: expectedCash);
  }

  /// فاصلا ثانيةِ الحدّ (D2) بترتيب `safe_transactions.id`:
  /// [afterId] آخرُ صفِّ تصريفٍ لإقفالِ وردية **سابقةٍ لهذا المستخدم** كُتب في
  /// ثانية بدء هذه الوردية؛ فما id ≤ هذا الرقم في تلك الثانية يخصّ ذاك الإقفال.
  /// [beforeId] أوّلُ صفِّ تصريفٍ لإقفال هذه الوردية نفسها؛ فما id > هذا الرقم
  /// في ثانية نهايتها جاء بعد الإقفال ويخصّ الورديةَ التالية. كلاهما `null` إن
  /// لم يوجد صفُّ تصريف (لا تغيير عن التعريف السابق).
  Future<({int? afterId, int? beforeId})> _shiftBoundaryIds(Shift shift) async {
    final maxId = safeTransactions.id.max();
    final minId = safeTransactions.id.min();
    final closing = safeTransactions.category.equals('shift_closing');
    final afterId = await (selectOnly(safeTransactions)
          ..addColumns([maxId])
          ..where(
            closing &
                safeTransactions.userId.equals(shift.userId) &
                safeTransactions.createdAt.equals(shift.startTime) &
                safeTransactions.referenceId.equals(shift.id).not(),
          ))
        .map((r) => r.read(maxId))
        .getSingle();
    final beforeId = await (selectOnly(safeTransactions)
          ..addColumns([minId])
          ..where(closing & safeTransactions.referenceId.equals(shift.id)))
        .map((r) => r.read(minId))
        .getSingle();
    return (afterId: afterId, beforeId: beforeId);
  }
}
