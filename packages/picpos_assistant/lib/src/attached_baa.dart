/// «ب» الملتصقة (المضارع الأردني/الشامي «بعمل/برجّع/بعدّل/بحوّل» وحرف الجر
/// «بفاتورة») تُعامَل صيغة وصل: تُحذف مع كلمة معروفة فتصير الكلمة جذعاً أصلياً
/// بوزن كامل لا بديلاً بوزن مخفَّض. قاعدة عامة بلا قائمة أفعال: الشرط أن يكون
/// الباقي كلمة معروفة (في فهرس البطاقات أو معجم الأفعال)، وألا تكون الكلمة
/// نفسها معروفة أو في قائمة الكلمات ذات الباء الأصلية ([kBaaRootWords]).
library;

import 'arabic_text.dart';
import 'dialect_lexicon.dart';

final Set<String> _protected = {
  for (final w in kBaaRootWords) ...tokenizeArabic(w).map(stemToken),
};

/// هل [stem] (جذع) كلمة تبدأ بباء أصلية؟
bool isBaaRootWord(String stem) => _protected.contains(stem);

/// يحذف «ب» الملتصقة من [stem] إن كان الباقي (أو الباقي بعد حرف المضارعة
/// الثاني «بتطبع» ← «طبع») معروفاً ([freq] > 0) وأشيع من الكلمة بصيغتها
/// الملتصقة؛ وإلا يعيد [stem] كما هو. [freq]: عدد ورود الجذع في الفهرس
/// (أو قيمة كبيرة لكلمة من معجم الأفعال). الكلمة المعروفة أصلاً بوزن أعلى من
/// باقيها («بطاقه» مقابل «طاقه») تبقى، وكلمات [kBaaRootWords] تبقى دائماً.
String stripAttachedBaa(String stem, int Function(String) freq) {
  if (stem.length < 4 || !isArabicToken(stem) || stem[0] != 'ب') return stem;
  if (isBaaRootWord(stem)) return stem;
  final own = freq(stem);
  final rest = stem.substring(1);
  final candidates = <String>[
    rest,
    if (rest.length >= 4 && 'يتن'.contains(rest[0])) rest.substring(1),
  ];
  for (final c in candidates) {
    if (c.length < 3) continue;
    final f = freq(c);
    if (f > 0 && f > own) return c;
  }
  return stem;
}