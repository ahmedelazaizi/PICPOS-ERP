// تكوينُ السطر بين إضافات السلّة و`config_json`: الهويّةُ في التكوين بالمعرّف
// العامّ، وصفوفُ الإضافات في القاعدة بأرقام الجهاز.
import 'package:drift/drift.dart';

import '../../core/utils/uuid_v7.dart';
import '../../domain/entities/cart_item_entity.dart';
import '../../domain/entities/selected_modifier.dart';
import '../../domain/models/line_extras.dart';
import '../../domain/pricing/line_price_resolver.dart' show isLineDiscountOffer;
import '../database/database.dart';

typedef _AddOnRow = ({int id, String groupName, bool isOption, LineAddOn addOn});

extension TableOrderItemExtras on TableOrderItem {
  LineExtras get extras => LineExtras(
        unitName: unitName,
        quantityInBase: quantityInBase,
        config: configJson,
        offerId: offerId,
        priceListId: priceListId,
      );
}

extension LineConfigLoading on AppDatabase {
  /// صفوفُ الإضافات بقيمة [column]. المحذوفُ والموقوفُ منها: سطرٌ قائمٌ يعرف
  /// إضافتَه بعد شطبها.
  Future<List<_AddOnRow>> _addOnRows(String column, List<Variable> values) async {
    if (values.isEmpty) return const [];
    final rows = await customSelect(
      'SELECT i.id, i.global_id, i.name, i.extra_price, '
      'g.global_id AS group_gid, g.name AS group_name, g.type AS group_type, '
      '(SELECT COUNT(*) FROM modifier_items p WHERE p.group_id = g.id '
      'AND p.extra_price > 0 AND p.deleted_at IS NULL) AS priced '
      'FROM modifier_items i JOIN modifier_groups g ON g.id = i.group_id '
      'WHERE i.$column IN (${List.filled(values.length, '?').join(', ')})',
      variables: values,
    ).get();
    return [
      for (final r in rows)
        if (r.data['global_id'] case final String gid)
          (
            id: r.data['id'] as int,
            groupName: '${r.data['group_name']}',
            // كقاعدة `modifiersOf`: مجموعةٌ لا سعرَ فيها خياراتٌ لا إضافات.
            isOption: const {'option', 'removal'}
                    .contains(r.data['group_type']) ||
                r.data['priced'] == 0,
            addOn: LineAddOn(
              groupGid: '${r.data['group_gid'] ?? ''}',
              itemGid: gid,
              name: '${r.data['name']}',
              price: r.data['group_type'] == 'removal'
                  ? 0
                  : (r.data['extra_price'] as num).toDouble(),
            ),
          ),
    ];
  }

  /// إضافاتُ هذه القاعدة بمعرّفاتها العامّة، بأسمائها وأسعارها الآن.
  Future<Map<String, LineAddOn>> addOnsByGid(Set<String> gids) async => {
        for (final r in await _addOnRows(
            'global_id', [for (final g in gids) Variable.withString(g)]))
          r.addOn.itemGid: r.addOn,
      };

  /// تكوينُ سطرٍ أُضيفت إليه [modifiers]، بأسمائها وأسعارها كما على السطر.
  /// `null` بلا إضافات، أو إن لم تُعرَف إحداها: تكوينٌ ناقصٌ أسوأ من غيابه.
  Future<LineConfig?> lineConfigOf(List<SelectedModifier> modifiers) async {
    if (modifiers.isEmpty) return null;
    final rows = {
      for (final r in await _addOnRows('id',
          [for (final id in {for (final m in modifiers) m.itemId}) Variable.withInt(id)]))
        r.id: r.addOn,
    };
    if (modifiers.any((m) => !rows.containsKey(m.itemId))) return null;
    return LineConfig(addOns: [
      for (final m in modifiers)
        LineAddOn(
          groupGid: rows[m.itemId]!.groupGid,
          itemGid: rows[m.itemId]!.itemGid,
          name: m.itemName,
          price: m.extraPrice,
          level: m.quantityLevel.code,
        ),
    ]);
  }

