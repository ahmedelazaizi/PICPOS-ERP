import '../../core/errors/app_exceptions.dart';
import '../../domain/models/document_record.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'base_repository.dart';
import 'treasury_open_invoice_reads.dart';
import '../../services/accounting_service.dart';
import '../database/sync_interceptor.dart';
import '../../services/client_write_interceptor.dart';
import '../providers/providers.dart';
import 'package:flutter/foundation.dart';
import '../../core/utils/uuid_v7.dart';
import '../../services/cheque_receipt_jes.dart';
import '../../services/sale_receiving_safe_accounts.dart';
import '../../core/permissions/permission_codes.dart';
import '../../services/permission_enforcer.dart';
import '../../services/shift_drawer_service.dart';

class TreasuryRepositoryImpl extends BaseRepository<Safe> with OpenInvoiceReads implements ITreasuryRepository {
  final Ref _ref;
  TreasuryRepositoryImpl(super.db, this._ref);

  AccountingService get _accountingService => _ref.read(accountingServiceProvider);

  Future<void> _requireManualVoucherPermission({
    required bool receipt,
    required bool manualEntry,
    required int? userId,
  }) async {
    if (!manualEntry) return;
    await PermissionEnforcer(db.userHasPermission).requireCriticalOp(
      userId: userId,
      code: receipt
          ? PermissionCodes.treasuryReceiptsCreate
          : PermissionCodes.treasuryPaymentsCreate,
      arabicReason: receipt
          ? 'لا تملك صلاحية إنشاء سند قبض'
          : 'لا تملك صلاحية إنشاء سند صرف',
    );
  }

  @override
  Future<String?> getVoucherNumberById(int id) async =>
      (await db.getSafeTransactionById(id))?.voucherNumber;

  @override
  Stream<List<SafeData>> watchSafes() {
    return db.watchAllSafes().map((list) => list.map(_safeRowToData).toList());
  }

  @override
  Stream<List<SafeData>> watchSafesForBranches(Set<int>? branchIds) {
    return db
        .watchSafesForBranches(branchIds)
        .asyncMap(_forCurrentUser)
        .map((list) => list.map(_safeRowToData).toList());
  }

  /// SAFE-1: صندوقُ المستخدم أوّلاً (فهو افتراضُ السندات)، والملتزمُ به لا تُعرض
  /// له صناديقُ نقدٍ غيرُه. ومن لا صندوقَ له: القائمةُ كما كانت.
  Future<List<Safe>> _forCurrentUser(List<Safe> list) async {
    final userId = SyncInterceptor.currentUserId;
    final own = await db.userCashDrawer(userId);
    if (own == null) return list;
    final bound = await db.boundCashDrawer(userId) != null;
    return [
      ...list.where((s) => s.id == own.id),
      ...list.where(
          (s) => s.id != own.id && (!bound || s.safeType != 'cash')),
    ];
  }

  @override
  Stream<List<VoucherRecord>> watchVoucherRecords({
    required VoucherDirection direction,
    DateTime? from,
    DateTime? to,
    Set<int>? branchIds,
    String? search,
  }) =>
      db.watchVoucherRecords(
        direction: direction,
        from: from,
        to: to,
        branchIds: branchIds,
        search: search,
      );

  SafeData _safeRowToData(Safe s) => SafeData(
        id: s.id,
        name: s.name,
        safeType: s.safeType,
        balance: s.balance,
        isDefault: s.isDefault,
        isActive: s.isActive,
        bankName: s.bankName,
        accountNumber: s.accountNumber,
        costCenterId: s.costCenterId,
        branchId: s.branchId,
        linkedAccountId: s.linkedAccountId,
      );

  @override
  Future<SafeData?> getSafeById(int id) async {
    final s = await (db.select(db.safes)..where((s) => s.id.equals(id))).getSingleOrNull();
    if (s == null) return null;
    return SafeData(
      id: s.id,
      name: s.name,
      safeType: s.safeType,
      balance: s.balance,
      isDefault: s.isDefault,
      isActive: s.isActive,
      bankName: s.bankName,
      accountNumber: s.accountNumber,
      costCenterId: s.costCenterId,
      branchId: s.branchId,
      linkedAccountId: s.linkedAccountId,
    );
  }

