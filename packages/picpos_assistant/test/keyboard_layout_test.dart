// تصحيح الكتابة بلوحة مفاتيح إنجليزية بدل العربية.
import 'package:picpos_assistant/picpos_assistant.dart';
import 'package:test/test.dart';

const Set<String> _vocab = {'حساب', 'عميل', 'نقدي', 'شف', 'كشف', 'مورد'};

bool _known(String w) => _vocab.contains(w);

void main() {
  test('الخريطة مطابقة للوحة العربية القياسية حرفاً بحرف', () {
    const expected = <String, String>{
      'q': 'ض', 'w': 'ص', 'e': 'ث', 'r': 'ق', 't': 'ف', 'y': 'غ', 'u': 'ع',
      'i': 'ه', 'o': 'خ', 'p': 'ح', '[': 'ج', ']': 'د',
      'a': 'ش', 's': 'س', 'd': 'ي', 'f': 'ب', 'g': 'ل', 'h': 'ا', 'j': 'ت',
      'k': 'ن', 'l': 'م', ';': 'ك', "'": 'ط',
      'z': 'ئ', 'x': 'ء', 'c': 'ؤ', 'v': 'ر', 'b': 'لا', 'n': 'ى', 'm': 'ة',
      ',': 'و', '.': 'ز', '/': 'ظ', '`': 'ذ',
    };
    expect(kQwertyToArabic, expected);
  });

  test('«at pshf uldg kr]d;» ⇒ «شف حساب عميل نقدي» بدقة', () {
    expect(fixKeyboardLayout('at pshf uldg kr]d;', _known), 'شف حساب عميل نقدي');
  });

  test('«;at pshf uldg kr]d» (كشف) ⇒ «كشف حساب عميل نقدي»', () {
    expect(fixKeyboardLayout(';at pshf uldg kr]d', _known),
        'كشف حساب عميل نقدي');
  });

  test('الحرف ; يبقى «ك» حين يكون جزءاً من كلمة معروفة', () {
    expect(fixKeyboardLayout(';at pshf', _known), 'كشف حساب');
  });

  test('علامة آخر الكلمة تسقط فقط إن جعلت الكلمة مجهولة وهي بدونها معروفة', () {
    // «نقدي» معروفة، «نقديك» لا: تُحذف ; الأخيرة.
    expect(fixKeyboardLayout('pshf kr]d;', _known), 'حساب نقدي');
    // الكلمة معروفة بحرفها الأخير (ك): تبقى.
    expect(fixKeyboardLayout('pshf', (w) => w == 'حساب'), 'حساب');
  });

  test('السؤال العربي أو المختلط لا يُمسّ', () {
    expect(fixKeyboardLayout('كشف حساب عميل', _known), isNull);
    expect(fixKeyboardLayout('كشف at pshf', _known), isNull);
  });

  test('اللاتيني الذي لا يعطي كلاماً معروفاً لا يُحوَّل', () {
    expect(fixKeyboardLayout('how do I close the month', _known), isNull);
    expect(fixKeyboardLayout('abc', _known), isNull);
    expect(fixKeyboardLayout('', _known), isNull);
  });

  test('الأرقام تبقى كما هي', () {
    expect(fixKeyboardLayout('pshf uldg 2026', _known), 'حساب عميل 2026');
  });

  test('كلمة قصيرة معروفة وحدها لا تكفي (دليل من 3 أحرف)', () {
    expect(fixKeyboardLayout('at', (w) => true), isNull);
  });
}
