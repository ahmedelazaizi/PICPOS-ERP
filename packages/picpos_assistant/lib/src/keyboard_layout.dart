/// تصحيح الكتابة بلوحة مفاتيح خاطئة: سؤال عربي كُتب والمستخدم على لوحة
/// إنجليزية («at pshf uldg kr]d» = «شف حساب عميل نقدي»). دالة نقية: تحوّل
/// الحروف بخريطة لوحة المفاتيح العربية القياسية (101)، وتقبل الناتج فقط إن
/// بدا كلاماً عربياً حقيقياً بحسب [isKnownWord] (كلمات فهرس البطاقات).
library;

import 'arabic_text.dart';

/// اللاتينية ← العربية بتخطيط لوحة المفاتيح العربية القياسية.
const Map<String, String> kQwertyToArabic = <String, String>{
  'q': 'ض', 'w': 'ص', 'e': 'ث', 'r': 'ق', 't': 'ف', 'y': 'غ', 'u': 'ع',
  'i': 'ه', 'o': 'خ', 'p': 'ح', '[': 'ج', ']': 'د',
  'a': 'ش', 's': 'س', 'd': 'ي', 'f': 'ب', 'g': 'ل', 'h': 'ا', 'j': 'ت',
  'k': 'ن', 'l': 'م', ';': 'ك', "'": 'ط',
  'z': 'ئ', 'x': 'ء', 'c': 'ؤ', 'v': 'ر', 'b': 'لا', 'n': 'ى', 'm': 'ة',
  ',': 'و', '.': 'ز', '/': 'ظ', '`': 'ذ',
};

/// حروف تُكتب على مفاتيح الترقيم وقد تكون علامة ترقيم عادية في آخر الكلمة.
const String _trailingPunctKeys = ";',./";

final RegExp _latinLetter = RegExp('[A-Za-z]');
final RegExp _arabicLetter = RegExp('[\u0621-\u064A]');

String _convert(String word) {
  final b = StringBuffer();
  for (final r in word.toLowerCase().split('')) {
    b.write(kQwertyToArabic[r] ?? r);
  }
  return b.toString();
}

/// يحوّل [question] إلى العربية إن كان لاتينياً تقريباً وبدا ناتجه كلاماً عربياً
/// معروفاً، وإلا null (السؤال عادي ولا يُمسّ).
///
/// الشروط: لا حروف عربية أصلاً (أو أقل من 10% من الحروف)، ثلاثة حروف لاتينية
/// فأكثر، وكلمة واحدة على الأقل من ثلاثة أحرف فأكثر معروفة، ونصف الكلمات
/// المحوَّلة فأكثر معروفة. علامة آخر الكلمة (`; ' , . /`) إن جعلت الكلمة
/// مجهولة وكانت الكلمة بدونها معروفة عُدّت ترقيماً لا حرفاً.
String? fixKeyboardLayout(String question, bool Function(String word) isKnownWord) {
  final latin = _latinLetter.allMatches(question).length;
  final arabic = _arabicLetter.allMatches(question).length;
  if (latin < 3 || arabic * 10 > latin + arabic) return null;

  final words = question.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
  final out = <String>[];
  var known = 0;
  var longKnown = 0;
  var counted = 0;
  for (final w in words) {
    if (!_latinLetter.hasMatch(w) && !RegExp('[\\[\\];\',./`]').hasMatch(w)) {
      out.add(w); // أرقام ونحوها كما هي
      continue;
    }
    var conv = _convert(w);
    var ok = _wordKnown(conv, isKnownWord);
    if (!ok && w.length > 1 && _trailingPunctKeys.contains(w[w.length - 1])) {
      final cut = _convert(w.substring(0, w.length - 1));
      if (_wordKnown(cut, isKnownWord)) {
        conv = cut;
        ok = true;
      }
    }
    counted++;
    if (ok) {
      known++;
      if (conv.length >= 3) longKnown++;
    }
    out.add(conv);
  }
  if (counted == 0 || longKnown == 0 || known * 2 < counted) return null;
  return out.join(' ');
}

bool _wordKnown(String converted, bool Function(String) isKnownWord) {
  final n = normalizeArabic(converted);
  return n.isNotEmpty && isArabicToken(n) && isKnownWord(n);
}