  @override
  Future<SafeData?> getDefaultSafeByType(String type) async {
    // P5 (Issue #5): `.limit(1)` defensive guard. If a sync bug ever produces
    // duplicate default-cash rows, the previous code threw "Bad state: Too
    // many elements" from `.getSingleOrNull()` and crashed the expense
    // dialog. The root cause is fixed in safe_sync_strategy, but this guard
    // keeps the POS working even if stale duplicates linger from before the
    // fix landed.
    final s = await (db.select(db.safes)
      ..where((s) => s.safeType.equals(type))
      ..where((s) => s.isDefault.equals(true))
      ..orderBy([(s) => OrderingTerm.asc(s.id)])
      ..limit(1))
      .getSingleOrNull();
    if (s == null) return null;
    return SafeData(
      id: s.id,
      name: s.name,
      safeType: s.safeType,
      balance: s.balance,
      isDefault: s.isDefault,
      isActive: s.isActive,
      bankName: s.bankName,
      accountNumber: s.accountNumber,
      costCenterId: s.costCenterId,
      branchId: s.branchId,
      linkedAccountId: s.linkedAccountId,
    );
  }

  @override
  Future<void> updateSafeBalance(int safeId, double newBalance) {
    return (db.update(db.safes)..where((s) => s.id.equals(safeId))).write(
      SafesCompanion(balance: Value(newBalance)),
    );
  }

  @override
  Future<double> getTotalCashBalance() => db.getTotalCashBalance();

  @override
  Future<int> createReceiptVoucher({
    required double amount,
    required String category,
    double discount = 0,
    String? description,
    int? partyId,
    int? safeId,
    int? userId,
    int? costCenterId,
    bool manualEntry = false,
    int? linkedAccountId, // GAP-03: Custom GL account from COA
    // Check metadata
    String? paperNumber,
    String? paperType,
    DateTime? paperIssueDate,
    DateTime? paperDueDate,
    String? paperBankName,
    // Issue 12: caller-supplied UUID so the local row and the server's
    // copy share identity. Pull-sync dedupes by globalId — without this
    // the same logical voucher ended up as two rows on the originating
    // device after a sync round-trip.
    String? globalId,
    // Spec 135 BUG-C — operator's working branch for JE attribution
    int? operatingBranchId, // voucher method
    int? currencyId,
    double? paymentRate,
    double? foreignAmount,
  }) async {
    await _accountingService.ensureOpenFiscalPeriod(DateTime.now());

    await _requireManualVoucherPermission(
      receipt: true,
      manualEntry: manualEntry,
      userId: userId,
    );
    return db.transaction(() async {
      // Spec 133 — mirror createPaymentVoucher (lines below). For cheque
      // receipts, the commercial-papers autopost owns the customer-credit
      // JE and the parties.balance adjustment. The DAO's cash-leg JE and
      // safe-transaction row are skipped to prevent the double-credit bug
      // that was observable on build 3.1.0+202. The discount portion
      // (settlement discount + delivery-company commission, both folded
      // into `discount` by the dialog) is posted separately by the
      // discount-only JE helper below — without that, a cheque receipt
      // with a discount would silently drop the discount-side accounting.
      final isCheckPayment = paperType == 'cheque' || paperType == 'check';

      final own = isCheckPayment ? null : await db.userCashDrawer(userId);
      int targetSafeId = safeId ?? own?.id ?? 1;
      if (!isCheckPayment && safeId == null && own == null) {
        final defaultSafe = await (db.select(db.safes)..where((s) => s.isDefault.equals(true))).getSingleOrNull();
        if (defaultSafe != null) targetSafeId = defaultSafe.id;
      }

      // ح‑١ (مواصفة 2026-08-18 §٣‑٩): حركةُ نقدٍ على درجٍ تستلزم ورديّة.
      if (!isCheckPayment && !await db.drawerMovementAllowed(targetSafeId)) {
        throw ShiftRequiredException(cashAmount: amount);
      }

      final transactionId = await db.createReceiptVoucher(
        amount: amount,
        category: category,
        discount: discount,
        description: description,
        partyId: partyId,
        safeId: isCheckPayment ? null : targetSafeId,
        userId: userId,
        costCenterId: costCenterId,
        linkedAccountId: linkedAccountId,
        globalId: globalId,
        skipJournalEntry: isCheckPayment,
        skipSafeTransaction: isCheckPayment,
        // سندُ الشيك — مستندٌ بلا أثرٍ ماليّ، وهو ما يصله زرُّ «عرض السند»
        // في «إدارة الشيكات». يُطلَب للشيك وحدَه، فالنقديُّ له صفُّه أصلاً.
        chequeVoucherSafeId: isCheckPayment ? targetSafeId : null,
        operatingBranchId: operatingBranchId, // Spec 135 BUG-C
        currencyId: currencyId,
        paymentRate: paymentRate,
        foreignAmount: foreignAmount,
      );

      // Spec 133 (FR-010) — when a cheque receipt also carries a
      // settlement discount or delivery-company commission, post the
      // discount portion as its own JE (Dr: Discount Allowed / Cr:
      // Customer Sub-Account). The cash-leg JE that normally carries
      // the discount line is skipped above for cheques, so without
      // this the discount would silently disappear from the customer's
      // balance. The commercial-papers `pending` autopost (separate
      // write, separate transaction) credits the customer for the
      // cheque net amount. Net effect on the customer after both
      // writes: -(amount + discount), same as a cash receipt produces.
      //
      // Note on commission: the dialog folds delivery-company commission
      // into `discount` before calling the repo (see
      // receipt_voucher_dialog.dart::_saveVoucher line ~967), so this
      // single `discount > 0` gate covers both cases.
      if (isCheckPayment && discount > 0 && partyId != null) {
        await ChequeReceiptJEs.postDiscountAllowedJournalEntry(
          db: db,
          partyId: partyId,
          discountAmount: discount,
          costCenterId: costCenterId,
        );
      }

      // Spec 029 corrective patch — Bug A: do NOT auto-create a
      // commercial paper here. Receipt and payment voucher dialogs do
      // their own per-cheque create loop (one CommercialPaper per
      // physical check number, with the correctly-split amount). When
      // BOTH paths ran, every cheque ended up duplicated:
      //   - this repo created 1 paper using `paperNumber=allCheckNumbers`
      //     (e.g. "1, 2, 3" as a single string) — malformed.
      //   - the dialog auto-forward then created N more papers (one
      //     per real check number) — correct shape.
      // Net: N+1 rows per N cheques, plus one row whose paperNumber is
      // a comma-separated list. Removing the embedded create makes
      // the dialog auto-forward the canonical path. The legacy
      // `paperNumber`/`paperType`/`paperBankName`/`paperIssueDate`/
      // `paperDueDate` parameters are kept on the API for source
      // compatibility but no longer trigger paper creation here; the
      // dialog continues to use them only for the voucher description.
      // Symmetric with `createPaymentVoucher` (line 219-222) which
      // already documented this contract.

      return transactionId;
    });
  }

