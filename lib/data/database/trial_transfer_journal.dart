import 'package:drift/drift.dart';

import '../../core/trial/trial_limits.dart';
import '../../core/trial/trial_state.dart';
import '../../domain/models/document_record.dart';
import 'database.dart';

// Transfer vouchers retain their existing ledger classification, including on
// activated installs. Only the server-owned document establishes this source.
const _transferVoucherSources = {
  'receipt_voucher': kAccountTransferReceiptTxnType,
  'payment_voucher': kAccountTransferPaymentTxnType,
};

Future<bool> isCountedTrialJournal(
  AppDatabase db,
  ({bool auto, String? type, int? id}) source,
) async {
  if (isManualTrialJournal(source.auto, source.type)) return true;
  if (!TrialState.limitsActive) return false;
  if (_transferVoucherSources.containsValue(source.type)) return !source.auto;
  final transactionType = _transferVoucherSources[source.type];
  if (transactionType == null || source.id == null) return false;
  final voucher = await (db.select(db.safeTransactions)
        ..where((t) => t.id.equals(source.id!) &
            t.transactionType.equals(transactionType)))
      .getSingleOrNull();
  return voucher != null;
}

Expression<bool> trialTransferJournalPredicate(AppDatabase db) {
  final entry = db.journalEntries;
  final voucher = db.safeTransactions;
  Expression<bool> linkedTransfer = const Constant(false);
  for (final source in _transferVoucherSources.entries) {
    linkedTransfer = linkedTransfer |
        (entry.referenceType.equals(source.key) &
            voucher.transactionType.equals(source.value));
  }
  return (entry.isAutoPosted.equals(false) &
          entry.referenceType.isIn(_transferVoucherSources.values)) |
      existsQuery(db.selectOnly(voucher)
        ..addColumns([voucher.id])
        ..where(voucher.id.equalsExp(entry.referenceId) & linkedTransfer));
}
