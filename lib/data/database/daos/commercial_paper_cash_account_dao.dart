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

// P-0 (رد المحاسب 29-11 س-ج3): أُزيل فرع إلغاء المستلمة (`_cpIsLiveCancel` وقيده
// وأثر رصيده) — «لا يوجد إلغاء شيك مطلقاً». يبقى فرع إعادة الإيداع حتى CH-1.
const _cpDepositStatuses = {'deposited', 'deposited_for_collection'};

/// رمز رفض إلغاء الشيك المستلم (يُرجَع من المضيف بـ409 ويُصنَّف عند العميل رفضاً نهائياً).
const kChequeCancelNotAllowedCode = 'cheque_cancel_not_allowed';

/// رد المحاسب 29-11 س-ج3: «لا يوجد إلغاء شيك مطلقاً؛ خطأ الإدخال بعكس المستند
/// حسب الصلاحية». يُرمى قبل أي كتابة فلا قيد ولا رصيد ولا حالة ولا سطر تاريخ.
class ChequeCancelNotAllowedException implements Exception {
  const ChequeCancelNotAllowedException();
  static const message =
      'لا يوجد إلغاء للشيك؛ خطأ الإدخال يُعالَج بعكس المستند حسب الصلاحية '
      '(قرار المحاسب)';
  @override
  String toString() => '$message [$kChequeCancelNotAllowedCode]';
}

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

  /// أسطر قيد إعادة الإيداع، أو null إن لم ينطبق الانتقال (الإلغاء أُزيل: P-0).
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
    if (!_cpIsRedeposit(paper, oldStatus, newStatus)) return null;
    if (notesReceivable == null) {
      await warnMissing('notes_receivable', 'received/$newStatus');
    }
    if (receivables == null) {
      await warnMissing('receivables', 'received/$newStatus');
    }
    final nr = notesReceivable!.id;
    final ar = receivables!.id;
    final a = paper.amount;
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
  /// إعادة الإيداع تُنقص الرصيد (−) — اصطلاح الإشارة: سالب = دائن للعميل؛ استلام
  /// الشيك خفّضه بالمبلغ.
  Future<void> _cpApplyReceiptReversalBalance(
    CommercialPaperData paper,
    String oldStatus,
    String newStatus,
  ) async {
    if (_cpIsRedeposit(paper, oldStatus, newStatus)) {
      await accountingDao.adjustPartyBalance(paper.partyId, -paper.amount);
    }
  }

  /// PAY-1 — ما سدّده الشيكُ من فواتير يتبع رصيدَ الطرف: يعود متبقّياً عند
  /// الارتداد ويُسدَّد ثانيةً عند إعادة الإيداع. جهازُ العميل لا يكتبه: صفوفُ
  /// التوزيع بمعرّفات المضيف، و`paid` يصله مع الفاتورة.
  Future<void> _cpMoveInvoiceAllocations(
    CommercialPaperData paper,
    String oldStatus,
    String newStatus,
  ) async {
    if (SyncInterceptor.isClientMode) return;
    if (newStatus == 'bounced') {
      await reverseChequeAllocations(_cpPaperSourceGid(paper));
    } else if (_cpIsRedeposit(paper, oldStatus, newStatus)) {
      await reapplyChequeAllocations(_cpPaperSourceGid(paper));
    }
  }
}