  @override
  Future<int> createPaymentVoucher({
    required double amount,
    required String category,
    double discount = 0,
    String? description,
    int? partyId,
    int? safeId,
    int? userId,
    int? costCenterId,
    bool manualEntry = false,
    String? globalId,
    // Check metadata
    String? paperNumber,
    String? paperType,
    DateTime? paperIssueDate,
    DateTime? paperDueDate,
    String? paperBankName,
    // Spec 135 BUG-C — operator's working branch for JE attribution
    int? operatingBranchId, // voucher method
    int? currencyId,
    double? paymentRate,
    double? foreignAmount,
    int? linkedAccountId,
    String? reason,
  }) async {
    await _accountingService.ensureOpenFiscalPeriod(DateTime.now());

    await _requireManualVoucherPermission(
      receipt: false,
      manualEntry: manualEntry,
      userId: userId,
    );
    return db.transaction(() async {
      final isCheckPayment = paperType == 'cheque' || paperType == 'check';

      // For non-check payments, resolve the target safe
      int? resolvedSafeId;
      if (!isCheckPayment) {
        resolvedSafeId = safeId ?? (await db.userCashDrawer(userId))?.id;
        if (resolvedSafeId == null) {
          final defaultSafe = await (db.select(db.safes)..where((s) => s.isDefault.equals(true))).getSingleOrNull();
          if (defaultSafe != null) resolvedSafeId = defaultSafe.id;
        }
      }

      // ح‑١ — نفسُ حارسِ سند القبض، على جهة الصرف (§٣‑٩).
      if (!isCheckPayment && !await db.drawerMovementAllowed(resolvedSafeId)) {
        throw ShiftRequiredException(cashAmount: amount);
      }

      final transactionId = await db.createPaymentVoucher(
        amount: amount,
        category: category,
        discount: discount,
        description: description,
        partyId: partyId,
        safeId: resolvedSafeId,
        userId: userId,
        costCenterId: costCenterId,
        globalId: globalId,
        // For check payments the commercial papers system (called from the UI
        // per-check loop) creates the correct Dr: Payables / Cr: Notes Payable
        // entry. Skip the cash JE here to avoid a duplicate.
        skipJournalEntry: isCheckPayment,
        // For check payments, no physical cash leaves the safe — skip entirely.
        skipSafeTransaction: isCheckPayment,
        // سندُ الشيك — نظيرُ ما في [createReceiptVoucher].
        chequeVoucherSafeId: isCheckPayment ? resolvedSafeId : null,
        linkedAccountId: linkedAccountId,
        operatingBranchId: operatingBranchId, // Spec 135 BUG-C
        currencyId: currencyId,
        paymentRate: paymentRate,
        foreignAmount: foreignAmount,
        reason: reason,
      );

      // Commercial paper creation is intentionally NOT done here.
      // The calling UI creates one CommercialPaper per check number (with the
      // correct split amounts).  Creating another one here would duplicate both
      // the papers and their auto-posted journal entries.

      return transactionId;
    });
  }

