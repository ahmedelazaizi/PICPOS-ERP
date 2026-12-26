import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// Exceptions are counted, so an additional two-decimal use cannot hide in a
// file already listed. POS files remain with the concurrent quick-sale owner.
const _exceptions = <String, (int, String)>{
  'lib/presentation/cycle_count_picpos/widgets/phone_count_pending_widgets.dart': (1, 'stock quantities'),
  'lib/presentation/cycle_count_picpos/screens/cycle_count_picpos_screen.dart': (1, 'stock quantities'),
  'lib/presentation/exchange/exchange_flow.dart': (2, 'stored exchange notes'),
  'lib/presentation/pos/widgets/cart_display_settings.dart': (1, 'stored setting'),
  'lib/presentation/pos_picpos/screens/picpos_pos_return.dart': (1, 'quick-sale owner'),
  'lib/presentation/pos_picpos/screens/picpos_pos_quick_return_lines_editor_dialog.dart': (1, 'quick-sale owner'),
  'lib/presentation/pos_picpos/screens/picpos_pos_quick_return_invoice_picker_dialog.dart': (1, 'quick-sale owner'),
  'lib/presentation/pos_picpos/screens/picpos_pos_no_invoice_return.dart': (5, 'quick-sale owner'),
  'lib/presentation/pos_picpos/screens/picpos_pos_checkout.dart': (2, 'quick-sale owner'),
  'lib/presentation/screens/budget_details_dialog.dart': (1, 'editable input persisted on save'),
  'lib/presentation/screens/landed_cost_screen.dart': (1, 'quantity formatter'),
  'lib/presentation/widgets/dialogs/add_product_dialog.dart': (1, 'stored audit description'),
  'lib/presentation/screens/report_builder_screen.dart': (1, 'generic arbitrary numeric report values'),
};

final _twoDigits = RegExp(
  r'''\b[\w?.]*(?:amount|price|cost|total|balance|paid|remaining|debit|credit|refund|value)\.toStringAsFixed\(2\)|NumberFormat\(\s*['"]#,##0\.00['"]''',
  caseSensitive: false,
);

void main() {
  test('new money displays do not hard-code two decimal digits', () {
    final offenders = <String>[];
    for (final entity in Directory('lib/presentation').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll('\\', '/');
      final matches = _twoDigits.allMatches(entity.readAsStringSync()).length;
      final allowed = _exceptions[path]?.$1 ?? 0;
      if (matches > allowed) offenders.add('$path: $matches (allowed $allowed)');
    }
    expect(offenders, isEmpty, reason: offenders.join('\n'));
  });
}
