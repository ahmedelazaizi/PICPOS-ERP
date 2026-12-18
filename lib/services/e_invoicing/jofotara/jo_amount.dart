// مبلغ الفوترة الأردنية (JoFotara): عشري ثابت بتسع خانات، بلا `double`.
//
// الدليل الرسمي v1.5 (ص18-19 وغيرها): «يمكن التقريب لغاية (3) خانات عشرية
// وبحد أعلى (9) خانات عشرية بحيث أن الفرق يكون أقل من أو يساوي (0.001)».
// لذلك تُحفظ كل قيمة عدداً صحيحاً (BigInt) مضروباً في 10^9، فيكون الجمع والطرح
// دقيقين، ويقع التقريب في موضعين معلنين فقط:
//  1. بعد كل ضرب/نسبة/قسمة إلى تسع خانات.
//  2. عند الكتابة [toXml] (ثلاث منازل افتراضياً).
// قاعدة التقريب: نصف بعيداً عن الصفر. [لم يرد في الدليل] ما تستعمله البوابة؛
// الدليل لا يحدد الطريقة، فنُبقيها في [_roundDiv] وحدها كي يسهل تبديلها.
library;

/// قيمة غير قابلة للتغيير. القراءة تقبل `116` و`116.000` و`-1.5`.
final class JoAmount implements Comparable<JoAmount> {
  const JoAmount._(this._units);

  /// أقصى عدد خانات عشرية يسمح به الدليل.
  static const int scale = 9;

  static final BigInt _factor = BigInt.from(1000000000);
  static final BigInt _hundred = BigInt.from(100);

  static final JoAmount zero = JoAmount._(BigInt.zero);

  final BigInt _units;

  /// من نص عشري؛ ما زاد على تسع خانات يُقرَّب (نصف بعيداً عن الصفر).
  factory JoAmount.parse(String text) {
    final m = RegExp(r'^([+-]?)(\d+)(?:\.(\d*))?$').firstMatch(text.trim());
    if (m == null) throw FormatException('مبلغ غير صالح', text);
    final frac = m.group(3) ?? '';
    final padded = frac.length >= scale
        ? frac.substring(0, scale)
        : frac.padRight(scale, '0');
    var units = BigInt.parse(m.group(2)!) * _factor + BigInt.parse(padded);
    if (frac.length > scale && frac.codeUnitAt(scale) >= 0x35) {
      units += BigInt.one;
    }
    return JoAmount._(m.group(1) == '-' ? -units : units);
  }

  /// من عدد صحيح.
  factory JoAmount.fromInt(int value) => JoAmount._(BigInt.from(value) * _factor);

  /// للحدّ مع محرك PicPos فقط (قيمه `double`): عبر عشر خانات نصية ثابتة
  /// فيسقط ضجيج التمثيل (`0.1 + 0.2`). لا يُستعمل داخل أي حساب تراكمي.
  factory JoAmount.fromDouble(double value) {
    if (value.isNaN || value.isInfinite || value.abs() >= 1e12) {
      throw ArgumentError.value(value, 'value', 'قيمة خارج المدى');
    }
    return JoAmount.parse(value.toStringAsFixed(10));
  }

  bool get isZero => _units == BigInt.zero;
  bool get isNegative => _units.isNegative;

  JoAmount operator +(JoAmount o) => JoAmount._(_units + o._units);
  JoAmount operator -(JoAmount o) => JoAmount._(_units - o._units);
  JoAmount operator -() => JoAmount._(-_units);

  /// ضرب بتقريب واحد إلى تسع خانات.
  JoAmount operator *(JoAmount o) =>
      JoAmount._(_roundDiv(_units * o._units, _factor));

  /// `this × (ratePercent / 100)` بتقريب واحد إلى تسع خانات.
  JoAmount pct(JoAmount ratePercent) =>
      JoAmount._(_roundDiv(_units * ratePercent._units, _factor * _hundred));

  /// السعر قبل الضريبة من سعر شامل: `this × 100 / (100 + rate)` بتقريب واحد.
  /// (الملحق §2.8: الأسعار الشاملة عند الكاشير تُحوَّل قبل الإرسال.)
  JoAmount exclusiveOf(JoAmount ratePercent) => JoAmount._(_roundDiv(
      _units * _hundred * _factor, (_hundred * _factor) + ratePercent._units));

  bool operator >(JoAmount o) => _units > o._units;
  bool operator <(JoAmount o) => _units < o._units;
  bool operator >=(JoAmount o) => _units >= o._units;
  bool operator <=(JoAmount o) => _units <= o._units;

  @override
  int compareTo(JoAmount other) => _units.compareTo(other._units);

  @override
  bool operator ==(Object other) => other is JoAmount && other._units == _units;

  @override
  int get hashCode => _units.hashCode;

  /// الكتابة في XML: [places] من 1 إلى 9 (ثلاث افتراضياً)، نصف بعيداً عن الصفر.
  String toXml({int places = 3}) {
    if (places < 1 || places > scale) {
      throw RangeError.range(places, 1, scale, 'places');
    }
    final drop = BigInt.from(10).pow(scale - places);
    final r = _roundDiv(_units.abs(), drop);
    final unit = BigInt.from(10).pow(places);
    final whole = r ~/ unit;
    final frac = (r % unit).toString().padLeft(places, '0');
    final body = '$whole.$frac';
    return (_units.isNegative && r != BigInt.zero) ? '-$body' : body;
  }

  /// هل الفرق عن [other] أقل من أو يساوي [tol] (الافتراضي 0.001 كما في الدليل).
  bool within(JoAmount other, {String tol = '0.001'}) {
    final t = JoAmount.parse(tol)._units;
    return (_units - other._units).abs() <= t;
  }

  @override
  String toString() => toXml(places: scale);

  /// قسمة بتقريب نصف بعيداً عن الصفر؛ المقسوم عليه موجب.
  static BigInt _roundDiv(BigInt n, BigInt d) {
    final a = n.abs();
    var q = a ~/ d;
    if ((a - q * d) * BigInt.two >= d) q += BigInt.one;
    return n.isNegative ? -q : q;
  }
}
