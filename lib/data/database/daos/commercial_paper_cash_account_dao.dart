part of '../database.dart';

extension CommercialPaperCashAccountDao on AppDatabase {
  Future<({Account? cash, Account? bank})> _cpResolvePaperCashAccounts(
    CommercialPaperData paper,
    String oldStatus,
    String newStatus,
    Account? counterOverride,
  ) async {
    final defaultCash = await _cpResolveAccount('cash');
    final defaultBank = await _cpResolveAccount('bank');
    final cash = counterOverride ?? defaultCash;
    final bank = counterOverride ?? defaultBank;
    if (counterOverride != null ||
        (newStatus != 'cashed' && newStatus != 'collected')) {
      return (cash: cash, bank: bank);
    }
    return _cpResolvePaperCollectionAccounts(paper, oldStatus, defaultCash, defaultBank);
  }

  Future<({Account? cash, Account? bank})> _cpResolvePaperCollectionAccounts(
    CommercialPaperData paper,
    String oldStatus,
    Account? defaultCash,
    Account? defaultBank,
  ) {
    final viaBank = paper.direction != 'received' ||
        oldStatus == 'deposited' ||
        oldStatus == 'deposited_for_collection';
    return viaBank
        ? _cpResolveBankCollectionAccounts(paper, defaultCash, defaultBank)
        : _cpResolveCashCollectionAccounts(paper, defaultCash, defaultBank);
  }

  Future<({Account? cash, Account? bank})> _cpResolveCashCollectionAccounts(
    CommercialPaperData paper,
    Account? defaultCash,
    Account? defaultBank,
  ) async {
    final safe = await _cpResolveSafeForPaper(paper, bank: false);
    final linked = safe?.linkedAccountId == null
        ? null
        : await accountingDao.getAccountById(safe!.linkedAccountId!);
    return (cash: linked ?? defaultCash, bank: defaultBank);
  }

