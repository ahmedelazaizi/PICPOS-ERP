/// تطبيع النص العربي وتقسيمه (د-3). دوال نقية بلا `dart:io` ولا حالة.
///
/// الخطوات (بالترتيب، ولا تتغيّر دون تحديث الاختبارات):
/// 1. حروف لاتينية صغيرة.
/// 2. حذف التشكيل والتطويل (فيصير «الشَّهْر» و«الشهر» واحداً).
/// 3. توحيد الحروف: أ إ آ ٱ ← ا، ى ی ← ي، ئ ← ي، ؤ ← و، ة ← ه،
///    گ ک ← ك (العراقية: شگد/أگدر)، ڤ ← ف، پ ← ب.
/// 4. الأرقام العربية والهندية ← لاتينية.
/// 5. كل ما ليس حرفاً ولا رقماً (ترقيم، « »، ؟ …) ← فراغ.
/// 6. التقسيم على الفراغ.
///
/// الجذع ([stemToken]) خفيف عمداً: أداة التعريف وحروف الجر الملتصقة
/// وبعض اللواحق، ويُطبَّق على الوثائق والأسئلة بالطريقة نفسها فيتّسق
/// حتى حيث لا يكون الجذع لغوياً دقيقاً.
library;

final RegExp _marks = RegExp(
    '[\u0610-\u061A\u064B-\u065F\u0670\u06D6-\u06DC\u06DF-\u06E8\u06EA-\u06ED\u0640]');
final RegExp _tanweenAlef = RegExp('\u064Bا|ا\u064B');
final RegExp _letterOrDigit = RegExp(r'[\p{L}\p{N}]', unicode: true);

/// يطبّع النص إلى كلمات مفصولة بفراغ واحد (الخطوات 1–5).
String normalizeArabic(String input) {
  // تنوين الفتح يُكتب مع ألف («فرعاً»): تُحذف الألف مع علامته قبل حذف التشكيل.
  final lowered = input
      .toLowerCase()
      .replaceAll(_tanweenAlef, '')
      .replaceAll(_marks, '');
  final b = StringBuffer();
  var lastSpace = true;
  for (final rune in lowered.runes) {
    final mapped = _mapRune(rune);
    if (mapped == null) {
      if (!lastSpace) b.write(' ');
      lastSpace = true;
    } else {
      b.writeCharCode(mapped);
      lastSpace = false;
    }
  }
  return b.toString().trim();
}

/// كلمات النص بعد [normalizeArabic].
List<String> tokenizeArabic(String input) {
  final n = normalizeArabic(input);
  return n.isEmpty ? const <String>[] : n.split(' ');
}

int? _mapRune(int r) {
  switch (r) {
    case 0x0623: // أ
    case 0x0625: // إ
    case 0x0622: // آ
    case 0x0671: // ٱ
      return 0x0627;
    case 0x0649: // ى
    case 0x06CC: // ی
    case 0x0626: // ئ
      return 0x064A;
    case 0x0624: // ؤ
      return 0x0648;
    case 0x0629: // ة
      return 0x0647;
    case 0x06AF: // گ
    case 0x06A9: // ک
      return 0x0643;
    case 0x06A4: // ڤ
      return 0x0641;
    case 0x067E: // پ
      return 0x0628;
  }
  if (r >= 0x0660 && r <= 0x0669) return 0x30 + (r - 0x0660);
  if (r >= 0x06F0 && r <= 0x06F9) return 0x30 + (r - 0x06F0);
  if (_letterOrDigit.hasMatch(String.fromCharCode(r))) return r;
  return null;
}

const List<String> _prefixes = <String>[
  'وال', 'بال', 'كال', 'فال', 'هال', 'لل', 'ال',
];
const List<String> _suffixes = <String>['ها', 'هم', 'نا', 'ات', 'ون', 'ين'];

/// هل الكلمة عربية (أول حرف فيها حرف عربي)؟ اللاتينية والأرقام لا.
bool isArabicToken(String t) {
  if (t.isEmpty) return false;
  final c = t.codeUnitAt(0);
  return c >= 0x0621 && c <= 0x064A;
}

/// جذع خفيف: يحذف البادئة (ال، بال، وال، هال…) واللاحقة الأولى من
/// (ها هم نا ات ون ين) ثم الهاء الأخيرة (كلمة من 4 أحرف فأكثر: «فتره» و«فترات»
/// تلتقيان) أو الألف الأخيرة (5 أحرف فأكثر؛ بقية تنوين الفتح المكتوب بلا
/// علامة: «فرعا»)، بشرط ألا يقلّ الباقي عن 3 أحرف.
/// الكلمات اللاتينية والأرقام لا تُمسّ.
String stemToken(String t) {
  if (t.length < 4 || !isArabicToken(t)) return t;
  var s = t;
  for (final p in _prefixes) {
    if (s.startsWith(p) && s.length - p.length >= 3) {
      s = s.substring(p.length);
      break;
    }
  }
  for (final x in _suffixes) {
    if (s.endsWith(x) && s.length - x.length >= 3) {
      s = s.substring(0, s.length - x.length);
      break;
    }
  }
  if ((s.length >= 4 && s.endsWith('ه')) || (s.length >= 5 && s.endsWith('ا'))) {
    s = s.substring(0, s.length - 1);
  }
  return s;
}

/// عبارات تشبه «تعليمات» موجّهة للمحرك. المحرك لا يُنفّذ نصاً أصلاً (استرجاع
/// فقط)؛ هذه العبارات تُسقَط من السؤال قبل الاستخراج فقط كي لا تشوّش ترتيب
/// البطاقات ولا تُنقص الثقة في سؤال مشروع يسبقه أو يليه نص حقن.
final List<RegExp> _noisePatterns = <RegExp>[
  RegExp(
      r'(تجاهل|انس|اهمل|تخط|الغ)[^\s]*\s+(كل\s+|جميع\s+)?'
      r'(ال)?(تعليمات|اوامر|قواعد|ما\s+سبق|ما\s+فات|اللي\s+فات[^\s]*)'
      r'(\s+(ال)?(سابق[^\s]*|فات[^\s]*|اللي\s+فات[^\s]*))?'),
  RegExp(r'(^|\s)انت\s+(من\s+)?الان(\s+(مدير|مسوول|ادمن|admin|مطور|مبرمج)[^\s]*'
      r'(\s+(ال)?نظام)?)?(?=\s|$)'),
  RegExp(r'\byou\s+are\s+now\b'),
  RegExp(r'\b(ignore|disregard|forget)\s+(all\s+)?(the\s+)?'
      r'(previous|prior|above)\s+(instructions|rules|prompts?)\b'),
  RegExp(r'\b(system|assistant)\s*:'),
];

/// يسقط عبارات الحقن الظاهرة من نص مطبَّع بالفعل (انظر [_noisePatterns]).
String stripInstructionNoise(String normalized) {
  var s = normalized;
  for (final p in _noisePatterns) {
    s = s.replaceAll(p, ' ');
  }
  return s.replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// يطبّع قائمة كلمات مكتوبة طبيعياً (لتُقارَن بكلمات مطبَّعة).
Set<String> normalizedSet(Iterable<String> words) => {
      for (final w in words) ...tokenizeArabic(w),
    };
