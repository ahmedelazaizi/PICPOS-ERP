// أسعارُ البيع كما كانت في لحظةٍ مضت، من سجلّ تغيّراتها (`field_audit_logs`):
// بيعٌ تمّ والرئيسي منقطعٌ يُحكم بأسعار وقته، لا بأسعار وقت وصوله.
import 'package:drift/drift.dart';

import '../../domain/entities/product_entity.dart';
import '../../domain/pricing/line_price_resolver.dart';
import '../database/database.dart';
import 'line_price_loader.dart';

typedef _Entity = (String type, int id);

const _priceEntities = [
  'product',
  'product_unit',
  'price_list',
  'price_list_item',
];

/// أوّلُ قيمةٍ سابقةٍ لكلّ حقلٍ تغيّر بعد لحظةٍ: هي قيمتُه عندها.
class _Before {
  _Before(List<FieldAuditLog> later) {
    for (final r in later) {
      (_fields[(r.entityType, r.entityId)] ??= {})
          .putIfAbsent(r.fieldKey, () => r.oldValue);
    }
  }
  final _fields = <_Entity, Map<String, String?>>{};

  bool changed(String type, int id, String key) =>
      _fields[(type, id)]?.containsKey(key) ?? false;

  T value<T>(
      String type, int id, String key, T now, T Function(String? old) parse) {
    final fields = _fields[(type, id)];
    return fields != null && fields.containsKey(key) ? parse(fields[key]) : now;
  }

  double price(String type, int id, String key, double now) =>
      value(type, id, key, now, (old) => double.tryParse(old ?? '') ?? now);
}

extension LinePriceHistory on AppDatabase {
  /// حقائقُ تسعير [productIds] كما كانت عند [at]، أو `null` إن لم يتغيّر بعدها
  /// سعرٌ ولا قائمة. تغيّرٌ في ثانية [at] نفسِها لا يُعَدّ بعدها.
  ///
  /// العروضُ والإضافاتُ بحالها الآن: لا سجلَّ لأسعارها.
  Future<LinePriceFacts?> loadLinePriceFactsAsOf(
    Set<int> productIds, {
    required DateTime at,
  }) async {
    final later = await (select(fieldAuditLogs)
          ..where((a) =>
              a.entityType.isIn(_priceEntities) &
              a.createdAt.isBiggerThanValue(at))
          ..orderBy([
            (a) => OrderingTerm.asc(a.createdAt),
            (a) => OrderingTerm.asc(a.id),
          ]))
        .get();
    if (later.isEmpty) return null;
    final before = _Before(later);
    final now =
        await loadLinePriceFacts(productIds, at: at, enforceUsageLimit: false);

    ProductEntity productAt(ProductEntity p) {
      double was(String key, double value) =>
          before.price('product', p.id, key, value);
      return p.copyWith(
        salePrice: was('sale_price', p.salePrice),
        wholesalePrice: was('wholesale_price', p.wholesalePrice),
        priceTalabat: was('price_talabat', p.priceTalabat),
        priceCareem: was('price_careem', p.priceCareem),
        priceAshyae: was('price_ashyae', p.priceAshyae),
      );
    }

    return LinePriceFacts(
      at: at,
      products: {for (final p in now.products.values) p.id: productAt(p)},
      units: {
        for (final u in now.units.values)
          u.id: u.copyWith(
              salePrice:
                  before.price('product_unit', u.id, 'sale_price', u.salePrice)),
      },
      rows: await _channelRowsAt(productIds, at, before),
      offers: now.offers,
    );
  }

  Future<Map<int, List<ChannelPriceRow>>> _channelRowsAt(
      Set<int> productIds, DateTime at, _Before before) async {
    bool existed(DateTime? deletedAt) =>
        deletedAt == null || deletedAt.isAfter(at);
    final lists = {
      for (final l in await select(priceLists).get())
        if (existed(l.deletedAt) &&
            !before.changed('price_list', l.id, 'created'))
          l.id: _listAt(l, before),
    };
    final out = <int, List<ChannelPriceRow>>{};
    for (final i in await (select(priceListItems)
          ..where((i) => i.productId.isIn(productIds)))
        .get()) {
      final list = lists[i.priceListId];
      final price = before.value<double?>('price_list_item', i.id, 'price',
          i.price, (old) => old == null ? null : double.tryParse(old));
      // بلا سعرٍ سابق: أُضيف بعد البيع.
      if (list?.channel == null || price == null || !existed(i.deletedAt)) {
        continue;
      }
      (out[i.productId] ??= []).add((
        list: list!,
        item: i.copyWith(
          price: price,
          minQuantity: before.price(
              'price_list_item', i.id, 'min_quantity', i.minQuantity),
          productUnitId: Value(before.value('price_list_item', i.id,
              'product_unit_id', i.productUnitId, (old) => int.tryParse('$old'))),
          deletedAt: const Value(null),
        ),
      ));
    }
    return out;
  }

  PriceListData _listAt(PriceListData l, _Before before) {
    T was<T>(String key, T now, T Function(String? old) parse) =>
        before.value('price_list', l.id, key, now, parse);
    DateTime? day(String? old) => DateTime.tryParse('$old');
    return l.copyWith(
      channel: Value(was('channel', l.channel, (old) => old)),
      branchId: Value(was('branch_id', l.branchId, (old) => int.tryParse('$old'))),
      priority: was('priority', l.priority, (old) => int.tryParse('$old') ?? 0),
      isActive: was('is_active', l.isActive, (old) => old == 'true'),
      startDate: Value(was('start_date', l.startDate, day)),
      endDate: Value(was('end_date', l.endDate, day)),
      deletedAt: const Value(null),
    );
  }
}
