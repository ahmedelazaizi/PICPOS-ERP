import 'package:drift/drift.dart';

import '../../../../core/i18n/tr.dart';
import '../../../../domain/models/depreciation_math.dart';
import '../../../database/database.dart';
import '../../engine/report_fact.dart';
import '../../engine/report_source.dart';
import '../sales/sales_book.dart';
import '../sales/sales_queries.dart';
import 'adapter_common.dart';

Future<({Map<int, String> categories, Map<int, String> centers})> _assetNames(
  SalesQueries sql,
  Iterable<FixedAssetData> assets,
) async =>
    (
      categories: await namesById(sql, 'asset_categories', 'name',
          [for (final a in assets) a.categoryId]),
      centers: await namesById(sql, 'cost_centers', 'name',
          [for (final a in assets) ?a.costCenterId]),
    );

bool _wanted(ReportQuery query, FixedAssetData a) =>
    query.accepts('asset_category', a.categoryId) &&
    query.accepts('cost_center', a.costCenterId);

Map<String, ReportCell> _cells(
  FixedAssetData a,
  ({Map<int, String> categories, Map<int, String> centers}) names,
) =>
    {
      'asset': ReportCell(a.name, key: a.id, id: a.id),
      'asset_category': ReportCell(names.categories[a.categoryId],
          key: a.categoryId, id: a.categoryId),
      'cost_center': ReportCell(names.centers[a.costCenterId],
          key: a.costCenterId ?? '-', id: a.costCenterId),
    };

/// سجل الأصول بأرقام شاشته: الحية لليوم، ولقطة الإهلاك لتاريخ مضى. والحالة
/// حالة الأصل الآن.
class AssetsSource implements ReportSource {
  AssetsSource(this.db);

  final AppDatabase db;

  @override
  Set<String> get datasetIds => const {'assets'};

  @override
  Future<List<ReportFact>> load(ReportQuery query) async {
    final now = DateTime.now();
    final asOf = query.asOf ?? DateTime(now.year, now.month, now.day);
    final historical = asOf.isBefore(DateTime(now.year, now.month, now.day));
    final snapshots = historical
        ? await db.getAssetSnapshotsAsOf(
            DateTime(asOf.year, asOf.month, asOf.day, 23, 59, 59))
        : const <int, ({double accumulated, double bookValue, double cost})>{};
    final assets = [
      for (final a in await db.getFixedAssetsList())
        if (assetOnBooksAt(a.purchaseDate, asOf) && _wanted(query, a)) a,
    ];
    final names = await _assetNames(SalesQueries(db), assets);
    return [
      for (final a in assets) _fact(a, snapshots[a.id], historical, names),
    ];
  }

  static ReportFact _fact(
    FixedAssetData a,
    ({double accumulated, double bookValue, double cost})? snapshot,
    bool historical,
    ({Map<int, String> categories, Map<int, String> centers}) names,
  ) {
    final accumulated =
        historical ? snapshot?.accumulated ?? 0 : a.accumulatedDepreciation;
    final cost = snapshot?.cost ?? a.purchasePrice;
    final book = snapshot?.bookValue ?? a.purchasePrice - accumulated;
    return ReportFact(order: sequence(a.id), cells: {
      ..._cells(a, names),
      'purchase_date': ReportCell.day(a.purchaseDate),
      'status': ReportCell(
          switch (a.status) {
            'active' => tr('نشط'),
            'disposed' => tr('مستبعد'),
            'sold' => tr('مباع'),
            _ => a.status,
          },
          key: a.status),
    }, sums: {
      'asset_cost': minorOf(cost),
      'accumulated_depreciation': minorOf(accumulated),
      'book_value': minorOf(book),
    })
      ..distinct['assets_count'] = a.id;
  }

  @override
  void decorate(ReportQuery query, List<ReportGroup> groups) {}
}

/// أقساط الإهلاك المسجَّلة في الفترة بأرقام قيودها.
class AssetDepreciationsSource implements ReportSource {
  AssetDepreciationsSource(this.db);

  final AppDatabase db;

  @override
  Set<String> get datasetIds => const {'asset_depreciations'};

  @override
  Future<List<ReportFact>> load(ReportQuery query) async {
    final period = query.period!;
    final rows = await (db.select(db.assetDepreciations)
          ..where((d) =>
              d.deletedAt.isNull() &
              d.periodDate.isBiggerOrEqualValue(period.start) &
              d.periodDate.isSmallerThanValue(period.endExclusive))
          ..orderBy([(d) => OrderingTerm.asc(d.id)]))
        .get();
    final assets = {
      for (final a in await db.getFixedAssetsList()) a.id: a,
    };
    final sql = SalesQueries(db);
    final names = await _assetNames(sql, assets.values);
    final entries = await namesById(sql, 'journal_entries', 'entry_number',
        [for (final r in rows) ?r.journalEntryId]);
    return [
      for (final r in rows)
        if (assets[r.assetId] case final FixedAssetData a
            when _wanted(query, a))
          ReportFact(order: sequence(r.id), cells: {
            ..._cells(a, names),
            'date': ReportCell.day(r.periodDate),
            'entry': ReportCell(entries[r.journalEntryId] ?? '',
                key: r.journalEntryId ?? '-', id: r.journalEntryId),
          }, sums: {
            'depreciation_amount': minorOf(r.depreciationAmount),
          })
            ..distinct['assets_count'] = a.id,
    ];
  }

  @override
  void decorate(ReportQuery query, List<ReportGroup> groups) {}
}
