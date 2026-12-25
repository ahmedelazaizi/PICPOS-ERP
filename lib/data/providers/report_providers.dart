// =======================================================================
// REPORT PROVIDERS — PIR P1-01
// Centralizes report data fetching so presentation screens do NOT
// call ref.read(databaseProvider) directly.
// =======================================================================

import 'package:drift/drift.dart' show TableUpdateQuery;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'providers.dart';

// ─── VAT Reconciliation ────────────────────────────────────────────────────

/// Parameters record for vatReconciliationProvider
typedef VatReconciliationParams = ({int year, int month});

/// Provides VAT reconciliation data for a given year/month.
/// Screens should watch this provider instead of calling the DB directly.
final vatReconciliationProvider = FutureProvider.family<
    VatReconciliationResult, VatReconciliationParams>(
  (ref, params) async {
    final db = ref.watch(databaseProvider);
    return db.getVatReconciliationData(
      year: params.year,
      month: params.month,
    );
  },
);

// ─── AR/AP Aging Report ────────────────────────────────────────────────────

/// Parameters record for arAgingReportProvider
typedef ArAgingParams = ({DateTime asOfDate, bool customersOnly});

/// عدّادٌ يتقدّم مع كلّ كتابةٍ تغيّر متبقي الفواتير أو رصيد طرف، على نمط
/// `dashboardDataChangeProvider`: الشاشةُ المفتوحةُ تُعيد القراءةَ بلا إغلاق.
///
/// ⚠️ `autoDispose` هنا وعند كلّ من يراقبه: اشتراكٌ يبقى موقوفاً بلا مستمعٍ
/// يعلّق `db.close()`.
final openBalanceChangeProvider = StreamProvider.autoDispose<int>((ref) {
  final db = ref.watch(databaseProvider);
  var tick = 0;
  return db
      .tableUpdates(TableUpdateQuery.onAllTables([
        db.salesInvoices,
        db.purchaseInvoices,
        db.safeTransactions,
        db.parties,
      ]))
      .map((_) => ++tick);
});

/// Provides AR or AP aging rows for a given as-of date.
final arAgingReportProvider =
    FutureProvider.autoDispose.family<List<ArAgingRow>, ArAgingParams>(
  (ref, params) async {
    ref.watch(openBalanceChangeProvider);
    final db = ref.watch(databaseProvider);
    // الحصر بيتحل **هنا** لا في `params` بقصد: ArAgingParams عبارة عن record،
    // و`Set<int>` في Dart بيتقارن بالهوية لا بالمحتوى — فحطّه في مفتاح
    // `family` كان هيبطّل الكاش ويعيد الاستعلام مع كل rebuild.
    //
    // scope.allowedBranchIds بيساوي null بالظبط لمّا hasFullAccess، فالتمرير
    // المباشر صحيح. والانتظار هنا بيخلّي التقرير يفشل مقفولاً بدل ما يعرض
    // الشركة كلها قبل ما النطاق يتحلّ.
    final scope = await ref.watch(branchScopeProvider.future);
    return db.getArAgingReport(
      asOfDate: params.asOfDate,
      customersOnly: params.customersOnly,
      allowedBranchIds: scope.allowedBranchIds,
    );
  },
);

// ─── AR Reconciliation (Party Balance vs GL) ───────────────────────────────

/// Provides the AR/AP reconciliation result (party balances vs GL).
/// Refreshable via ref.invalidate(arReconciliationProvider).
final arReconciliationProvider = FutureProvider<ArReconciliation?>(
  (ref) async {
    final db = ref.watch(databaseProvider);
    return db.getArReconciliation();
  },
);
