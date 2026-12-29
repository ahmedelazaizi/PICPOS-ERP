part of '../database.dart';

// ═══════════════════════════════════════════════════════════════════════════
// PRICE LISTS DAO — قوائم الأسعار
// ═══════════════════════════════════════════════════════════════════════════
// NOTE: Currency management is handled by MultiCurrencyDao in multi_currency_dao.dart
//       Currency seeding is handled by seedDefaultCurrencies in commercial_finance_dao (original)

extension PriceListsDao on AppDatabase {
  // ─────────────────────────────────────────────────────────────────────────
  // PRICE LISTS (قوائم الأسعار)
  // ─────────────────────────────────────────────────────────────────────────

  /// Watch all price lists
  Stream<List<PriceListData>> watchPriceLists() {
    return (select(
      priceLists,
    )..orderBy([(p) => OrderingTerm.asc(p.name)])).watch();
  }

  // Writing goes through `PriceListAdminService`, and a line's price through
  // `resolveLinePrice` (`line_price_resolver.dart`).

  /// Get all items in a price list
  Future<List<PriceListItemData>> getPriceListItems(int priceListId) {
    return (select(
      priceListItems,
    )..where((i) =>
            i.priceListId.equals(priceListId) & i.deletedAt.isNull()))
        .get();
  }

  /// Seed default price lists
  Future<void> seedDefaultPriceLists() async {
    final count =
        await (selectOnly(priceLists)..addColumns([priceLists.id.count()]))
            .map((row) => row.read(priceLists.id.count()))
            .getSingle();

    if ((count ?? 0) > 0) return;

    final defaults = [
      {'name': 'سعر التجزئة', 'code': 'RETAIL', 'default': true},
      {'name': 'سعر الجملة', 'code': 'WHOLESALE', 'default': false},
      {'name': 'سعر نصف الجملة', 'code': 'SEMI_WHOLESALE', 'default': false},
      {'name': 'سعر خاص', 'code': 'SPECIAL', 'default': false},
    ];

    for (final pl in defaults) {
      await into(priceLists).insert(
        PriceListsCompanion.insert(
          name: pl['name'] as String,
          code: pl['code'] as String,
          isDefault: Value(pl['default'] as bool),
          // UUID-First Phase 1 Slice 3: seeded price lists get stable UUID.
          globalId: Value(UuidV7.generate()),
        ),
      );
    }
  }
}