  @override
  Future<int> createAccountTransferVoucher({
    required bool isReceipt,
    required double amount,
    required int treasuryAccountId,
    required String category,
    double discount = 0,
    int? beneficiaryAccountId,
    int? partyId,
    String? description,
    int? userId,
    int? costCenterId,
    int? documentSafeId,
    String? globalId,
    int? operatingBranchId,
    int? currencyId,
    double? paymentRate,
    double? foreignAmount,
  }) async {
    await _accountingService.ensureOpenFiscalPeriod(DateTime.now());
    // نفسُ صلاحيّة السند اليدويّ — التحويلُ سندٌ يدويٌّ دائماً.
    await _requireManualVoucherPermission(
      receipt: isReceipt,
      manualEntry: true,
      userId: userId,
    );
    // ⚠️ لا حارسَ ورديّة: لا نقدَ يتحرّك على درج.
    return db.createAccountTransferVoucher(
      isReceipt: isReceipt,
      amount: amount,
      treasuryAccountId: treasuryAccountId,
      category: category,
      discount: discount,
      beneficiaryAccountId: beneficiaryAccountId,
      partyId: partyId,
      description: description,
      userId: userId,
      costCenterId: costCenterId,
      documentSafeId: documentSafeId,
      globalId: globalId,
      operatingBranchId: operatingBranchId,
      currencyId: currencyId,
      paymentRate: paymentRate,
      foreignAmount: foreignAmount,
    );
  }

  @override
  Future<void> closeSafe(
    int safeId, {
    double? cashAmount,
    double? bankAmount,
    String? notes,
  }) async {
    final s = await (db.select(db.safes)..where((s) => s.id.equals(safeId))).getSingleOrNull();
    if (s == null) throw Exception('Safe not found');
    final amountToClose = s.balance;
    if (amountToClose <= 0) return;

    // Spec 135 — mint ONE close-event gid here (this repo is the caller of
    // both the local DAO and the server submit) and thread the SAME value
    // into both, so the client-posted and server-posted closing JE converge
    // on one deterministic globalId (dedup on next pull) instead of each side
    // minting a random divergent id → a duplicate closing JE on the client.
    // R9: caller mints, threads identically into local insert + server submit.
    final closeEventGid = UuidV7.generate();

    // Use DAO to handle the complete local transaction and JE logic
    await db.closeSafe(
      safeId,
      cashAmount: cashAmount,
      bankAmount: bankAmount,
      notes: notes,
      closeEventGid: closeEventGid,
    );

    // H-10 FIX: Route through dedicated closeSafe endpoint (not generic safeTransaction)
    try {
      await ClientWriteInterceptor.closeSafe(
        safeId,
        cashAmount: cashAmount,
        bankAmount: bankAmount,
        notes: notes,
        closeEventGid: closeEventGid,
      );
    } catch (e) {
      debugPrint('[TreasuryRepo] Failed to sync closing to server: $e');
    }
  }

  @override
  Stream<List<TransactionData>> watchRecentTransactions({int limit = 50}) {
    return db.watchRecentTransactions().map((list) => list.map((t) => TransactionData(
      id: t.id,
      voucherNumber: t.voucherNumber,
      safeId: t.safeId,
      safeName: '', // Need to join with safes or get from context
      transactionType: t.transactionType,
      category: t.category,
      amount: t.amount,
      discount: t.discount,
      balanceAfter: t.balanceAfter,
      partyId: t.partyId,
      partyName: null,
      description: t.description,
      createdAt: t.createdAt,
    )).toList());
  }

  /// Branch-scoped records; mapping mirrors [watchRecentTransactions].
  @override
  Stream<List<TransactionData>> watchRecentTransactionsForBranches(
    Set<int>? branchIds,
  ) {
    return db
        .watchRecentTransactionsForBranches(branchIds)
        .map((list) => list
            .map((t) => TransactionData(
                  id: t.id,
                  voucherNumber: t.voucherNumber,
                  safeId: t.safeId,
                  safeName: '',
                  transactionType: t.transactionType,
                  category: t.category,
                  amount: t.amount,
                  discount: t.discount,
                  balanceAfter: t.balanceAfter,
                  partyId: t.partyId,
                  partyName: null,
                  description: t.description,
                  createdAt: t.createdAt,
                ))
            .toList());
  }

