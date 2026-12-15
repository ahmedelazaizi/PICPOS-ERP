// FYA-D / d7: the data side of the "pending activation" mark of an automatic
// fiscal year (see lib/core/fiscal_activation/fy_pending.dart for the rules).
//
// A standalone library that imports database.dart. It is re-exported from
// fiscal_year_overlap.dart (which database.dart already reaches), so the DAO
// part files can call it without growing database.dart.
//
// Only the `settings` table and `activity_logs` are used: no schema change.

import 'package:drift/drift.dart';

import '../../core/edition/effective_edition.dart';
import '../../core/fiscal_activation/fy_activation_markers.dart';
import '../../core/fiscal_activation/fy_pending.dart';
import '../../core/trial/manual_journal_source.dart';
import 'database.dart';
import 'sync_interceptor.dart';

extension FiscalYearPending on AppDatabase {
  /// Creates (or reuses) the year like `ensureFiscalYear`, and marks it pending
  /// when THIS call created it and the installation already had another year.
  /// The two automatic paths that run without a code call it: the start-up
  /// self-heal and (through [markAutoFiscalYearPending]) the year a close opens.
  Future<int> ensureAutoFiscalYear({
    required String name,
    required DateTime startDate,
    required DateTime endDate,
  }) async {
    final before = {for (final y in await getFiscalYears()) y.id};
    final id = await ensureFiscalYear(
        name: name, startDate: startDate, endDate: endDate);
    if (!before.contains(id)) await markAutoFiscalYearPending(id);
    return id;
  }

  /// Marks the automatically created year [yearId] "waiting for activation".
  ///
  /// Not marked: the installation's first year (no other year exists), any
  /// year on «لايت» (outside the code in this phase), and any year created on a
  /// client device (the host owns the mark). Idempotent: an existing mark keeps
  /// its first creation instant. Never throws for an expected situation, since
  /// a failed statement would abort a PostgreSQL transaction.
  Future<void> markAutoFiscalYearPending(int yearId, {DateTime? nowUtc}) async {
    if (EffectiveEdition.isLite || SyncInterceptor.isClientMode) return;
    final year = await (select(fiscalYears)..where((f) => f.id.equals(yearId)))
        .getSingleOrNull();
    if (year == null) return;
    final others = await (select(fiscalYears)
          ..where((f) => f.id.equals(yearId).not() & f.deletedAt.isNull())
          ..limit(1))
        .get();
    if (others.isEmpty) return; // the installation's first year
    final key = fyPendingKey(globalId: year.globalId, yearId: yearId);
    if (await getSetting(key) != null) return;
    final created = (nowUtc ?? DateTime.now()).toUtc();
    await transaction(() async {
      await into(settings).insert(
        SettingsCompanion.insert(key: key, value: Value(created.toIso8601String())),
      );
      await logActivity(
        userId: null,
        userName: 'SYSTEM',
        action: kFyPendingLogAction,
        entityType: 'fiscal_year',
        entityId: yearId,
        description: 'سنة مالية أُنشئت تلقائياً (${year.name}) وتنتظر رمز تفعيل '
            'من Avalon؛ مهلتها $kFyPendingGraceDays يوماً',
        newValue: '{"createdUtc":"${created.toIso8601String()}",'
            '"graceDays":$kFyPendingGraceDays}',
      );
    });
  }

  /// The creation instant of the pending mark of [year], or null when the year
  /// is not pending (never marked, or activated).
  Future<DateTime?> fiscalYearPendingSince(FiscalYearData year) async {
    for (final key in fyPendingKeysOf(globalId: year.globalId, yearId: year.id)) {
      final text = await getSettingValue(key);
      if (text == null) continue;
      // A mark with an unreadable value still counts as "pending since now",
      // so a damaged value neither blocks at once nor frees the year.
      return parseFyPendingCreated(text) ?? DateTime.now().toUtc();
    }
    return null;
  }

  /// Every year that is waiting for activation, newest first.
  Future<List<FyPendingYear>> pendingFiscalYears() async {
    final marks = await getSettingsByPrefix(kFyPendingPrefix);
    if (marks.isEmpty) return const [];
    final out = <FyPendingYear>[];
    for (final y in await getFiscalYears()) {
      final since = await fiscalYearPendingSince(y);
      if (since != null) {
        out.add(FyPendingYear(
            yearId: y.id, name: y.name, startDate: y.startDate, createdUtc: since));
      }
    }
    return out;
  }

  /// One notice per pending year, for the start-up gate and the home screen.
  Future<List<FyPendingNotice>> pendingFiscalYearNotices({DateTime? nowUtc}) async {
    final years = await pendingFiscalYears();
    if (years.isEmpty || EffectiveEdition.isLite) return const [];
    final floor = parseFyTrustedFloor(await getSettingValue(kFyTrustedFloorKey));
    final now = nowUtc ?? DateTime.now().toUtc();
    return [
      for (final y in years)
        FyPendingNotice(
          y,
          fyPendingDaysLeft(createdUtc: y.createdUtc, nowUtc: now, trustedFloor: floor),
          fyPendingPastGrace(createdUtc: y.createdUtc, nowUtc: now, trustedFloor: floor),
        ),
    ];
  }

  /// The pending year whose first day is [day] (date only), or null.
  Future<FyPendingYear?> pendingFiscalYearStartingOn(DateTime day) async {
    final d = DateTime(day.year, day.month, day.day);
    for (final y in await pendingFiscalYears()) {
      final s = DateTime(y.startDate.year, y.startDate.month, y.startDate.day);
      if (s == d) return y;
    }
    return null;
  }

  /// Removes the mark of [yearId] (activation). Returns how many rows went.
  Future<int> removeFiscalYearPending(int yearId) async {
    final year = await (select(fiscalYears)..where((f) => f.id.equals(yearId)))
        .getSingleOrNull();
    if (year == null) return 0;
    final keys = fyPendingKeysOf(globalId: year.globalId, yearId: yearId);
    return (delete(settings)..where((s) => s.key.isIn(keys))).go();
  }

  /// The Arabic reason the pure manual entry or the period close must be
  /// refused on [year], or null. Refused only when the year is pending AND its
  /// grace period is over. [nowUtc] is a test seam; the trusted floor keeps a
  /// device clock set back from giving extra days.
  Future<String?> fiscalYearPendingBlockReason(FiscalYearData year,
      {DateTime? nowUtc}) async {
    if (EffectiveEdition.isLite) return null;
    final since = await fiscalYearPendingSince(year);
    if (since == null) return null;
    final floor = parseFyTrustedFloor(await getSettingValue(kFyTrustedFloorKey));
    final past = fyPendingPastGrace(
      createdUtc: since,
      nowUtc: nowUtc ?? DateTime.now().toUtc(),
      trustedFloor: floor,
    );
    return past ? kFyPendingBlockedMessage : null;
  }

  /// Throws [FiscalYearActivationPendingException] when a PURE MANUAL journal
  /// entry dated [date] falls in a pending year past its grace period.
  /// [isAutoPosted] and [referenceType] decide "pure manual" with the same
  /// rule the trial limit uses; every automatic or document-linked entry
  /// (sales, purchases, vouchers, returns, closing...) passes untouched.
  Future<void> assertManualJournalAllowed(
    DateTime date, {
    required bool isAutoPosted,
    String? referenceType,
  }) async {
    if (!isManualTrialJournal(isAutoPosted, referenceType)) return;
    final year = await getFiscalYearByDate(date);
    if (year == null) return;
    final reason = await fiscalYearPendingBlockReason(year);
    if (reason != null) throw FiscalYearActivationPendingException(reason);
  }
}
