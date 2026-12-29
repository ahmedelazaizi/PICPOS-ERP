part of '../database.dart';

// إتاحةُ الصنف حسب الفرع والقناة، ومحطّتُه الخاصّة في المطبخ (مخطط 203 · ب10).
// صنفٌ بلا صفوفٍ يبقى كما كان: متاحٌ في كلّ مكان، وعلى محطّة تصنيفه. والحذفُ
// ناعم، والإضافةُ بعده تحيي الصفَّ نفسَه: الفهرسُ الفريدُ يشمل المحذوف.
extension ProductRoutingDao on AppDatabase {
  Future<Map<int, List<AvailabilityRule>>> _availabilityRules(
      {Iterable<int>? productIds, DateTime? asOf}) async {
    final rows = await (select(productChannels)
          ..where((c) =>
              c.deletedAt.isNull() &
              (productIds == null
                  ? const Constant(true)
                  : c.productId.isIn(productIds))))
        .get();
    final rules = <int, List<AvailabilityRule>>{};
    for (final r in rows) {
      if (asOf != null && (r.lastModifiedAt?.isAfter(asOf) ?? false)) continue;
      (rules[r.productId] ??= []).add((
        branchId: r.branchId,
        channel: r.channel,
        available: r.isAvailable,
      ));
    }
    return rules;
  }

  Future<List<AvailabilityRule>> availabilityOf(int productId) async =>
      (await _availabilityRules(productIds: [productId]))[productId] ??
      const [];

  /// ما لا يُباع في [channel] من [branchId]. قاعدةٌ تغيّرت بعد [asOf] لا تُحسب:
  /// بيعٌ سبقها قد يصل بعدها.
  Future<Set<int>> unavailableProductIds(
      {required int? branchId,
      required String channel,
      Iterable<int>? productIds,
      DateTime? asOf}) async {
    if (productIds != null && productIds.isEmpty) return const {};
    final rules = await _availabilityRules(productIds: productIds, asOf: asOf);
    return {
      for (final e in rules.entries)
        if (!isProductAvailable(e.value, branchId: branchId, channel: channel))
          e.key,
    };
  }

  /// [available] `null` يزيل القاعدةَ فيتبع الصنفُ ما هو أعمّ.
  Future<void> setAvailability(int productId,
      {required int branchId,
      required String channel,
      required bool? available}) async {
    final row = await (select(productChannels)
          ..where((c) =>
              c.productId.equals(productId) &
              c.branchId.equals(branchId) &
              c.channel.equals(channel)))
        .getSingleOrNull();
    if (row == null) {
      if (available == null) return;
      await into(productChannels).insert(ProductChannelsCompanion.insert(
          productId: productId,
          branchId: Value(branchId),
          channel: Value(channel),
          isAvailable: Value(available),
          globalId: Value(UuidV7.generate())));
      return;
    }
    await (update(productChannels)..where((c) => c.id.equals(row.id))).write(
        ProductChannelsCompanion(
            isAvailable: Value.absentIfNull(available),
            deletedAt: Value(available == null ? DateTime.now() : null)));
  }

  JoinedSelectStatement _stationsOf(Iterable<int> productIds) =>
      select(productStations).join([
        innerJoin(kitchenStations,
            kitchenStations.id.equalsExp(productStations.stationId)),
      ])
        ..where(productStations.productId.isIn(productIds) &
            productStations.deletedAt.isNull() &
            kitchenStations.deletedAt.isNull() &
            kitchenStations.isActive.equals(true))
        ..orderBy([OrderingTerm.asc(productStations.id)]);

  /// المحطّةُ الخاصّةُ بكلّ صنفٍ له محطّة. غيرُه على محطّة تصنيفه.
  Future<Map<int, KitchenStation>> ownStationsOf(
      Iterable<int> productIds) async {
    if (productIds.isEmpty) return const {};
    final own = <int, KitchenStation>{};
    for (final row in await _stationsOf(productIds.toSet()).get()) {
      own.putIfAbsent(row.readTable(productStations).productId,
          () => row.readTable(kitchenStations));
    }
    return own;
  }

  /// محطّةٌ واحدةٌ للصنف؛ `null` تعيده إلى محطّة تصنيفه.
  Future<void> setProductStation(int productId, int? stationId) =>
      transaction(() async {
        final rows = await (select(productStations)
              ..where((s) => s.productId.equals(productId)))
            .get();
        for (final r in rows) {
          if (r.stationId == stationId || r.deletedAt != null) continue;
          await (update(productStations)..where((s) => s.id.equals(r.id)))
              .write(ProductStationsCompanion(
                  deletedAt: Value(DateTime.now())));
        }
        if (stationId == null) return;
        final kept = rows.where((r) => r.stationId == stationId).firstOrNull;
        if (kept == null) {
          await into(productStations).insert(ProductStationsCompanion.insert(
              productId: productId,
              stationId: stationId,
              globalId: Value(UuidV7.generate())));
        } else if (kept.deletedAt != null) {
          await (update(productStations)..where((s) => s.id.equals(kept.id)))
              .write(const ProductStationsCompanion(deletedAt: Value(null)));
        }
      });
}