  @override
  Future<List<TransactionData>> getTransactionsByDateRange(DateTime from, DateTime to, {int? userId}) async {
    final list = await db.getTransactionsByDateRange(from, to, userId: userId);
    return list.map((t) => TransactionData(
      id: t.id,
      voucherNumber: t.voucherNumber,
      safeId: t.safeId,
      safeName: '',
      transactionType: t.transactionType,
      category: t.category ?? '',
      amount: t.amount,
      discount: t.discount,
      balanceAfter: t.balanceAfter,
      partyId: t.partyId,
      partyName: null,
      description: t.description,
      userId: t.userId,
      userName: t.userName,
      createdAt: t.createdAt,
    )).toList();
  }

  @override
  Future<Map<String, double>> getTransactionsByCategory({
    required String type,
    DateTime? from,
    DateTime? to,
  }) async {
    final stats = await db.getTreasurySummary(fromDate: from, toDate: to);
    return {
      'total': type == 'receipt' ? stats.totalReceipts : stats.totalPayments,
    };
  }

  @override
  Future<TreasurySummaryData> getTreasurySummary({DateTime? fromDate, DateTime? toDate}) async {
    final s = await db.getTreasurySummary(fromDate: fromDate, toDate: toDate);
    final currentBalance = await db.getTotalCashBalance();
    return TreasurySummaryData(
      totalReceipts: s.totalReceipts,
      totalPayments: s.totalPayments,
      netBalance: s.netBalance,
      currentBalance: currentBalance,
    );
  }

  @override
  Stream<List<Safe>> watchAll() => db.watchAllSafes();

  @override
  Future<Safe?> getById(int id) {
    return (db.select(db.safes)..where((s) => s.id.equals(id))).getSingleOrNull();
  }

  @override
  Future<int> createSafeTransaction({
    required String voucherNumber,
    required int safeId,
    required String transactionType,
    required String category,
    required double amount,
    required double balanceAfter,
    String? referenceType,
    int? referenceId,
    String? description,
    int? userId,
  }) async {
    // SAFE-1: إلغاءُ مرتجعٍ مثلاً يعيد النقدَ إلى صندوقه الأصلي.
    await db.cashMovementSafe(userId: userId, safeId: safeId);
    // Spec 007 / FR-011 / T019.A: mint the safe-transaction globalId here so
    // the local insert and the post-commit submitSafeTransaction call share
    // the same UUID. Without this, the server minted its own globalId, and
    // the next DeltaPull inserted the server row as a *second* local
    // safe_transactions row — silently doubling the safe balance impact on
    // mirror devices. Same defect class as the manual JE bug fixed in T013.
    final txnGlobalId = UuidV7.generate();
    final companion = SafeTransactionsCompanion.insert(
      voucherNumber: voucherNumber,
      safeId: safeId,
      transactionType: transactionType,
      category: category,
      amount: amount,
      balanceAfter: balanceAfter,
      referenceType: Value(referenceType),
      referenceId: Value(referenceId),
      description: Value(description),
      userId: Value(userId),
      globalId: Value(txnGlobalId),
    );

    // Call DAO so the safe balance is updated locally
    final id = await db.createSafeTransaction(companion);

    // Sync to backend (fire-and-forget or queued)
    try {
      await SyncInterceptor.instance?.submitSafeTransaction(
        safeId: safeId,
        transactionType: transactionType,
        amount: amount,
        category: category,
        description: description,
        userId: userId,
        referenceType: referenceType,
        referenceId: referenceId,
        globalId: txnGlobalId,
      );
    } catch (e) {
      debugPrint('[TreasuryRepo] Failed to sync safe transaction: $e');
    }

    return id;
  }

  @override
  Future<SafeData?> getSafeByIdRaw(int id) async {
    final s = await (db.select(db.safes)..where((s) => s.id.equals(id))).getSingleOrNull();
    if (s == null) return null;
    return SafeData(
      id: s.id,
      name: s.name,
      safeType: s.safeType,
      balance: s.balance,
      isDefault: s.isDefault,
      isActive: s.isActive,
      bankName: s.bankName,
      accountNumber: s.accountNumber,
      costCenterId: s.costCenterId,
      branchId: s.branchId,
      linkedAccountId: s.linkedAccountId,
    );
  }

