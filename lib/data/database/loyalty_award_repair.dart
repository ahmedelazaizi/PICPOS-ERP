import 'database.dart';
import 'non_fatal_transaction.dart';

/// طابور المراجعة القائم؛ مرجع مستقل حتى لا يُعاد ترحيل قيد البيع خطأً.
Future<void> noteLoyaltyAwardRepair(AppDatabase db, int invoiceId) async {
  await runNonFatal(db, 'loyalty repair note invoice #$invoiceId', () async {
    await db
        .into(db.failedAutoposts)
        .insert(
          FailedAutopostsCompanion.insert(
            invoiceId: invoiceId,
            referenceType: 'loyalty_earn',
            errorMessage:
                '[manual-review] Loyalty award rolled back; '
                'inspect NONFATAL diagnostics before replaying awardLoyaltyForSale.',
          ),
        );
  });
}
