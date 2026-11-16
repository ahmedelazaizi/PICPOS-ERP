// فهارسُ نصّيةٌ تُحسب مرّةً لكلّ ملفّ — لحارس `picpos_permission_parity_test`.
//
// ⚠️ كلُّ دالّةٍ هنا **مكافئةٌ حرفيّاً** لتعبيرٍ نمطيٍّ كان يُبنى داخل حلقة:
//   · [wordTokens] ⇐ `RegExp('\\b$name\\b').hasMatch(text)` لاسمٍ من `\w+`.
//   · [quotedSnakeLiterals] ⇐ `text.contains("'$code'")` لكودٍ من `[a-z0-9_]+`.
//   · [permissionCodesMembers] ⇐ `RegExp('PermissionCodes\\s*\\.\\s*$c\\b')`.
// الفرقُ الزمنُ لا الحكم: كان الحارسُ يبني آلافَ التعابير ويمسح النصَّ نفسَه
// مرّةً لكلّ (ملفّ × اسم × كود)، فصار يمسحه مرّةً ويسأل مجموعة.

/// كلُّ سلسلةٍ **قصوى** من `\w` (‏ASCII: `[A-Za-z0-9_]`) في [text].
///
/// اسمٌ مكوَّنٌ من `\w` فقط يطابق `\bname\b` ⇔ هو إحدى هذه السلاسل: الحدُّ
/// `\b` قبله وبعده يعني أن جاريه ليسا من `\w`، أي أنه سلسلةٌ قصوى بتمامها.
/// (‏و`$` ليس من `\w` في تعبيرات دارت، فهو فاصلٌ هنا كما كان هناك.)
Set<String> wordTokens(String text) => {
  for (final m in _word.allMatches(text)) m[0]!,
};
final _word = RegExp(r'\w+');

bool _isSnake(int c) =>
    (c >= 0x61 && c <= 0x7a) || (c >= 0x30 && c <= 0x39) || c == 0x5f;

/// كلُّ `x` بحيث يحوي [text] السلسلةَ `'x'` و`x` من `[a-z0-9_]+`.
///
/// يُفحص **كلُّ** موضعِ `'` بدايةً — فالعلامةُ الختاميّةُ لسلسلةٍ تصلح
/// افتتاحيّةً للتالية (‏`'a'b'` يحوي `'a'` و`'b'` معاً) كما في `contains`.
Set<String> quotedSnakeLiterals(String text) {
  final out = <String>{};
  const quote = 0x27;
  for (var i = text.indexOf("'"); i >= 0; i = text.indexOf("'", i + 1)) {
    var j = i + 1;
    while (j < text.length && _isSnake(text.codeUnitAt(j))) {
      j++;
    }
    if (j > i + 1 && j < text.length && text.codeUnitAt(j) == quote) {
      out.add(text.substring(i + 1, j));
    }
  }
  return out;
}

/// كلُّ اسمٍ يلي `PermissionCodes\s*\.\s*` في [text] — السلسلةُ القصوى من `\w`.
///
/// يُجرَّب **كلُّ** موضعٍ لـ`PermissionCodes` (‏لا مطابقاتٌ متتاليةٌ غيرُ
/// متداخلة) لأنّ التعبيرَ القديمَ بلا `\b` قبله فيبدأ من أيّ موضع.
Set<String> permissionCodesMembers(String text) {
  const anchor = 'PermissionCodes';
  final out = <String>{};
  for (var i = text.indexOf(anchor); i >= 0; i = text.indexOf(anchor, i + 1)) {
    final m = _member.matchAsPrefix(text, i);
    if (m != null) out.add(m[1]!);
  }
  return out;
}
final _member = RegExp(r'PermissionCodes\s*\.\s*(\w+)');

/// ما يُحتاج لسؤال «هل يذكر الملفُّ الكودَ؟» مرّةً لكلّ ملفّ.
class CodeMentions {
  CodeMentions(String text)
    : quoted = quotedSnakeLiterals(text),
      members = permissionCodesMembers(text);

  final Set<String> quoted;
  final Set<String> members;

  /// مكافئُ `mentionsCode(text, code, constName)` في الحارس.
  bool mentions(String code, String? constName) =>
      quoted.contains(code) || (constName != null && members.contains(constName));
}
