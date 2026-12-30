part of '../database.dart';

/// LOCK-1 — رمزُ الرفض ونصُّه حين لا صندوقَ مخصَّصاً لمن يفتح وردية.
const String kShiftDrawerMissingCode = 'cash_drawer_required';
const String kShiftDrawerMissingMessage =
    'لا يوجد صندوق مخصّص لك: اطلب من المدير تخصيصه من إدارة الصناديق ← صناديق المستخدمين';

/// Shift entry points: open / close with audit, paginated shifts report.
extension TreasuryShiftDao on AppDatabase {
  // ═══════════════════════════════════════════════════════════════════════
  // SHIFT OPERATIONS (#Phase4: Blind Audit)
  // ═══════════════════════════════════════════════════════════════════════

  /// Get currently open shift for a user
  Future<Shift?> getCurrentOpenShift(int userId) {
    return (select(shifts)
          ..where((s) => s.userId.equals(userId) & s.status.equals('open'))
          ..orderBy([(s) => OrderingTerm.desc(s.startTime)])
          ..limit(1))
        .getSingleOrNull();
  }

  /// Unsettled branch shifts, including interrupted M1 closes, newest first.
  /// Callers must enforce recovery permission and branch scope before selecting
  /// another owner's shift. Null [branchId] includes every branch.
  Future<List<Shift>> getOpenShiftsForBranch({int? branchId}) {
    final q = select(shifts)..where((s) => s.status.isIn(['open', 'closing', 'needs_reconciliation']));
    if (branchId != null) {
      q.where((s) => s.branchId.equals(branchId));
    }
    q.orderBy([(s) => OrderingTerm.desc(s.startTime)]);
    return q.get();
  }

  /// LOCK-1 (قرار المالك 27-12): لا تُفتح وردية لمستخدم بلا صندوق مخصَّص، إلا
  /// من له `treasury_manage` (ومنه مدير النظام). ترمي [CashDrawerException].
  Future<void> requireShiftDrawer(int userId) async {
    if (await userCashDrawer(userId) != null ||
        await userHasPermission(userId, PermissionCodes.treasuryManage)) {
      return;
    }
    throw const CashDrawerException(kShiftDrawerMissingMessage,
        code: kShiftDrawerMissingCode);
  }

