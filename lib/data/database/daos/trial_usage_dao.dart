// Trial-limit counters derived from the database (never from memory), so a
// restart / reopened database keeps the count. Rules: see
// `core/trial/trial_limits.dart`.

part of '../database.dart';

extension TrialUsageDao on AppDatabase {
  /// Current usage against the trial limits (always read from the tables).
  Future<TrialUsage> trialUsage() async {
    final grandfatherId = await trialJournalGrandfatherId(this);
    final entries = await (selectOnly(journalEntries)
          ..addColumns([countAll()])
          ..where(
            (trialTransferJournalPredicate(this) & journalEntries.id.isBiggerThanValue(grandfatherId)) |
            journalEntries.idempotencyKey.equals(trialClientJournalMarker) |
                (journalEntries.isAutoPosted.equals(false) &
                    (journalEntries.referenceType.isNull() |
                        (journalEntries.referenceType.isIn(manualJournalReferenceTypes) &
                            journalEntries.id.isBiggerThanValue(grandfatherId)))),
          ))
        .map((r) => r.read(countAll()) ?? 0)
        .getSingle();
    final sales = await (selectOnly(salesInvoices)
          ..addColumns([countAll()])
          ..where(salesInvoices.saleType.equals('return').not()))
        .map((r) => r.read(countAll()) ?? 0)
        .getSingle();
    final purchases = await (selectOnly(purchaseInvoices)
          ..addColumns([countAll()]))
        .map((r) => r.read(countAll()) ?? 0)
        .getSingle();
    final prods = await (selectOnly(products)..addColumns([countAll()]))
        .map((r) => r.read(countAll()) ?? 0)
        .getSingle();
    return TrialUsage(
      journalEntries: entries,
      invoices: sales + purchases,
      products: prods,
    );
  }

  /// The ONE trial check, called INSIDE the write transaction of every create
  /// path. No-op (no query) when the build is activated / not enforced.
  Future<void> enforceTrialLimit(TrialLimitKind kind, {int adding = 1}) =>
      TrialEnforcer.ensureRoom(kind, trialUsage, adding: adding);
}
