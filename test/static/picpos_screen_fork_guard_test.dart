import 'package:flutter_test/flutter_test.dart';

import '../helpers/library_source.dart';

/// شاشاتٌ لها توأمٌ picpos ⇒ سطرُ بنائها في الكتالوج يبني توأمَ picpos وحدَه.
///
/// الطاولاتُ كانت الشاشةَ الوحيدةَ بين جيرانها بلا تفرّعٍ ولم يلاحظ أحد —
/// وهذا الحارسُ يقفل ذلك النوعَ من السهو، لا هذه الحالةَ وحدَها.
///
/// ويقيس **البناءَ نفسَه** لا ذكرَ الاسم: `contains('TablesPicposScreen')`
/// وحدَه يمرّ على سطرِ استيرادٍ ميّتٍ لا يبني شيئاً. فالمقياسُ أن يُبنى توأمُ
/// picpos بـ`const X()` وألّا يُبنى الأصلُ القديمُ في الكتالوج (طُوي فرعُ
/// UralCash في ع-2).
void main() {
  test('كلُّ شاشةٍ لها توأمُ picpos يبنيها الكتالوجُ بتوأمها وحدَه', () {
    final src = readLibrarySource('lib/app_main_screen.dart');
    const twins = {
      'TablesPicposScreen': 'TablesScreen',
      'ProductsPicposScreen': 'ProductsScreen',
    };
    for (final entry in twins.entries) {
      expect(
        RegExp('const\\s+${entry.key}\\(\\)').hasMatch(src),
        isTrue,
        reason: 'التوأمُ ${entry.key} لا يُبنى في app_main_screen',
      );
      expect(
        RegExp('const\\s+${entry.value}\\(\\)').hasMatch(src),
        isFalse,
        reason: 'الأصلُ القديمُ ${entry.value} ما زال يُبنى في الكتالوج',
      );
    }
  });
}
