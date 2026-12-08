// التسلسلُ القانونيُّ الرسميّ لمستند ETA — الخوارزميّةُ حرفيّاً.
//
// المصدر: https://sdk.invoicing.eta.gov.eg/document-serialization-approach/
// والتوقيع: https://sdk.invoicing.eta.gov.eg/signature-creation/
//
// القواعدُ كما في الصفحة (JSON):
//  1. يُعالَج المستندُ تكراراً من جذره (جذرُ المستند لا مصفوفةُ `documents`).
//  2. كلُّ اسمِ حقلٍ يُحوَّل إلى حروفٍ كبيرةٍ **بلا ثقافة** (invariant).
//  3. قيمُ الحقول تؤخذ **بلا أيّ معالجة** كما هي في المستند: `0.0` تبقى `0.0`.
//  4. كلُّ اسمِ حقلٍ وكلُّ قيمةٍ بسيطةٍ (غيرِ كائن) يُحاط بعلامتَي تنصيص `"`.
//  5. المصفوفةُ: اسمُها مرّةً، ثمّ **كلُّ عنصرٍ يُسبَق باسم المصفوفة**.
//     (`"TAXABLEITEMS""TAXABLEITEMS"<عنصر1>"TAXABLEITEMS"<عنصر2>`)
//  6. لا يُرتَّب شيءٌ: ترتيبُ الحقول كما في المستند.
//  7. النتيجةُ تُرمَّز UTF-8 ثمّ تُهشَّر SHA-256 ثمّ يُوقَّع الهشُ.
//
// ⚠️ `signatures` **لا تدخل** تسلسلَ توقيع المُصدِر (النوع `I`): «الموقَّعُ هو
// المستندُ كلُّه ما عدا قسمَ التوقيع» (صفحة Invoice v1.0 › Signature Creation).
//
// هذا الملفُّ **خالصٌ**: لا شبكةَ ولا قاعدةَ ولا توقيع. والأرقامُ تدخل بنصِّها
// الحرفيّ ([EtaJsonNumber.literal]) — فلا يجوز تمريرُ `double` (يُرفَض).
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;

import 'eta_decimal.dart';
import 'eta_json.dart';

/// مُسلسِلُ ETA القانونيّ.
abstract final class EtaCanonicalSerializer {
  /// اسمُ حقل التوقيعات في جذر المستند — يُستثنى من التسلسل.
  static const String signaturesField = 'signatures';

  /// النصُّ المسلسَلُ لمستندٍ (شجرةٌ من [EtaJson]/البنّاء).
  ///
  /// [excludeSignatures] = `true` (الافتراضيّ): يُسقِط `signatures` من **الجذر**
  /// فقط، فيُعطي النصَّ نفسَه سواءٌ أُعطي المستندُ قبل التوقيع أو بعده.
  static String serialize(
    Map<String, Object?> document, {
    bool excludeSignatures = true,
  }) {
    final b = StringBuffer();
    _object(b, document, root: excludeSignatures);
    return b.toString();
  }

  /// بايتاتُ UTF-8 التي تُهشَّر SHA-256 (وهي ما يُمرَّر إلى `EtaSigner`).
  static Uint8List canonicalBytes(
    Map<String, Object?> document, {
    bool excludeSignatures = true,
  }) =>
      Uint8List.fromList(
          utf8.encode(serialize(document, excludeSignatures: excludeSignatures)));

  /// SHA-256 للبايتات بصيغة hex صغيرة (32 بايت = 64 خانة).
  static String sha256Hex(List<int> bytes) => crypto.sha256.convert(bytes).toString();

  /// التسلسلُ من نصِّ JSON مستندٍ — يحفظ نصَّ الأرقام الأصليّ.
  static String serializeJsonText(String json, {bool excludeSignatures = true}) {
    final tree = EtaJson.parse(json);
    if (tree is! Map<String, Object?>) {
      throw const FormatException('جذرُ المستند يجب أن يكون كائناً');
    }
    return serialize(tree, excludeSignatures: excludeSignatures);
  }

  static void _object(StringBuffer b, Map<Object?, Object?> map,
      {bool root = false}) {
    map.forEach((rawKey, value) {
      final key = rawKey as String;
      if (root && key.toLowerCase() == signaturesField) return;
      final name = '"${key.toUpperCase()}"';
      b.write(name);
      if (value is List) {
        for (final element in value) {
          b.write(name); // كلُّ عنصرٍ يُسبَق باسم المصفوفة.
          _value(b, element);
        }
      } else {
        _value(b, value);
      }
    });
  }

  static void _value(StringBuffer b, Object? v) {
    if (v is Map) {
      _object(b, v);
    } else if (v is List) {
      throw const FormatException('مصفوفةٌ داخل مصفوفةٍ غيرُ موصوفةٍ رسميّاً');
    } else {
      b..write('"')..write(_simple(v))..write('"');
    }
  }

  static String _simple(Object? v) {
    if (v is String) return v;
    if (v is EtaJsonNumber) return v.literal;
    if (v is bool) return v ? 'true' : 'false';
    throw ArgumentError.value(v, 'value',
        'قيمةٌ غيرُ مدعومةٍ في التسلسل — الأرقامُ تُمرَّر EtaDecimal لا double');
  }
}
