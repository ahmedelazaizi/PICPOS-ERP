// الشاشةُ القديمةُ لطلبات البيع: `_handleAction` لا يحوي فرعاً لقيمةٍ لا تُرسِلها
// قائمةُ الإجراءات (P4-أ، بند 7).
//
// ⚠️ لماذا: فرعا `'send'` و`'deliver'` كانا شيفرةً ميّتةً (لا `PopupMenuItem` يرسلهما)،
// و`'deliver'` ينادي `convertSOToInvoice` **بلا** فحص «اعتمد الطلب أولاً» الذي
// في `'convert'` — فخٌّ لمن يضيف عنصراً للقائمة لاحقاً فيتجاوز الفحص.
//
// تحليلٌ نصّيٌّ بسيطٌ للملف (لا تشغيلَ للشاشة).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _file = 'lib/presentation/screens/sales_orders_screen.dart';
const _allowed = {'confirm', 'convert', 'delete', 'cancel', 'reactivate'};

void main() {
  late String src;
  setUpAll(() => src = File(_file).readAsStringSync());

  Set<String> menuValues() => RegExp(
    r"PopupMenuItem(?:<[^>]*>)?\(\s*value:\s*'([a-z_]+)'",
  ).allMatches(src).map((m) => m.group(1)!).toSet();

  Set<String> handledCases() {
    final start = src.indexOf('Future<void> _handleAction(');
    expect(start, greaterThan(-1), reason: '_handleAction غائب');
    final end = src.indexOf('} catch (e)', start);
    expect(end, greaterThan(start), reason: 'نهايةُ switch غير موجودة');
    return RegExp(
      r"case\s+'([a-z_]+)'\s*:",
    ).allMatches(src.substring(start, end)).map((m) => m.group(1)!).toSet();
  }

  test('قيمُ PopupMenuItem ضمن confirm/convert/delete/cancel/reactivate', () {
    final values = menuValues();
    expect(values, isNotEmpty, reason: 'لم تُلتقط قيمُ القائمة');
    expect(
      values.difference(_allowed),
      isEmpty,
      reason: 'قيمةٌ جديدةٌ في القائمة: حدّث هذا الحارس بوعي',
    );
  });

  test('🔴 _handleAction لا يحوي فرعاً لقيمةٍ لا تُرسَل', () {
    final dead = handledCases().difference(menuValues());
    expect(
      dead,
      isEmpty,
      reason:
          'فروعٌ ميّتةٌ في _handleAction: $dead — شيفرةٌ لا تُنفَّذ، وبعضُها '
          'يتجاوز فحص «اعتمد الطلب أولاً»',
    );
  });

  test('كلُّ قيمةٍ في القائمة لها فرعٌ يعالجها', () {
    final orphan = menuValues().difference(handledCases());
    expect(orphan, isEmpty, reason: 'عنصرٌ في القائمة بلا معالج: $orphan');
  });
}
