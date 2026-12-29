// ما يحمله سطرُ البيع فوق الصنف والسعر والنصّ: وحدتُه ومعاملُها، وتكوينُه
// بمعرّفاته العامّة، ومصدرُ سعره. صيغةُ التكوين هي `config_json` في مخطط 203.
import 'dart:convert';

import '../../core/utils/number_utils.dart';
import 'line_config.dart';

/// حدُّ `config_json`.
const int kLineConfigMaxBytes = 8 * 1024;

/// إضافةٌ على السطر كما كانت ساعةَ البيع: تعديلُ بطاقتها بعده لا يغيّر التاريخ.
class LineAddOn {
  const LineAddOn({
    required this.groupGid,
    required this.itemGid,
    required this.name,
    this.quantity = 1,
    this.price = 0,
    this.level = '',
  });

  final String groupGid;
  final String itemGid;
  final String name;
  final double quantity;
  final double price;

  /// `OptionQuantityLevel.code` (قليل، بدون، كثير)، أو فارغ.
  final String level;

  LineAddOn copyWith({String? groupGid, String? name, double? price}) =>
      LineAddOn(
        groupGid: groupGid ?? this.groupGid,
        itemGid: itemGid,
        name: name ?? this.name,
        quantity: quantity,
        price: price ?? this.price,
        level: level,
      );

  Map<String, Object?> _toJson() => {
        'g': groupGid,
        'i': itemGid,
        'n': name,
        'q': quantity == quantity.roundToDouble() ? quantity.round() : quantity,
        'p': price,
        if (level.isNotEmpty) 'l': level,
      };

  static LineAddOn? _parse(Object? raw) {
    if (raw is! Map || raw['i'] is! String || raw['i'] == '') return null;
    final quantity = raw['q'] ?? 1;
    final price = raw['p'] ?? 0;
    if (quantity is! num || price is! num) return null;
    if (!quantity.isFinite || quantity <= 0 || !price.isFinite) return null;
    return LineAddOn(
      groupGid: '${raw['g'] ?? ''}',
      itemGid: raw['i'] as String,
      name: '${raw['n'] ?? ''}',
      quantity: quantity.toDouble(),
      price: price.toDouble(),
      level: '${raw['l'] ?? ''}',
    );
  }
}

class LineConfig {
  const LineConfig({
    this.addOns = const [],
    this.combo = const [],
    this.basePrice,
  });

  final List<LineAddOn> addOns;

  /// اختياراتُ الكومبو كما وصلت؛ تعبر هنا ولا تُفسَّر.
  final List<Object?> combo;

  /// سعرُ الوحدة قبل الإضافات كما **أقرّه الرئيسي ساعةَ الطلب** (`b`). يُكتب على
  /// سطر الطاولة وحدَه: به يُحصَّل السعرُ المحفوظ وإن تغيّرت البطاقةُ أو انتهى
  /// العرض. لا يُقبل من جهاز، ولا يصل الفاتورة.
  final double? basePrice;

  /// ثمنُ إضافات الوحدة الواحدة.
  double get addOnsPrice => NumberUtils.roundCurrency(
      addOns.fold<double>(0, (sum, a) => sum + a.price * a.quantity));

  /// ما فوق سعر الباقة: الإضافاتُ و`extra_price` البدائل المختارة.
  double get extrasPrice => NumberUtils.roundCurrency(combo.fold<double>(
      addOnsPrice,
      (sum, c) => sum + (c is Map && c['x'] is num ? c['x'] as num : 0)));

  bool get isEmpty => addOns.isEmpty && combo.isEmpty && basePrice == null;

  /// `null`: لا تكوينَ في [raw]، أو ليس بالصيغة أو فوق [kLineConfigMaxBytes].
  static LineConfig? parse(Object? raw) {
    if (raw is! String || raw.isEmpty) return null;
    if (utf8.encode(raw).length > kLineConfigMaxBytes) return null;
    final Object? json;
    try {
      json = jsonDecode(raw);
    } on FormatException {
      return null;
    }
    if (json is! Map) return null;
    final mods = json['mods'] ?? const <Object?>[];
    final combo = json['combo'] ?? const <Object?>[];
    final base = json['b'];
    if (mods is! List || combo is! List || (base != null && base is! num)) {
      return null;
    }
    final addOns = [for (final m in mods) LineAddOn._parse(m)];
    if (addOns.contains(null)) return null;
    return LineConfig(
      addOns: [for (final a in addOns) a!],
      combo: combo,
      basePrice: (base as num?)?.toDouble(),
    );
  }

  /// `null` لتكوينٍ فارغ: سطرٌ عاديّ.
  String? encode() => isEmpty
      ? null
      : jsonEncode({
          'v': 1,
          'b': ?basePrice,
          if (addOns.isNotEmpty) 'mods': [for (final a in addOns) a._toJson()],
          if (combo.isNotEmpty) 'combo': combo,
        });

}

class LineExtras {
  const LineExtras({
    this.unitName,
    this.quantityInBase = 1,
    this.config,
    this.offerId,
    this.priceListId,
  });

  static const plain = LineExtras();

  final String? unitName;

  /// معاملُ الوحدة: كم حبّةً تخرج من المخزون بكلِّ وحدةٍ مباعة.
  final double quantityInBase;

  /// نصُّ `config_json`.
  final String? config;
  final int? offerId;
  final int? priceListId;

  /// وسمُ الوحدة في هويّة السطر؛ فارغٌ للحبّة.
  String get unit => unitTag(unitName, quantityInBase);

  Map<String, dynamic> toJson() => {
        'unitName': ?unitName,
        if (quantityInBase != 1) 'quantityInBase': quantityInBase,
        'config': ?config,
        'offerId': ?offerId,
        'priceListId': ?priceListId,
      };

  /// يرمي [FormatException] على معاملٍ أو تكوينٍ لا يصحّ حفظُه.
  factory LineExtras.fromJson(Map<String, dynamic> m) {
    final factor = m['quantityInBase'] ?? 1;
    if (factor is! num || !factor.isFinite || factor <= 0) {
      throw const FormatException('quantityInBase');
    }
    final config = m['config'];
    if (config != null && LineConfig.parse(config) == null) {
      throw const FormatException('config');
    }
    final unitName = (m['unitName'] as String?)?.trim() ?? '';
    return LineExtras(
      unitName: unitName.isEmpty ? null : unitName,
      quantityInBase: factor.toDouble(),
      config: config as String?,
      offerId: (m['offerId'] as num?)?.toInt(),
      priceListId: (m['priceListId'] as num?)?.toInt(),
    );
  }
}
