// أرقامُ مستند ETA — عشريٌّ ثابتٌ بخمس خانات، لا `double`.
//
// ═══ لماذا ═══
//
// الدليلُ الرسميّ يسمح بخمس خانات عشريّة، ومعادلاتُ التحقّق في البوّابة
// (`/document-validation-rules/`) تُقارن المجاميعَ بما أُرسل. و`double`
// يُراكم خطأَ التمثيل (0.1 + 0.2)، فتنجرف مجاميعُ الفاتورة عن مجاميع سطورها.
// هنا كلُّ قيمةٍ عددٌ صحيحٌ مضروبٌ في 10^5 (BigInt)، فالجمعُ والطرحُ **دقيقان**،
// والتقريبُ يحدث في موضعٍ واحدٍ معلَن.
//
// ═══ قاعدةُ التقريب (موثَّقة) ═══
//
// **نصفٌ بعيداً عن الصفر** (half away from zero) عند كلِّ ضربٍ أو نسبةٍ أو
// تحويلٍ من `double`/نصٍّ فيه أكثرُ من خمس خانات. ‏[لم يُؤكَّد رسمياً] أنّ
// البوّابةَ تستعمل القاعدةَ نفسها؛ الدليلُ ينصّ فقط على «خمس خانات». وهي
// القاعدةُ الأشيعُ في أنظمة الفوترة، وتُغيَّر في [_roundDiv] وحدَه.
//
// ═══ شكلُ النصّ ═══
//
// القيمةُ تُكتب بأقلّ نصٍّ: `114` · `0.5` · `4.44444` (بلا أصفارٍ زائدة). ولا
// يهمّ هذا الشكلُ للتوقيع ما دام **النصُّ المسلسَلُ هو النصُّ المُرسَل نفسُه**
// (انظر `EtaCanonicalSerializer`)، لأنّ التسلسلَ يأخذ القيمةَ كما هي حرفيّاً.
library;

/// قيمةٌ رقميّةٌ تدخل JSON كما هي (نصُّها الحرفيّ).
abstract interface class EtaJsonNumber {
  /// النصُّ الذي يُكتب في JSON ويدخل التسلسلَ القانونيّ حرفاً بحرف.
  String get literal;
}

/// رقمٌ قُرئ من JSON موجود: يحفظ نصَّه الأصليّ (`10.50` ≠ `10.5`).
class EtaRawNumber implements EtaJsonNumber {
  const EtaRawNumber(this.literal);

  @override
  final String literal;

  @override
  String toString() => literal;
}

/// عشريٌّ ثابتٌ بخمس خانات.
class EtaDecimal implements EtaJsonNumber, Comparable<EtaDecimal> {
  const EtaDecimal._(this._units);

  /// عددُ الخانات العشريّة المسموحة رسميّاً.
  static const int scale = 5;

  static final BigInt _one = BigInt.one;
  static final BigInt _factor = BigInt.from(100000);

  static final EtaDecimal zero = EtaDecimal._(BigInt.zero);

  final BigInt _units;

  /// من عددٍ صحيح.
  factory EtaDecimal.fromInt(int value) =>
      EtaDecimal._(BigInt.from(value) * _factor);

  /// من نصٍّ عشريٍّ (`-12.3456789`)؛ ما زاد على خمس خانات يُقرَّب.
  factory EtaDecimal.parse(String text) {
    final m = RegExp(r'^(-?)(\d+)(?:\.(\d+))?$').firstMatch(text.trim());
    if (m == null) {
      throw FormatException('رقمٌ عشريٌّ غير صالح', text);
    }
    final neg = m.group(1) == '-';
    final intPart = BigInt.parse(m.group(2)!);
    final frac = m.group(3) ?? '';
    final padded = frac.length >= scale
        ? frac.substring(0, scale)
        : frac.padRight(scale, '0');
    var units = intPart * _factor + BigInt.parse(padded);
    if (frac.length > scale && frac.codeUnitAt(scale) >= 0x35) {
      units += _one; // الخانةُ السادسةُ ≥ 5 ⇒ تقريبٌ لأعلى (بالقيمة المطلقة).
    }
    return EtaDecimal._(neg ? -units : units);
  }

  /// من `double`: عبر عشر خانات ثابتةٍ ثمّ تقريبٍ إلى خمس، فيُسقَط ضجيجُ
  /// التمثيل (`114.00000000000001` ⇒ `114`).
  factory EtaDecimal.fromDouble(double value) {
    if (value.isNaN || value.isInfinite || value.abs() >= 1e15) {
      throw ArgumentError.value(value, 'value', 'قيمةٌ خارج المدى');
    }
    return EtaDecimal.parse(value.toStringAsFixed(10));
  }

  bool get isZero => _units == BigInt.zero;
  bool get isNegative => _units.isNegative;

  EtaDecimal operator +(EtaDecimal o) => EtaDecimal._(_units + o._units);
  EtaDecimal operator -(EtaDecimal o) => EtaDecimal._(_units - o._units);

  /// ضربٌ بتقريبٍ واحدٍ إلى خمس خانات.
  EtaDecimal operator *(EtaDecimal o) =>
      EtaDecimal._(_roundDiv(_units * o._units, _factor));

  /// `this × (percent / 100)` بتقريبٍ واحد — نسبةُ ضريبةٍ أو خصم.
  EtaDecimal percent(EtaDecimal percent) => EtaDecimal._(
      _roundDiv(_units * percent._units, _factor * BigInt.from(100)));

  bool operator >(EtaDecimal o) => _units > o._units;
  bool operator <(EtaDecimal o) => _units < o._units;
  bool operator >=(EtaDecimal o) => _units >= o._units;
  bool operator <=(EtaDecimal o) => _units <= o._units;

  @override
  int compareTo(EtaDecimal other) => _units.compareTo(other._units);

  @override
  bool operator ==(Object other) => other is EtaDecimal && other._units == _units;

  @override
  int get hashCode => _units.hashCode;

  @override
  String get literal {
    final abs = _units.abs();
    final whole = abs ~/ _factor;
    final frac = (abs % _factor).toString().padLeft(scale, '0');
    final trimmed = frac.replaceFirst(RegExp(r'0+$'), '');
    final body = trimmed.isEmpty ? '$whole' : '$whole.$trimmed';
    return _units.isNegative ? '-$body' : body;
  }

  @override
  String toString() => literal;

  /// قسمةٌ بتقريب نصفٍ بعيداً عن الصفر (المقسومُ عليه موجب).
  static BigInt _roundDiv(BigInt n, BigInt d) {
    final a = n.abs();
    var q = a ~/ d;
    if ((a - q * d) * BigInt.two >= d) q += _one;
    return n.isNegative ? -q : q;
  }
}