  /// Open a new shift
  /// GAP-VALIDATION: Validates required GL accounts are mapped before opening.
  ///
  /// Spec 008 / FR-003: [branchId] records the operating branch. For
  /// multi-branch users this is the branch selected via BranchScope; for
  /// single-branch users it's their only branch. Pass null for full-access
  /// users (mirror admin / system admin) — the close path uses the legacy
  /// fallback when branchId is null.
  Future<int> openShift(
    int userId,
    double openingBalance, {
    int? branchId,
    // Constitution R9: optional caller-minted globalId. The server-side
    // postOpenShift threads the client's globalId here so a subsequent
    // close-shift can resolve by globalId without needing the outbox-only
    // local→server id mapping. Falls back to a fresh UUID when null
    // (preserves legacy behaviour for direct DAO callers).
    String? globalId,

    /// إعادةُ بناء وردية فُتحت فعلاً على جهاز ووصل إقفالُها قبل فتحها: تستمر
    /// وتُقفل ولو بلا صندوق مخصَّص. لا يُمرَّر من أي مسار فتح.
    bool recovering = false,
  }) async {
    if (!recovering) await requireShiftDrawer(userId);
    await ensureCentralSafe();
    // Validate the three mandatory accounts: cash, cash_shortage, cash_surplus
    const requiredPurposes = ['cash', 'cash_shortage', 'cash_surplus'];
    for (final purpose in requiredPurposes) {
      final defaultCode = AccountingDao.accountPurposes[purpose];
      if (defaultCode == null) continue;
      final mapped = await getMappedAccountCode(purpose, defaultCode);
      final acc = await getAccountByCode(mapped);
      if (acc == null) {
        throw Exception(accountSetupMessage(
          'حساب "$purpose" غير مُعيَّن في الربط المحاسبي.\n'
          'يرجى الذهاب إلى الإعدادات → ربط الحسابات وتعيين الحساب المناسب قبل فتح الوردية.',
        ));
      }
    }
    // Feature 009 / T012h (FR-035): bind the shift to the running POS
    // terminal (resolved by PosTerminalRegistrationService from the
    // device's UUIDv7 in secure storage). NULL is intentional and
    // graceful — Constitution I (Behavior Preservation):
    //   • Standalone mode: registration service skips server lookup;
    //     no terminal id available → shift stays unbound to any terminal.
    //   • Client/mirror mode, terminal not yet registered: shift opens
    //     with null pos_terminal_id; the per-terminal stock-shortage
    //     policy tier is skipped at sale time and the per-branch /
    //     global tier still applies. Once the admin registers the
    //     terminal, subsequent shifts pick up the new id.
    //   • Existing shifts opened pre-v146 keep null pos_terminal_id.
    // Cluster 034 / Issue 1 fix — the cached terminal id can be a server
    // id that hasn't yet been mirrored into the local `pos_terminals`
    // table (or a stale value from a previous install). Inserting it
    // raw causes `FOREIGN KEY constraint failed (787)` on the shift
    // row, which the operator sees as "تعذر فتح الوردية افتحها يدوياً".
    // Verify the row exists before stamping it; fall back to null
    // (column is nullable) so the per-terminal policy tier is skipped
    // until the terminal is properly registered + synced.
    final cachedTerminalId = PosTerminalRegistrationService.instance
        .getCurrentTerminalId();
    int? posTerminalId;
    if (cachedTerminalId != null) {
      final terminalRow =
          await (select(posTerminals)
                ..where((t) => t.id.equals(cachedTerminalId))
                ..limit(1))
              .getSingleOrNull();
      if (terminalRow != null) {
        posTerminalId = cachedTerminalId;
      } else {
        debugPrint(
          '[openShift] cached terminal id=$cachedTerminalId not found in '
          'local pos_terminals — opening shift with null pos_terminal_id',
        );
      }
    }
    final effectiveGlobalId = (globalId != null && globalId.isNotEmpty)
        ? globalId
        : UuidV7.generate();
    final shiftId = await into(shifts).insert(
      ShiftsCompanion.insert(
        userId: userId,
        startTime: DateTime.now(),
        openingBalance: Value(openingBalance),
        status: 'open',
        // UUID-First Phase 1 Slice 3: auto-mint so shift rows carry stable
        // identity for server sync (client-open → server-close flows).
        // R9: when the caller passed a globalId (e.g. server postOpenShift
        // forwarding the client's value) reuse it for end-to-end identity.
        globalId: Value(effectiveGlobalId),
        branchId: Value(branchId),
        posTerminalId: Value(posTerminalId),
      ),
    );
    // DEFECT-005 — سجلُّ النشاط من طبقة الخدمة (كلُّ المداخل: الواجهة، API
    // الخادم، الهاتف) مرّةً واحدة، باسم صاحب الوردية.
    await _logShiftActivity(
      userId: userId,
      shiftId: shiftId,
      action: 'shift_open',
      description:
          'فتح وردية #$shiftId — رصيد افتتاحي ${openingBalance.toStringAsFixed(2)}'
          '${branchId == null ? '' : ' — فرع #$branchId'}',
      newValue: openingBalance.toString(),
      amount: openingBalance,
      branchId: branchId,
    );
    return shiftId;
  }

