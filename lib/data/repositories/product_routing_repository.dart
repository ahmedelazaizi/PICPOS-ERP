import '../../domain/models/product_availability.dart';
import '../database/database.dart';
import 'product_setup_writes.dart';

export 'product_setup_writes.dart' show ProductSetupFailure;

/// أين يُباع الصنف، وعلى أيّ محطّةٍ يُحضَّر.
class ProductRouting {
  const ProductRouting({
    this.rules = const [],
    this.stationId,
    this.stations = const [],
  });

  final List<AvailabilityRule> rules;

  /// المحطّةُ الخاصّة، أو `null`: محطّةُ التصنيف.
  final int? stationId;
  final List<({int id, String name})> stations;
}

class ProductRoutingRepository with ProductSetupWrites {
  const ProductRoutingRepository(this.db,
      {this.actorId = 0, this.viaHost = false});

  @override
  final AppDatabase db;
  @override
  final int actorId;
  @override
  final bool viaHost;

  Future<ProductRouting> routingOf(int productId) async => ProductRouting(
        rules: await db.availabilityOf(productId),
        stationId: (await db.ownStationsOf([productId]))[productId]?.id,
        stations: [
          for (final s in await db.getActiveStations())
            if (s.deletedAt == null) (id: s.id, name: s.name),
        ],
      );

  Future<bool> isAvailable(int productId,
          {required int? branchId, required String channel}) async =>
      (await db.unavailableProductIds(
              branchId: branchId, channel: channel, productIds: [productId]))
          .isEmpty;

  Future<Set<int>> unavailable(
          {required int? branchId, required String channel}) =>
      db.unavailableProductIds(branchId: branchId, channel: channel);

  Future<void> setAvailability(int productId,
          {required int branchId,
          required String channel,
          required bool? available}) =>
      write(const {'product_channels'}, () => db.setAvailability(productId,
          branchId: branchId, channel: channel, available: available));

  Future<void> setStation(int productId, int? stationId) =>
      write(const {'product_stations'},
          () => db.setProductStation(productId, stationId));
}