  /// عكسُ [lineConfigOf]: إضافاتُ السطر المحفوظ بسعرها ساعةَ الطلب، لا بسعر
  /// البطاقة الآن. `null` إن جُهلت إحداها.
  Future<List<SelectedModifier>?> modifiersOfConfig(LineConfig config) async {
    if (config.addOns.isEmpty) return const [];
    final rows = {
      for (final r in await _addOnRows('global_id', [
        for (final gid in {for (final a in config.addOns) a.itemGid})
          Variable.withString(gid),
      ]))
        r.addOn.itemGid: r,
    };
    if (config.addOns.any((a) => !rows.containsKey(a.itemGid))) return null;
    return [
      for (final a in config.addOns)
        for (var n = 0; n < a.quantity.round(); n++)
          SelectedModifier(
            itemId: rows[a.itemGid]!.id,
            itemName: a.name,
            groupName: rows[a.itemGid]!.groupName,
            extraPrice: a.price,
            isOption: rows[a.itemGid]!.isOption,
            quantityLevel: OptionQuantityLevelX.fromCode(a.level),
          ),
    ];
  }

  /// تكوينُ سطر السلّة كما يُحفظ على الفاتورة: إضافاتُه، واختياراتُ وجبته.
  Future<String?> soldConfigOf(CartItemEntity item) async {
    final addOns = await lineConfigOf(item.modifiers);
    final combo = item.combo;
    if (combo == null) return addOns?.encode();
    return LineConfig(
      addOns: addOns?.addOns ?? const [],
      combo: [for (final p in combo.portions) p.toJson()],
    ).encode();
  }

  /// سطورُ فاتورةٍ ومعها تكوينُ [items] ومصدرُ سعرها، بالترتيب نفسِه، وكلُّ
  /// مكوّنِ وجبةٍ مربوطٌ بأبيه في الفاتورة [invoiceGid].
  Future<List<SalesInvoiceItemsCompanion>> withSoldConfig(
      List<SalesInvoiceItemsCompanion> lines, List<CartItemEntity> items,
      {String? invoiceGid}) async {
    assert(lines.length == items.length);
    // سعرُ الطقم من العرض لا من قائمة، ولو كان الصنفُ على قائمة.
    final offerIds = {for (final i in items) ?i.offerId};
    final sets = {
      if (offerIds.isNotEmpty)
        for (final o in await (select(offers)..where((o) => o.id.isIn(offerIds)))
            .get())
          if (!isLineDiscountOffer(o)) o.id,
    };
    final meals = comboLineGids(items, invoiceGid);
    return [
      for (final (index, line) in lines.indexed)
        line.copyWith(
          configJson: Value.absentIfNull(await soldConfigOf(items[index])),
          offerId: Value.absentIfNull(items[index].offerId),
          priceListId: Value.absentIfNull(sets.contains(items[index].offerId)
              ? null
              : items[index].priceListId),
          globalId: items[index].combo == null
              ? line.globalId
              : Value(meals.own[index]),
          parentLineGlobalId: Value.absentIfNull(meals.parent[index]),
        ),
    ];
  }
}

/// هويّةُ كلِّ سطرِ وجبةٍ، وأبُ كلِّ مكوّنٍ تحته. هويّةُ الأب كهويّة أيِّ سطرٍ من
/// هويّة الفاتورة، فيشتقّها الرئيسي نفسَها.
({Map<int, String> own, Map<int, String> parent}) comboLineGids(
    List<CartItemEntity> items, String? invoiceGid) {
  final own = <int, String>{};
  final parent = <int, String>{};
  String? meal;
  for (final (index, item) in items.indexed) {
    if (item.combo != null) {
      meal = own[index] = invoiceGid == null || invoiceGid.isEmpty
          ? UuidV7.generate()
          : saleLineGlobalId(invoiceGid, index);
    } else if (item.comboPortion && meal != null) {
      parent[index] = meal;
    } else {
      meal = null;
    }
  }
  return (own: own, parent: parent);
}
