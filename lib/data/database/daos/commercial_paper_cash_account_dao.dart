part of '../database.dart';

extension CommercialPaperCashAccountDao on AppDatabase {
  /// The JE's contra leg: the chosen account, else the collecting safe's.
  Future<({Account? cash, Account? bank})> _cpResolvePaperCashAccounts(
    Safe? till,
    Account? counterOverride,
  ) async {
    final linked = counterOverride != null || till?.linkedAccountId == null
        ? null
        : await accountingDao.getAccountById(till!.linkedAccountId!);
    return (
      cash: counterOverride ?? linked ?? await _cpResolveAccount('cash'),
      bank: counterOverride ?? linked ?? await _cpResolveAccount('bank'),
    );
  }

  /// H8/H9: the one safe a collection (or an issued payment) moves, used by the
  /// JE and the movement alike. A chosen account names the safe that holds it
  /// (`null` when none does). Otherwise: a direct counter collection goes to
  /// the actor's own drawer, else a non-drawer cash safe of his branch; a
  /// deposited or issued cheque goes to its bank safe.
  Future<Safe?> _cpCollectionSafe(CommercialPaperData paper, String oldStatus,
      int? userId, Account? chosen) async {
    final bank = paper.direction != 'received' ||
        oldStatus == 'deposited' ||
        oldStatus == 'deposited_for_collection';
    final drawer = await userCashDrawer(userId);
    final mine = userId == null
        ? const <int>[]
        : await getUserAccessibleBranchIds(userId);
    final shift = userId == null ? null : await getCurrentOpenShift(userId);
    final branch = shift?.branchId ??
        paper.branchId ??
        (mine.length == 1 ? mine.first : null);
    bool allowed(Safe s) =>
        mine.isEmpty || s.branchId == null || mine.contains(s.branchId);
    // With no known branch, branch says nothing: the default safe decides, not
    // the shared central safe over a branch-linked default.
    int rank(Safe s) => (s.id == paper.safeId && bank ? 0 : 16) +
        (s.id == drawer?.id ? 0 : 8) +
        (branch == null || s.branchId == branch
            ? 0
            : (s.branchId == null ? 2 : 4)) +
        (s.isDefault ? 0 : 1);
    int byRank(Safe a, Safe b) {
      final diff = rank(a) - rank(b);
      return diff != 0 ? diff : a.id - b.id;
    }

    if (chosen != null) {
      final holders = <Safe>[];
      for (final s in await _cpActiveSafes()) {
        final account = s.linkedAccountId ??
            (await _cpGetAccountByCode(kSafeTypeAccountCode[s.safeType] ?? ''))
                ?.id;
        if (account == chosen.id) holders.add(s);
      }
      if (holders.isEmpty) {
        await guardTreasuryAccount(userId, chosen.id); // SAFE-1
        return null;
      }
      holders.sort(byRank);
      final safe = holders.firstWhere(allowed,
          orElse: () => throw CashDrawerException(
              tr('الحساب المختار يتبع فرعاً آخر'),
              code: 'safe_other_branch'));
      await cashMovementSafe(userId: userId, safeId: safe.id); // SAFE-1
      return safe;
    }
    if (bank) {
      final safe = await _cpResolveSafeForPaper(paper);
      return safe ?? (throw _cpNoSafe(true));
    }
    if (drawer != null) return drawer;
    final drawers = (await cashDrawerOwners()).keys.toSet();
    final tills = [
      for (final s in await _cpActiveSafes())
        if (s.safeType == 'cash' &&
            !drawers.contains(s.id) &&
            allowed(s) &&
            (branch == null || s.branchId == null || s.branchId == branch))
          s,
    ]..sort(byRank);
    if (tills.isNotEmpty) return tills.first;
    if (!(await _cpActiveSafes()).any((s) => s.safeType == 'cash')) {
      throw _cpNoSafe(false);
    }
    // ن11: الخزائن موجودة، ولا يُدخل البرنامج نقداً في درج غيره من عنده.
    throw CashDrawerException(
        tr('اختر خزنة التحصيل من «الحساب المقابل»: كل خزائن النقد هنا أدراج لمستخدمين آخرين أو لفروع أخرى. أو خصّص لك صندوقاً من «صناديق المستخدمين».'),
        code: 'cash_safe_choice_needed');
  }

  Future<List<Safe>> _cpActiveSafes() => (select(safes)
        ..where((s) => s.isActive.equals(true) & s.deletedAt.isNull())
        ..orderBy([(s) => OrderingTerm.asc(s.id)]))
      .get();

  Exception _cpNoSafe(bool bank) => Exception(bank
      ? 'لا يوجد صندوق بنكي مسجل. يرجى إضافة حساب بنكي في الخزن.'
      : 'لا يوجد صندوق نقدي مسجل. يرجى إضافة صندوق نقدي في الخزن.');

  /// Spec 136: the channel's safe when no collection choice applies — the bank
  /// named at deposit, else the default safe of the channel's type.
  Future<Safe?> _cpResolveSafeForPaper(CommercialPaperData paper,
      {bool bank = true}) async {
    if (bank && paper.safeId != null) {
      final explicit = await (select(safes)
            ..where((s) => s.id.equals(paper.safeId!))
            ..limit(1))
          .getSingleOrNull();
      if (explicit != null) return explicit;
    }
    return (select(safes)
          ..where((s) =>
              s.safeType.equals(bank ? 'bank' : 'cash') &
              s.isActive.equals(true))
          ..orderBy([
            (s) => OrderingTerm(
                expression: s.isDefault, mode: OrderingMode.desc),
            (s) => OrderingTerm.asc(s.id),
          ])
          ..limit(1))
        .getSingleOrNull();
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
