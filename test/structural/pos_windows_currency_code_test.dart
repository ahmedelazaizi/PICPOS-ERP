// قرارُ المالك 28-12: نوافذُ البيع والطاولات تعرض رمزَ العملة `JOD` لا «د.أ». مصدرُه
// الواحد `AppConstants.currencySymbolEn` (يضبطه إعدادُ `system_currency`)، فيتبع
// تنصيبةَ الجنيه أيضاً. المطبوعاتُ خارج هذا الحارس.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _roots = [
  'lib/presentation/pos',
  'lib/presentation/pos_picpos',
  'lib/presentation/tables_picpos',
  'lib/presentation/screens/tables',
  'lib/presentation/shift_close_picpos',
];

/// ملفّاتٌ مجمَّدة لا تُعدَّل (`FROZEN_KEEP`).
const _frozen = [
  'pos_deleted_items_dialog.dart',
  'total_row.dart',
];

/// الرمزُ العربيّ حرفاً، أو من `AppConstants`، أو افتراضاً في `formatCurrency`.
final _arabicSymbol = RegExp(r'د\.أ|ج\.م|AppConstants\.currencySymbol(Ar)?\b|'
    r'formatCurrency\([^,]*\)');

void main() {
  test('POS and tables windows show the currency code from its one source', () {
    final found = <String>[];
    for (final root in _roots) {
      for (final f in Directory(root).listSync(recursive: true)) {
        if (f is! File || !f.path.endsWith('.dart')) continue;
        if (_frozen.any(f.path.endsWith)) continue;
        final lines = f.readAsLinesSync();
        for (final (i, line) in lines.indexed) {
          if (line.trimLeft().startsWith('//')) continue;
          if (_arabicSymbol.hasMatch(line)) {
            found.add('${f.path}:${i + 1} ${line.trim()}');
          }
        }
      }
    }
    expect(found, isEmpty, reason: found.join('\n'));
  });
}