  @override
  Future<List<TransactionData>> getTransactionsByReference(String referenceType, int referenceId) async {
    final list = await (db.select(db.safeTransactions)
          ..where((t) => t.referenceType.equals(referenceType) & t.referenceId.equals(referenceId)))
        .get();

    return list.map((t) => TransactionData(
      id: t.id,
      voucherNumber: t.voucherNumber,
      safeId: t.safeId,
      safeName: '', // Could be fetched if needed
      transactionType: t.transactionType,
      category: t.category,
      amount: t.amount,
      discount: t.discount,
      balanceAfter: t.balanceAfter,
      partyId: t.partyId,
      partyName: null,
      description: t.description,
      userId: t.userId,
  // ignore: dead_code
      createdAt: t.createdAt ?? DateTime.now(),
    )).toList();
  }

  @override
  Future<TransactionData?> getTransactionById(int id) async {
    final t = await (db.select(db.safeTransactions)
          ..where((row) => row.id.equals(id))
          ..limit(1))
        .getSingleOrNull();
    if (t == null) return null;
    return TransactionData(
      id: t.id,
      voucherNumber: t.voucherNumber,
      safeId: t.safeId,
      safeName: '',
      transactionType: t.transactionType,
      category: t.category,
      amount: t.amount,
      discount: t.discount,
      balanceAfter: t.balanceAfter,
      partyId: t.partyId,
      partyName: null,
      description: t.description,
      userId: t.userId,
  // ignore: dead_code
      createdAt: t.createdAt ?? DateTime.now(),
    );
  }

  @override
  Future<List<Map<String, dynamic>>> getSafeAccountsForReference(String referenceType, int referenceId) =>
      receivingSafeAccounts(db, referenceType, referenceId);

  @override
  Future<ShiftData?> getCurrentOpenShift(int userId) async {
    final s = await db.getCurrentOpenShift(userId);
    if (s == null) return null;
    return _toShiftData(s);
  }

  @override
  Future<List<ShiftData>> getOpenShiftsForBranch({int? branchId}) async {
    final rows = await db.getOpenShiftsForBranch(branchId: branchId);
    return rows.map(_toShiftData).toList();
  }

  ShiftData _toShiftData(Shift s) => ShiftData(
        id: s.id,
        userId: s.userId,
        startTime: s.startTime,
        endTime: s.endTime,
        openingBalance: s.openingBalance,
        expectedCash: s.expectedCash,
        actualCash: s.actualCash,
        variance: s.variance,
        status: s.status,
        notes: s.notes,
        globalId: s.globalId,
      );

  @override
  Future<void> openShift(int userId, double openingBalance, {int? branchId}) async {
    await requireShiftDrawerSynced(db, userId);
    await db.openShift(userId, openingBalance, branchId: branchId);
  }

  @override
  Future<ShiftCloseResult> closeShiftWithAudit(int shiftId, double actualCash, {String? notes, String closingMethod = 'normal', String? closingSnapshot, void Function(double)? onVarianceJeFailed, String? settlementAttribution}) =>
      db.closeShiftWithAudit(shiftId, actualCash, notes: notes, closingMethod: closingMethod, closingSnapshot: closingSnapshot, onVarianceJeFailed: onVarianceJeFailed, settlementAttribution: settlementAttribution);

  @override
  Future<void> deleteExpenseTransaction(int transactionId) =>
      db.deleteExpenseTransaction(transactionId);

  @override
  Future<int> createSafe({required String name, required String safeType, String? bankName, String? accountNumber, int? costCenterId, int? branchId, int? linkedAccountId}) async {
    // Feature 006 (MM.C) — when the device is in mirror mode (or client
    // mode), route safe creation through the server so the linked CoA
    // sub-account is minted atomically on HQ instead of only locally.
    // The next DeltaPull mirrors the new safe + account back to this
    // device. Standalone / server modes still write straight to the DAO.
    if (SyncInterceptor.isClientMode) {
      final id = await ClientWriteInterceptor.createSafe(
        name: name,
        safeType: safeType,
        bankName: bankName,
        accountNumber: accountNumber,
        costCenterId: costCenterId,
        branchId: branchId,
      );
      return id ?? 0;
    }
    // Feature 004 (US1): delegate to the atomic DAO method that also creates
    // and links a Chart-of-Accounts sub-account in the same transaction.
    // [linkedAccountId] is accepted for backward compatibility with older
    // callers but is now ignored — the DAO mints a fresh sub-account every
    // time so the linkage is guaranteed (Constitution IV — Atomic Persistence).
    return db.createSafeWithLinkedAccount(
      name: name,
      safeType: safeType,
      bankName: bankName,
      accountNumber: accountNumber,
      costCenterId: costCenterId,
      branchId: branchId,
    );
  }

