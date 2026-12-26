import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// The guard in ui2_money_display_guard_test matches amount-like names only;
// quick-sale files also format limits and method results (`unitPriceOf(...)`).
void main() {
  test('quick-sale files format only quantities with a fixed digit count', () {
    const files = [
      'picpos_pos_checkout.dart',
      'picpos_pos_no_invoice_return.dart',
      'picpos_pos_return.dart',
      'picpos_pos_quick_return_invoice_picker_dialog.dart',
      'picpos_pos_quick_return_lines_editor_dialog.dart',
    ];
    final fixed = RegExp(r'([\w.]*(?:\([^()]*\))?)\.toStringAsFixed\(\d\)');
    final offenders = [
      for (final file in files)
        for (final match in fixed.allMatches(
            File('lib/presentation/pos_picpos/screens/$file')
                .readAsStringSync()))
          if (!RegExp(r'(qty|Qty)$').hasMatch(match[1]!)) '$file: ${match[0]}',
    ];
    expect(offenders, isEmpty, reason: offenders.join('\n'));
  });

  test('paid purchase edit warning says what is reversed, and is translated',
      () {
    const message = 'هذه الفاتورة تم دفع مبلغ منها. عند تغيير ما يؤثر يُعكس '
        'القيد المحاسبي وحركة المخزون ويُعاد تطبيقهما. تعديل الملاحظات وحدها '
        r'لا يعكس شيئاً.\n\nهل تريد المتابعة؟';
    final screen = File('lib/presentation/purchases_picpos/screens/'
            'purchases_picpos_screen.dart')
        .readAsStringSync();
    expect(screen, contains("tr('$message')"));
    final en = jsonDecode(File('assets/i18n/en.json').readAsStringSync()) as Map;
    expect(en[message.replaceAll(r'\n', '\n')], isNotNull);
  });
}