  /// يكتب سطرَ نشاطِ وردية؛ لا يُفشل الفتحَ/الإغلاقَ أبداً (تدقيقٌ لا شرطٌ مالي).
  Future<void> _logShiftActivity({
    required int userId,
    required int shiftId,
    required String action,
    required String description,
    String? oldValue,
    String? newValue,
    double? amount,
    int? branchId,
  }) async {
    await runNonFatal(this, 'shift activity $action #$shiftId', () async {
      final user = await (select(users)..where((u) => u.id.equals(userId)))
          .getSingleOrNull();
      await logActivity(
        userId: userId,
        userName: user?.displayName ?? user?.username ?? '#$userId',
        action: action,
        entityType: 'shift',
        entityId: shiftId,
        description: description,
        oldValue: oldValue,
        newValue: newValue,
        amount: amount,
        branchId: branchId,
      );
    });
  }

  /// Close shift with blind audit (variance calculation). ATOMIC (R5):
  ///   Step 1: _settleShift — calculate expected vs actual cash, record variance
  ///   Step 2: variance drawer movement + _postVarianceJournalEntry (shortage/surplus)
  ///   Step 3: _closeShiftSafes — zero out all involved safes, lock, mark closed
  /// all in ONE transaction: any failure (an unpostable variance entry throws
  /// [AccountingPostFailedException]) leaves the shift open and nothing written.
  Future<ShiftCloseResult> closeShiftWithAudit(
    int shiftId,
    double actualCash, {
    String? notes,
    String closingMethod = 'normal',

    /// v151 — JSON of the figures the closing report is being printed from.
    /// Stored verbatim so the report can be reproduced exactly later; the
    /// `actual*` amounts in it are cashier input and are not recomputable.
    String? closingSnapshot,
    String Function(double expectedCash, double variance, DateTime endTime)?
    closingSnapshotBuilder,
    Future<void> Function(String phase)? onPhase,

    /// GAP-24: Optional callback invoked when the variance JE fails to post.
    /// Receives the variance amount so the UI can show a warning dialog.
    /// The close is REFUSED (rolled back, shift stays open) and the call throws.
    void Function(double variance)? onVarianceJeFailed,

    /// اسم من أغلق ومن اعتمد الفرق — يدخل وصف قيد التسوية.
    String? settlementAttribution,

    /// Defect 376: ONLY the manager's force close may settle a negative
    /// expected cash (see [ShiftExpectedNegativeException]). Deliberately a
    /// separate flag, never derived from the caller-supplied [closingMethod].
    bool allowNegativeExpected = false,
  }) async {
    final shift = await (select(
      shifts,
    )..where((s) => s.id.equals(shiftId))).getSingleOrNull();
    if (shift == null) throw Exception('Shift not found');
    await ensureM1PosShiftOperationsSchema();
    if (shift.status == 'closed') {
      await releaseM1ShiftClaim(shift.globalId);
      return const ShiftCloseResult();
    }

    final endTime = DateTime.now();

    // R5 / DEFECT-019 — fail-closed atomicity. The settlement, the drawer's
    // variance movement, the variance journal entry, the safe closing, the
    // fiscal lock and the `closed` status are ONE transaction: if the entry
    // cannot be posted the close fails CLEARLY and NOTHING of it stays (the
    // shift is still open, no variance row, no movement). Before, each step was
    // its own transaction, the drawer movement's failure was swallowed and a
    // failed close was patched by re-opening the shift.
    //
    // Nesting is safe: `transaction()` inside `transaction()` is a SAVEPOINT on
    // the same connection (test/qa_e2e/tx_semantics_test.dart); SQLite error 517
    // only happens between two connections. The journal-entry push to the
    // server (client mode) waits for COMMIT through [PostCommitQueue].
    double? failedVariance;
    var closeResult = const ShiftCloseResult();
    final _ShiftSettlementResult settlementResult;
    try {
      settlementResult = await PostCommitQueue.run(() => transaction(() async {
        // Step 1: settlement — expected vs actual cash, record the variance.
        await onPhase?.call('settlement');
        final settled = await _settleShift(
          shift: shift,
          actualCash: actualCash,
          endTime: endTime,
          notes: notes,
          closingMethod: closingMethod,
          allowNegativeExpected: allowNegativeExpected,
          closingSnapshot: closingSnapshot,
          closingSnapshotBuilder: closingSnapshotBuilder,
        );

        // Step 2: variance — drawer movement (H2: the drawer's side before the
        // ledger's) then the journal entry. Both propagate.
        // م-ح-54: فرقٌ بوحدةٍ صغرى فأكثر يُرحَّل (كان يُهمل ما دون 0.01 =
        // حتى 10 فلوس بالدينار فيبقى بين الصندوق والأستاذ).
        if (FinancialUtils.hasMinorUnitDifference(settled.variance)) {
          await onPhase?.call('variance_safe');
          if (settled.drawerSafeId != null) {
            await _postVarianceSafeTransaction(
              shiftId: shiftId,
              safeId: settled.drawerSafeId!,
              variance: settled.variance,
              endTime: endTime,
              userId: shift.userId,
            );
          }
          await onPhase?.call('variance_je');
          try {
            await _postVarianceJournalEntry(
              shiftId: shiftId,
              variance: settled.variance,
              endTime: endTime,
              // الدرجُ الذي كتبت عليه التسويةُ حركتَها — لا مفتاحُ إعدادات.
              drawerSafeId: settled.drawerSafeId,
              attribution: settlementAttribution,
            );
          } catch (e, st) {
            failedVariance = settled.variance;
            Error.throwWithStackTrace(
              AccountingPostFailedException('shift_close', e),
              st,
            );
          }
        }

        // Step 3: safe closing, fiscal lock, status.
        await onPhase?.call('safes');
        await ensureCentralSafe();
        closeResult = await _closeShiftSafes(
          shift: shift,
          transactions: settled.transactions,
          shiftId: shiftId,
          endTime: endTime,
        );

        await onPhase?.call('fiscal_lock');
        // Fiscal Lock: lock all invoices created during this shift.
        await (update(salesInvoices)..where(
              (i) =>
                  i.userId.equals(shift.userId) &
                  i.createdAt.isBetween(
                    Variable(shift.startTime),
                    Variable(endTime),
                  ),
            ))
            .write(const SalesInvoicesCompanion(isLocked: Value(true)));

        await onPhase?.call('finalize');
        await (update(shifts)..where((s) => s.id.equals(shiftId))).write(
          const ShiftsCompanion(status: Value('closed')),
        );
        await releaseM1ShiftClaim(shift.globalId);
        return settled;
      }));
    } catch (e, st) {
      debugPrint('[ShiftClose] close of shift #$shiftId rolled back: $e\n$st');
      final variance = failedVariance;
      if (variance != null) {
        // Rolled back already: record WHY (outside the transaction) so the
        // audit trail shows the refused close, and tell the UI.
        unawaited(
          DiagnosticLogger.log(
            'SHIFT-VARIANCE-FAIL',
            'shift=$shiftId variance=${variance.toStringAsFixed(2)} '
                'isClientMode=${SyncInterceptor.isClientMode} err=$e',
          ),
        );
        try {
          await logActivity(
            userId: shift.userId,
            userName: 'System',
            action: 'accounting_warning',
            entityType: 'shift',
            entityId: shiftId,
            description:
                '[P1] رُفض إقفال الوردية #$shiftId لتعذّر قيد الفرق '
                '(فرق=${variance.toStringAsFixed(2)}): $e',
            amount: variance.abs(),
          );
        } catch (error, stack) {
          await DiagnosticLogger.logError(
            'SHIFT-VARIANCE-FAIL',
            'shift-close audit log failed',
            error,
            stack,
          );
        }
        onVarianceJeFailed?.call(variance);
      }
      rethrow;
    }

    // DEFECT-005 — إغلاقٌ مسجَّلٌ من الخدمة (كان في واجهة الإغلاق وحدَها).
    // المتوقَّع = الفعليّ − الفرق (نفسُ تعريف التسوية).
    final expectedCash = actualCash - settlementResult.variance;
    await _logShiftActivity(
      userId: shift.userId,
      shiftId: shiftId,
      action: 'shift_close',
      description:
          'إغلاق وردية #$shiftId — متوقَّع ${expectedCash.toStringAsFixed(2)}'
          ' / فعليّ ${actualCash.toStringAsFixed(2)}'
          ' / فرق ${settlementResult.variance.toStringAsFixed(2)}',
      oldValue: expectedCash.toString(),
      newValue: actualCash.toString(),
      amount: settlementResult.variance,
      branchId: shift.branchId,
    );
    await _runFinancialIntegrityChecks(trigger: 'shift-close');
    return closeResult;
  }