  @override
  Future<void> updateSafeDetails({required int safeId, required String name, String? bankName, String? accountNumber, int? costCenterId, int? branchId, int? linkedAccountId}) async {
    final safe = await db.getSafeById(safeId);
    if (safe != null && safe.name != name) await db.protectCentralSafe(safeId);
    if (SyncInterceptor.isClientMode) {
      await ClientWriteInterceptor.updateSafe(safeId, {
        'name': name,
        'bankName': bankName,
        'accountNumber': accountNumber,
        'costCenterId': costCenterId,
        'branchId': branchId,
      });
      return;
    }
    // Feature 004 (US1, FR-006): rename propagates to the linked CoA sub-account
    // atomically. Wrap in a transaction so the safe's new name and the account's
    // new name are committed together — no half-renamed state visible to readers.
    // The "manually-overridden account name" guard mentioned in FR-006 is
    // deferred to a follow-up spec; this implementation always propagates.
    await db.transaction(() async {
      // Read current state to detect a real name change.
      final current = await db.customSelect(
        'SELECT name, linked_account_id FROM safes WHERE id = ?',
        variables: [Variable.withInt(safeId)],
      ).getSingleOrNull();

      await db.customStatement(
        'UPDATE safes SET name = ?, bank_name = ?, account_number = ?, cost_center_id = ?, branch_id = ?, linked_account_id = ? WHERE id = ?',
        [name, bankName, accountNumber, costCenterId, branchId, linkedAccountId, safeId],
      );
      db.markTablesUpdated({db.safes});

      if (current != null) {
        final oldName = current.read<String?>('name');
        final linkedAcc = current.read<int?>('linked_account_id');
        if (linkedAcc != null && oldName != name) {
          await db.customStatement(
            'UPDATE accounts SET name = ? WHERE id = ?',
            [name, linkedAcc],
          );
          db.markTablesUpdated({db.accounts});
        }
      }
    });
  }

  @override
  Future<void> setDefaultSafe(int safeId) async {
    // Mirror mode (Feature 006 / MM.C): server is authoritative — call
    // the interceptor first and let MirrorOfflineException propagate.
    // Skipping the local write avoids leaving stale "default" state in
    // SQLite when the server rejected (or never received) the change;
    // the next DeltaPull mirrors the authoritative value back.
    if (SyncInterceptor.isClientMode) {
      await ClientWriteInterceptor.submitSetDefaultSafe(safeId: safeId);
      return;
    }
    // Standalone / server modes: optimistic local update + (legacy)
    // best-effort backend sync — kept for the rare case where a
    // standalone instance has somehow accumulated an interceptor.
    await db.setDefaultSafe(safeId);
  }

  @override
  Future<void> toggleSafeActive(int safeId, bool isActive) async {
    // Mirror mode: the active flag is a structural CRUD edit, route it
    // through the dedicated updateSafe endpoint so HQ has the change
    // immediately and the next DeltaPull syncs the local cache.
    if (SyncInterceptor.isClientMode) {
      await ClientWriteInterceptor.updateSafe(safeId, {'isActive': isActive});
      return;
    }
    await db.toggleSafeActive(safeId, isActive);
  }

  @override
  Future<void> deleteSafeById(int safeId) async {
    if (SyncInterceptor.isClientMode) {
      await ClientWriteInterceptor.deleteSafe(safeId);
      return;
    }
    await db.deleteSafeById(safeId);
  }

  @override
  Future<List<TransactionData>> getTransactionsSince(DateTime since) async {
    final list = await (db.select(db.safeTransactions)
          ..where((t) => t.createdAt.isBiggerOrEqualValue(since)))
        .get();

    return list.map((t) => TransactionData(
      id: t.id,
      voucherNumber: t.voucherNumber,
      safeId: t.safeId,
      safeName: '',
      transactionType: t.transactionType,
      category: t.category,
      amount: t.amount,
      discount: t.discount,
      balanceAfter: t.balanceAfter,
      partyId: t.partyId,
      description: t.description,
      userId: t.userId,
  // ignore: dead_code
      createdAt: t.createdAt ?? DateTime.now(),
    )).toList();
  }

