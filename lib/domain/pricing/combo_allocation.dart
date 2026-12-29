// توزيعُ سعر الوجبة على مكوّناتها (مخطط 203 · الأثر 4-ج). خالصٌ: لا قاعدةَ ولا
// واجهة.
//
// السطرُ الأبُ بصفر، وكلُّ مكوّنٍ سطرٌ يحمل حصّتَه وضريبتَه، فيعمل محرّكُ
// الضريبة والخصم والمخزون والمرتجع القائم.
import '../../core/constants/app_constants.dart';

double get _scale {
  var scale = 1.0;
  for (var i = 0; i < AppConstants.decimalPlaces; i++) {
    scale *= 10;
  }
  return scale;
}

int _units(double money) => (money * _scale).round();

/// حصصُ [package] على [weights] (سعرُ مفرق المكوّن × كميّته): تُقرَّب للأسفل
/// والباقي لأكبر كسرٍ ثم للأسبق. أوزانٌ كلُّها صفرٌ تُقسَّم بالتساوي.
List<double> allocateCombo(double package, List<double> weights) {
  if (weights.isEmpty) return const [];
  final sum = weights.fold<double>(0, (s, w) => s + w);
  final used = sum > 0 ? weights : List<double>.filled(weights.length, 1);
  final of = sum > 0 ? sum : weights.length.toDouble();
  final total = _units(package);
  final exact = [for (final w in used) total * w / of];
  final shares = [for (final e in exact) (e + 1e-6).floor()];
  final order = [for (var i = 0; i < shares.length; i++) i]..sort((a, b) {
      final diff = (exact[b] - shares[b]) - (exact[a] - shares[a]);
      return diff.abs() < 1e-6 ? a - b : (diff > 0 ? 1 : -1);
    });
  var left = total - shares.fold<int>(0, (s, v) => s + v);
  for (final i in order) {
    if (left <= 0) break;
    shares[i]++;
    left--;
  }
  return [for (final s in shares) s / _scale];
}

/// مكوّنٌ مختارٌ في وجبةٍ واحدة.
class ComboPortion {
  const ComboPortion({
    required this.groupGid,
    required this.itemGid,
    required this.name,
    required this.productId,
    required this.quantity,
    required this.extra,
    required this.share,
    required this.taxRate,
    required this.taxExempt,
    this.weight = 0,
  });

  final String groupGid;
  final String itemGid;
  final String name;
  final int productId;

  /// بوحدة المكوّن الأساسية.
  final double quantity;

  /// `extra_price` البديل؛ داخلٌ في [share].
  final double extra;

  /// حصّةُ المكوّن من سعر الوجبة الواحدة، ومعها [extra].
  final double share;
  final double taxRate;
  final bool taxExempt;

  /// وزنُه في التوزيع: سعرُ مفرقه × كميّته.
  final double weight;

  ComboPortion withShare(double share) => ComboPortion(
        groupGid: groupGid,
        itemGid: itemGid,
        name: name,
        productId: productId,
        quantity: quantity,
        extra: extra,
        share: share,
        taxRate: taxRate,
        taxExempt: taxExempt,
        weight: weight,
      );

  /// بندُ `config_json.combo`. [priced] لسطر الطاولة وحدَه: حصّتُه وضريبتُه،
  /// وبهما يُحسب إجماليُّ الطلب كما ستُحسب فاتورتُه.
  Map<String, Object?> toJson({bool priced = false}) => {
        'g': groupGid,
        'i': itemGid,
        'n': name,
        'q': quantity,
        'x': extra,
        if (priced) 's': share,
        if (priced) 't': taxRate,
        if (priced && taxExempt) 'e': true,
      };
}

/// وجبةٌ واحدة: سعرُها بإضافات بدائلها، ومكوّناتُها بحصصها.
class ComboMeal {
  const ComboMeal(this.price, this.portions);
  final double price;
  final List<ComboPortion> portions;

  double get extras => portions.fold<double>(0, (s, p) => s + p.extra);

  List<String> get choices => [for (final p in portions) p.itemGid];

  /// الوجبةُ نفسُها بسعر [price]، ولا ينزل عن إضافات بدائلها.
  ComboMeal at(double price) {
    final package = price < extras ? 0.0 : price - extras;
    final shares = allocateCombo(package, [for (final p in portions) p.weight]);
    return ComboMeal(((package + extras) * 1e6).round() / 1e6, [
      for (final (index, p) in portions.indexed)
        p.withShare(((shares[index] + p.extra) * 1e6).round() / 1e6),
    ]);
  }
}

/// معرّفاتُ البنود المختارة في `config_json.combo` كما وصلت.
List<String> comboChoicesOf(List<Object?> combo) => [
      for (final c in combo)
        if (c is Map && c['i'] is String) c['i'] as String,
    ];