  /// Get shift report data paginated
  Future<List<ShiftReportDto>> getShiftsReportPaginated({
    int limit = 50,
    int offset = 0,
    DateTime? startDate,
    DateTime? endDate,
    int? userId,
    Set<int>? allowedBranchIds,
    // فلترُ الفرع الذي يختاره المستخدم — **غيرُ** `allowedBranchIds` أعلاه.
    // ذاك حصرُ صلاحيةٍ آمر، وهذا اختيارُ عرضٍ. وكلاهما لا بدّ أن يصل SQL
    // قبل `limit`، وإلا امتلأت النافذةُ بصفوفٍ ستُرمى بعد الجلب فيظهر
    // الجدولُ فارغاً بينما للفرع صفوفٌ فعلاً.
    int? branchId,
    Set<int>? regionBranchIds,
  }) async {
    final query = select(
      shifts,
    ).join([innerJoin(users, users.id.equalsExp(shifts.userId))]);

    if (startDate != null && endDate != null) {
      query.where(shifts.startTime.isBetweenValues(startDate, endDate));
    }
    if (userId != null) {
      query.where(shifts.userId.equals(userId));
    }

    // مساواةٌ صارمة — نفسُ ما كانت تفعله الشاشةُ بعد الجلب، منقولاً كما هو
    // إلى SQL. (الشفتُ بلا فرعٍ لا يدخل اختيارَ فرعٍ بعينه.)
    if (branchId != null) {
      query.where(shifts.branchId.equals(branchId));
    } else if (regionBranchIds != null && regionBranchIds.isNotEmpty) {
      query.where(shifts.branchId.isIn(regionBranchIds));
    }

    // Spec 151 Track-3: authoritative branch-scope cap. The shifts report
    // filtered by branch on the UI only — AFTER fetching just the first
    // `limit` rows across ALL branches, so a restricted user could see at most
    // 100 recent cross-branch shifts then filter (a correctness bug on top of
    // the leak). Capping in SQL scopes the paginated page itself, fixing both.
    // Contract: null = full access, {} = fail-closed, {ids} = those branches
    // OR NULL-branch (legacy/shared) rows stay visible.
    if (allowedBranchIds != null) {
      if (allowedBranchIds.isEmpty) {
        query.where(shifts.branchId.isIn(const <int>[]));
      } else {
        query.where(
          shifts.branchId.isIn(allowedBranchIds) | shifts.branchId.isNull(),
        );
      }
    }

    query.orderBy([OrderingTerm.desc(shifts.startTime)]);
    query.limit(limit, offset: offset);

    final result = await query.get();

    return result.map((row) {
      final s = row.readTable(shifts);
      final u = row.readTable(users);
      return ShiftReportDto(
        id: s.id,
        startTime: s.startTime,
        endTime: s.endTime,
        userName: u.displayName.isEmpty ? u.username : u.displayName,
        openingBalance: s.openingBalance,
        expectedCash: s.expectedCash,
        actualCash: s.actualCash,
        variance: s.variance,
        status: s.status,
        notes: s.notes,
        branchId: s.branchId,
        userId: s.userId,
        closingSnapshot: s.closingSnapshot,
      );
    }).toList();
  }
}