  @override
  Future<List<TransactionData>> getSafeTransactionsForDate(int safeId, DateTime since) async {
    final list = await (db.select(db.safeTransactions)
          ..where((t) => t.safeId.equals(safeId))
          ..where((t) => t.createdAt.isBiggerOrEqualValue(since)))
        .get();

    return list.map((t) => TransactionData(
      id: t.id,
      voucherNumber: t.voucherNumber,
      safeId: t.safeId,
      safeName: '',
      transactionType: t.transactionType,
      category: t.category,
      amount: t.amount,
      discount: t.discount,
      balanceAfter: t.balanceAfter,
      partyId: t.partyId,
      description: t.description,
      userId: t.userId,
  // ignore: dead_code
      createdAt: t.createdAt ?? DateTime.now(),
    )).toList();
  }

  @override
  Future<TransactionData?> getLastClosingTransaction() async {
    final t = await (db.select(db.safeTransactions)
          ..where((t) => t.referenceType.equals('daily_closing'))
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)])
          ..limit(1))
        .getSingleOrNull();

    if (t == null) return null;

    return TransactionData(
      id: t.id,
      voucherNumber: t.voucherNumber,
      safeId: t.safeId,
      safeName: '',
      transactionType: t.transactionType,
      category: t.category,
      amount: t.amount,
      discount: t.discount,
      balanceAfter: t.balanceAfter,
      partyId: t.partyId,
      description: t.description,
      userId: t.userId,
  // ignore: dead_code
      createdAt: t.createdAt ?? DateTime.now(),
    );
  }

  @override
  Future<List<SafeData>> getSafesList() {
    return db.watchAllSafes().first.then((list) => list.map((s) => SafeData(
      id: s.id,
      name: s.name,
      safeType: s.safeType,
      balance: s.balance,
      isDefault: s.isDefault,
      isActive: s.isActive,
      bankName: s.bankName,
      accountNumber: s.accountNumber,
      costCenterId: s.costCenterId,
      branchId: s.branchId,
      linkedAccountId: s.linkedAccountId,
    )).toList());
  }

  /// صافي حركات الخزنة من السجلّ — **مرآةٌ حرفية** لقاعدة تعديل الرصيد في
  /// `TreasuryDao.createSafeTransaction:1335-1342`.
  ///
  /// ── الباج اللي عاش هنا ────────────────────────────────────────────────────
  /// الصيغة كانت بتعدّ `receipt/sale/transfer_in` داخل و`payment/expense/
  /// transfer_out` خارج. و**تلاتة من الستة دول ما بيتكتبوش في أي مكان**:
  /// `sale` و`transfer_in` و`transfer_out` صفر استعمال، و`expense` تصنيف
  /// (`category`) مش نوع. الأنواع المكتوبة فعلاً: payment · receipt · memo ·
  /// withdrawal · closing · deduction · advance.
  ///
  /// فـ`withdrawal` — وهو **كلّ** سحب إقفال وردية (`treasury_dao.dart:903`)
  /// وكلّ إقفال يومي (`:2103`) — ما كانش يُحسب إطلاقاً. فيقول المُصالِح إنّ
  /// الدرجَ المتصفَّى ينقصه المبلغُ كلُّه، و«الإصلاح التلقائي» يكتب الرقمَ
  /// في الدرج ⇒ **نقديةٌ تُخلَق من العدم**.
  ///
  /// القاعدة الصحيحة:
  ///   `deposit` · `receipt`    ⇒ +amount
  ///   `withdrawal` · `payment` ⇒ −amount
  ///   وأيُّ نوعٍ آخر (`memo` · `closing` · `deduction` · `advance`) **محايد**
  ///   — لأنّ `createSafeTransaction` لا يمسّ الرصيدَ لها.
  ///
  /// و`deleted_at IS NULL` لأنّ السندَ الملغيَّ يُرَدّ رصيدُه فيجب أن يخرج.
  ///
  /// ⚠️ والناتجُ **ليس** الرصيدَ المتوقَّع للخزنة: الرصيدُ الافتتاحيّ المزروع
  /// لا صفَّ حركةٍ له، فخزنةٌ زُرعت برصيدٍ ≠ صفر تفترق شرعياً. استعمله
  /// للعرض والتنبيه **لا للكتابة فوق الرصيد** — انظر `ReconciliationService`.
  @override
  Future<double> getCalculatedSafeBalance(int safeId) async {
    final result = await db.customSelect(
      'SELECT COALESCE(SUM(CASE '
      "  WHEN transaction_type IN ('receipt','deposit')    THEN  amount "
      "  WHEN transaction_type IN ('payment','withdrawal') THEN -amount "
      '  ELSE 0 END), 0) as net '
      'FROM safe_transactions WHERE safe_id = ? AND deleted_at IS NULL',
      variables: [Variable(safeId)],
      readsFrom: {db.safeTransactions},
    ).getSingle();

    return (result.data['net'] as num?)?.toDouble() ?? 0.0;
  }
}
