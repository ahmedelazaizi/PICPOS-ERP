/// آلية اعتماد البطاقات (م-ح-46): بصمة النص القانونية، سياسة البطاقة عالية
/// المخاطرة غير الموقَّعة، ونص الحياد، وقراءة سجل الاعتماد.
///
/// القاعدة: بطاقة `withheld` لا تُعرض أبداً. بطاقة `risk: high` تُعرض ما لم
/// تكن سياسة [UnsignedHighRiskPolicy.neutral] فعّالة وتفتقر إلى توقيع صالح
/// (سجل `signed` وبصمته تطابق نصها الحالي). تغيير حرف في نص موقَّع يُبطل
/// توقيعه. السجل ملف بيانات ينقله `tool/gen_assistant_kb.dart` إلى
/// `kb.json` (حقل `signoff`)، فلا يقرأ المحرك ملفات.
library;

import 'dart:convert';

import 'kb_card.dart';
import 'sha256.dart';

/// ما يُفعل بالبطاقة `risk: high` التي لا توقيع صالحاً لها.
enum UnsignedHighRiskPolicy {
  /// تُعرض مع سطر التنبيه الحالي (السلوك السابق).
  warn,

  /// تُحجب ويُعاد [kWithheldNeutralText].
  neutral,
}

/// الافتراضي الآن `warn` كي لا يتعطل المساعد كله قبل اكتمال التوقيعات؛ يصير
/// `neutral` عند التسليم بعد أن يصفَّر عدد البطاقات عالية المخاطرة غير
/// الموقَّعة (يعدّه اختبار `assistant_signoff_test`). لا يُغيَّر بلا قرار.
const UnsignedHighRiskPolicy kUnsignedHighRiskPolicy =
    UnsignedHighRiskPolicy.warn;

/// الجواب الثابت لكل بطاقة محجوبة: لا يذكر شيئاً من محتواها.
const String kWithheldNeutralText =
    'لم يُعتمد شرح هذا الموضوع بعد. راجع المحاسب أو مدير النظام.';

/// الجهة الموقِّعة الوحيدة المقبولة في السجل (جهة لا اسم فرد).
const String kSignoffAuthority = 'المحاسب';

/// بصمة النص القانونية (SHA-256 سداسية صغيرة) لحقول `title` و`body` و`steps`.
///
/// الصيغة مثبتة ولا تتغير مع تنسيق JSON: النص المدخل إلى SHA-256 هو UTF-8
/// للآتي بالترتيب، وكل حقل نصي يُكتب `وسم + مسافة + عدد بايتات UTF-8 +
/// سطر جديد + النص + سطر جديد`:
/// `picpos.kb.signoff.v1\n` ثم `title` ثم `body` ثم `steps <العدد>\n` ثم كل
/// خطوة بوسم `step` بترتيبها. لا تطبيع ولا قصّ: أي حرف يتغير تتغير البصمة.
/// تغيير هذه الصيغة يُبطل كل التوقيعات؛ يحرسها اختبار البصمة الذهبي.
String kbTextSha256(String title, String body, List<String> steps) {
  final b = StringBuffer('picpos.kb.signoff.v1\n');
  void put(String tag, String s) {
    b.write('$tag ${utf8.encode(s).length}\n$s\n');
  }

  put('title', title);
  put('body', body);
  b.write('steps ${steps.length}\n');
  for (final s in steps) {
    put('step', s);
  }
  return sha256Hex(utf8.encode(b.toString()));
}

/// بصمة النص الحالي للبطاقة.
String kbCardTextSha256(KbCard c) => kbTextSha256(c.title, c.body, c.steps);

/// بطاقة قرر المحاسب حجبها.
bool kbIsWithheld(KbCard c) => c.signoff?.status == KbSignoffStatus.withheld;

/// توقيع صالح: سجل `signed` وبصمته تطابق النص الحالي حرفاً بحرف.
bool kbHasValidSignoff(KbCard c) {
  final s = c.signoff;
  return s != null &&
      s.status == KbSignoffStatus.signed &&
      s.textSha256 == kbCardTextSha256(c);
}

/// موقَّعة سابقاً لكن النص تغيّر بعدها (يلزم توقيع جديد).
bool kbSignoffIsStale(KbCard c) =>
    c.signoff?.status == KbSignoffStatus.signed && !kbHasValidSignoff(c);

/// هل تُحجب [c] تحت [policy]؟
bool kbIsBlocked(KbCard c, UnsignedHighRiskPolicy policy) {
  if (kbIsWithheld(c)) return true;
  return policy == UnsignedHighRiskPolicy.neutral &&
      c.risk == KbRisk.high &&
      !kbHasValidSignoff(c);
}

/// يحلّل ملف السجل: كائن `{ "<معرّف>": {status, ...} }`؛ المفتاح `_comment`
/// (نص) مسموح للتوثيق. يرفض الجهة غير [kSignoffAuthority].
Map<String, KbSignoff> parseSignoffRegistry(String text) {
  final Object? json;
  try {
    json = jsonDecode(text);
  } on FormatException catch (e) {
    throw KbFormatException('signoffs.json is not valid JSON: ${e.message}');
  }
  if (json is! Map) {
    throw KbFormatException('signoffs.json must be an object');
  }
  final out = <String, KbSignoff>{};
  for (final e in json.entries) {
    final id = e.key;
    if (id is! String) throw KbFormatException('signoffs.json: bad key');
    if (id == '_comment') continue;
    final s = KbSignoff.fromJson(e.value, id);
    if (s.signedBy != kSignoffAuthority) {
      throw KbFormatException(
          'signoff of $id: signed_by must be "$kSignoffAuthority"');
    }
    out[id] = s;
  }
  return out;
}
