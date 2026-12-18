// أدوات XML الصغيرة لمولّد UBL: الهروب، التاريخ المحلي، كتابة المبالغ والنسب.
library;

import 'jo_amount.dart';

/// توقيت عمّان الثابت UTC+3 (الأردن ألغى التوقيت الصيفي في 2022-10 وثبّت
/// +03:00). الدليل لا يذكر المنطقة الزمنية: يكتفي بالصيغة `yyyy-mm-dd`
/// و«تنسيق زمني موحد» (الدليل س:2681 [لم أتحقق] من المقصود).
const Duration kJoLocalUtcOffset = Duration(hours: 3);

/// قيمة `currencyID` على المبالغ: `"JO"` في كل أمثلة الدليل لا `JOD`
/// (الملحق §2.10)، بينما `DocumentCurrencyCode` يحمل `JOD`.
const String kJoAmountCurrencyId = 'JO';

/// `yyyy-mm-dd` بتاريخ عمّان المحلي للّحظة [instant]. التحويل إلى UTC وحده
/// يُرجع فاتورة ما بعد منتصف الليل بتوقيت عمّان إلى اليوم السابق (الملحق أ-12).
String joLocalDate(DateTime instant) {
  final local = instant.toUtc().add(kJoLocalUtcOffset);
  String two(int v) => v.toString().padLeft(2, '0');
  return '${local.year.toString().padLeft(4, '0')}-${two(local.month)}-${two(local.day)}';
}

/// أحرف غير مسموحة في XML 1.0 (غير TAB وLF وCR): تُحذف لأن وجودها يُفسد المستند.
final RegExp _illegalXmlChars =
    RegExp('[\u0000-\u0008\u000B\u000C\u000E-\u001F\uFFFE\uFFFF]');

/// يهرب `& < > " '` (والأمبرساند أولاً) ويحذف الأحرف غير المسموحة.
String joXmlEscape(String s) => s
    .replaceAll(_illegalXmlChars, '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');

/// أقل عدد منازل من 3 إلى 9 يمثّل [v] دون فقدان.
String joExactXml(JoAmount v) {
  for (var p = 3; p < JoAmount.scale; p++) {
    final s = v.toXml(places: p);
    if (JoAmount.parse(s) == v) return s;
  }
  return v.toXml(places: JoAmount.scale);
}

/// نسبة الضريبة كما في أمثلة الدليل: `16` و`7` و`0` (بلا منازل زائدة).
String joPercentXml(JoAmount pct) {
  final s = pct.toXml(places: 9);
  if (!s.contains('.')) return s;
  return s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
}

/// كاتب XML أسطراً أسطراً (LF، بلا أحرف تحكم، مع إزاحة بمسافتين).
final class JoXmlWriter {
  final List<String> _lines = [];
  int _depth = 0;

  String _attrs(Map<String, String>? a) => a == null || a.isEmpty
      ? ''
      : a.entries.map((e) => ' ${e.key}="${joXmlEscape(e.value)}"').join();

  /// سطر حرفي بلا إزاحة (الوسم الجذر وحده).
  void raw(String line) => _lines.add(line);

  void open(String tag, {Map<String, String>? attrs}) {
    _lines.add('${'  ' * _depth}<$tag${_attrs(attrs)}>');
    _depth++;
  }

  void close(String tag) {
    _depth--;
    _lines.add('${'  ' * _depth}</$tag>');
  }

  /// عنصر نصي على سطر واحد؛ النص يُهرَّب.
  void leaf(String tag, String text, {Map<String, String>? attrs}) =>
      _lines.add('${'  ' * _depth}<$tag${_attrs(attrs)}>${joXmlEscape(text)}</$tag>');

  /// مبلغ بثلاث منازل مع `currencyID="JO"` (المجاميع ومبالغ الأسطر).
  void amount(String tag, JoAmount a) =>
      leaf(tag, a.toXml(), attrs: const {'currencyID': kJoAmountCurrencyId});

  /// مدخل سطر (سعر أو خصم) بثلاث منازل وأكثر حتى 9 إن لزم كي لا تُقرَّب قيمته
  /// المحسوبة منها (الدليل: حتى 9 خانات، والفرق المسموح 0.001).
  void amountExact(String tag, JoAmount a) =>
      leaf(tag, joExactXml(a), attrs: const {'currencyID': kJoAmountCurrencyId});

  @override
  String toString() => _lines.join('\n');
}