  Future<({Account? cash, Account? bank})> _cpResolveBankCollectionAccounts(
    CommercialPaperData paper,
    Account? defaultCash,
    Account? defaultBank,
  ) async {
    final safe = await _cpResolveSafeForPaper(paper, bank: true);
    final linked = safe?.linkedAccountId == null
        ? null
        : await accountingDao.getAccountById(safe!.linkedAccountId!);
    return (cash: defaultCash, bank: linked ?? defaultBank);
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// P4-ب1أ — أثر الاستلام العكسي للشيكات المستلمة (إلغاء / إعادة إيداع) ودورة
// إعادة الإيداع. مستخرَج من commercial_papers_dao.dart (سقف حجم الملف).
// المرجع: .agents/qa/p4_balances_cheques_analysis.md §2-د-1 و§2-د-3.
//
// ⚠️ هذا الملف **جزء من المكتبة** (part of database.dart) بالتصميم: الدوال
//    الخاصة `_cp…` في commercial_papers_dao.dart لا تُرى من مكتبة أخرى.
// ═══════════════════════════════════════════════════════════════════════════

/// الحالات التي تكون فيها الورقة المستلمة «حيّة عندنا» فيكون الاستلام قد قيّد أثره
/// ولم يُعكس بعد (pending يقيّد؛ in_portfolio/deposited* بلا قيد وسيط).
const _cpLiveReceivedStatuses = {
  'pending',
  'in_portfolio',
  'deposited',
  'deposited_for_collection',
};
const _cpDepositStatuses = {'deposited', 'deposited_for_collection'};

/// قرار المالك (2026-11-27): التحصيل الجزئي معطَّل حتى الإصدار 202.
const kPartialCollectionDisabledMessage =
    'التحصيل الجزئي للشيك غير مفعَّل حالياً';

/// مفتاح الإيقاف المؤقت للتحصيل الجزئي (getter لا const حتى لا يُعدّ ما بعده
/// شيفرة ميتة). يُقلب إلى true مع عمود collected_amount في 202.
bool get _cpPartialCollectionEnabled => false;

extension CommercialPaperReceiptReversalSupport on AppDatabase {
  String _cpPaperSourceGid(CommercialPaperData paper) =>
      (paper.globalId != null && paper.globalId!.isNotEmpty)
          ? paper.globalId!
          : 'cp-id-${paper.id}';

  bool _cpIsRedeposit(
      CommercialPaperData paper, String oldStatus, String newStatus) {
    // الشيك المظهَّر ثم المرتد (endorsedToPartyId != null) خارج النطاق (ب-1ب).
    return paper.direction == 'received' &&
        paper.endorsedToPartyId == null &&
        oldStatus == 'bounced' &&
        _cpDepositStatuses.contains(newStatus);
  }

  bool _cpIsLiveCancel(
      CommercialPaperData paper, String oldStatus, String newStatus) {
    // الإلغاء من endorsed لا يُمَسّ (ب-1ب)؛ ومن bounced لا أثر قائماً ليُعكس.
    return paper.direction == 'received' &&
        newStatus == 'cancelled' &&
        _cpLiveReceivedStatuses.contains(oldStatus);
  }

  /// عدد مرات إعادة الإيداع المسجَّلة في paper_status_history (bounced→deposited*).
  Future<int> _cpRedepositCount(int paperId) async {
    final rows = await (select(paperStatusHistory)
          ..where((h) =>
              h.paperId.equals(paperId) &
              h.fromStatus.equals('bounced') &
              h.toStatus.isIn(_cpDepositStatuses)))
        .get();
    return rows.length;
  }

  /// فعل القيد الحتمي: الدورة الأولى (بلا إعادة إيداع) = اسم الحالة بلا تغيير
  /// (توافق البيانات القائمة)؛ إعادة الإيداع `redeposit_<n>` (n = عدد مرات إعادة
  /// الإيداع السابقة)؛ والتحصيل/الارتداد في الدورة k≥1: `<verb>_c<k>`.
  /// (شرطة `-` ممنوعة في الفعل: JournalEntryGid.compute.)
  Future<String> _cpJeVerb(
      CommercialPaperData paper, String oldStatus, String newStatus) async {
    if (paper.direction != 'received') return newStatus;
    if (_cpIsRedeposit(paper, oldStatus, newStatus)) {
      // صف التاريخ للانتقال الحالي مكتوب قبل الترحيل ⇒ السابقة = العدد − 1.
      final n = await _cpRedepositCount(paper.id) - 1;
      return 'redeposit_${n < 0 ? 0 : n}';
    }
    if (newStatus == 'collected' ||
        newStatus == 'cashed' ||
        newStatus == 'bounced') {
      final cycle = await _cpRedepositCount(paper.id);
      if (cycle > 0) return '${newStatus}_c$cycle';
    }
    return newStatus;
  }

  String _cpPaperJeGid(CommercialPaperData paper, String verb) =>
      JournalEntryGid.compute(
        sourceType: JournalEntryGid.sourceCommercialPaper,
        sourceGid: _cpPaperSourceGid(paper),
        verb: verb,
      );

  /// هل قيّد الأثر العكسي (إلغاء/إعادة إيداع) فعلاً؟ — يستعمله كشف الحساب فلا
  /// يعرض حركةً لم تمسّ الرصيد (أوراق ملغاة قبل هذا الإصلاح).
  Future<bool> _cpPaperJeExists(CommercialPaperData paper, String verb) async {
    final row = await (select(journalEntries)
          ..where((e) =>
              e.globalId.equals(_cpPaperJeGid(paper, verb)) &
              e.isDeleted.equals(false))
          ..limit(1))
        .getSingleOrNull();
    return row != null;
  }

  /// أسطر القيد العكسي للإلغاء/إعادة الإيداع، أو null إن لم ينطبق الانتقال.
  ///   إلغاء:        مدين حساب العميل (الذمة) / دائن أوراق القبض
  ///   إعادة إيداع:  مدين أوراق القبض / دائن حساب العميل
  Future<({List<JournalLine> lines, String description})?>
      _cpReceiptReversalLines(
    CommercialPaperData paper,
    String oldStatus,
    String newStatus,
    Account? notesReceivable,
    Account? receivables,
    String chequeRef,
    Future<void> Function(String purpose, String transition) warnMissing,
  ) async {
    final cancel = _cpIsLiveCancel(paper, oldStatus, newStatus);
    final redeposit = _cpIsRedeposit(paper, oldStatus, newStatus);
    if (!cancel && !redeposit) return null;
    if (notesReceivable == null) {
      await warnMissing('notes_receivable', 'received/$newStatus');
    }
    if (receivables == null) {
      await warnMissing('receivables', 'received/$newStatus');
    }
    final nr = notesReceivable!.id;
    final ar = receivables!.id;
    final a = paper.amount;
    if (cancel) {
      return (
        description: 'إلغاء شيك رقم ${paper.paperNumber}',
        lines: [
          JournalLine(
              accountId: ar,
              debit: a,
              credit: 0,
              description: 'إلغاء $chequeRef'),
          JournalLine(
              accountId: nr,
              debit: 0,
              credit: a,
              description: 'أوراق قبض - إلغاء $chequeRef'),
        ],
      );
    }
    return (
      description: 'إعادة إيداع شيك رقم ${paper.paperNumber}',
      lines: [
        JournalLine(
            accountId: nr,
            debit: a,
            credit: 0,
            description: 'أوراق قبض - إعادة إيداع $chequeRef'),
        JournalLine(
            accountId: ar,
            debit: 0,
            credit: a,
            description: 'إعادة إيداع $chequeRef'),
      ],
    );
  }

  /// أثر الرصيد المقابل (مرة واحدة: يُستدعى فقط بعد إدراج قيد جديد فعلاً):
  /// الإلغاء يعيد الدين (+)، وإعادة الإيداع تُنقصه (−) — اصطلاح الإشارة: سالب =
  /// دائن للعميل؛ استلام الشيك خفّضه بالمبلغ.
  Future<void> _cpApplyReceiptReversalBalance(
    CommercialPaperData paper,
    String oldStatus,
    String newStatus,
  ) async {
    if (_cpIsLiveCancel(paper, oldStatus, newStatus)) {
      await accountingDao.adjustPartyBalance(paper.partyId, paper.amount);
    } else if (_cpIsRedeposit(paper, oldStatus, newStatus)) {
      await accountingDao.adjustPartyBalance(paper.partyId, -paper.amount);
    }
  }

  /// التنفيذ القديم للتحصيل الجزئي — **معطَّل** (انظر partialCollection). محفوظ
  /// حرفياً لعودته في الإصدار 202 (عيوب 3 و4 في p4_balances_cheques_analysis.md
  /// تُعالَج حينها بعمود collected_amount؛ لا تُفعَّل قبل ذلك).
  Future<void> _cpPartialCollectionLegacy({
    required int paperId,
    required double collectedAmount,
    required int changedBy,
    int? costCenterId,
    String? notes,
  }) async {
    await _ensureValidActor(changedBy);
    await transaction(() async {
      final paper = await getCommercialPaper(paperId);
      if (paper == null) throw Exception('الورقة التجارية غير موجودة');
      if (paper.status == 'cashed' || paper.status == 'cancelled') {
        throw Exception('الورقة محصلة بالكامل أو ملغاة');
      }
      if (collectedAmount <= 0 || collectedAmount >= paper.amount) {
        throw Exception('المبلغ المحصل يجب أن يكون أقل من إجمالي الورقة');
      }

      // 0. Soft/Hard Period Closing Gating
      await accountingDao.validateFinancialPeriod(DateTime.now(),
          operation: 'تحصيل جزئي ورقة تجارية');

      final remaining = paper.amount - collectedAmount;

      // Update amount to remaining
      await (update(commercialPapers)..where((p) => p.id.equals(paperId)))
          .write(CommercialPapersCompanion(amount: Value(remaining)));

      // Record partial collection
      await into(paperStatusHistory).insert(
        PaperStatusHistoryCompanion.insert(
          paperId: paperId,
          fromStatus: paper.status,
          toStatus: 'partial_collected',
          changedBy: changedBy,
          notes: Value(notes ??
              'تحصيل جزئي: ${collectedAmount.toStringAsFixed(AppConstants.decimalPlaces)} — المتبقي: ${remaining.toStringAsFixed(AppConstants.decimalPlaces)}'),
        ),
      );

      final cashAccount = await _cpResolveAccount('cash');
      final receivableAccount = await _cpResolveAccount('notes_receivable');
      if (cashAccount != null && receivableAccount != null) {
        await accountingDao.createJournalEntry(
          description: 'تحصيل جزئي ورقة تجارية #${paper.paperNumber}',
          date: DateTime.now(),
          lines: [
            JournalLine(
                accountId: cashAccount.id,
                debit: collectedAmount,
                description: 'تحصيل جزئي'),
            JournalLine(
                accountId: receivableAccount.id,
                credit: collectedAmount,
                description: 'تخفيض ذمم'),
          ],
          referenceType: 'commercial_paper',
          referenceId: paperId,
          isAutoPosted: true,
          costCenterId: costCenterId,
        );
      }
    });
  }
}
