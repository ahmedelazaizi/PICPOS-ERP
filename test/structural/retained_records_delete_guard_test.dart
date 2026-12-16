// حارس الاحتفاظ: لا حذف SQL مباشر لسجلات المال والتدقيق في DAOs.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final _deletion = RegExp(
  r'\bdelete\s+from\s+["`\[]?(safe_transactions|stock_movements|activity_logs|journal_entries|journal_lines|journal_entry_lines|sales_invoices)\b',
  caseSensitive: false,
);

// استثناءات صريحة بصيغة ملف ← سبب؛ لا يوجد حذف مطابق مشروع حالياً.
const Map<String, String> _exceptions = {};

Set<String> _offenders(String path, String source) => {
      for (final match in _deletion.allMatches(source))
        '$path:${match.group(1)!.toLowerCase()}',
    };

void main() {
  test('مرساة: يلتقط حذف كل جدول مهما اختلفت حالة الأحرف والمسافات', () {
    for (final table in [
      'safe_transactions', 'stock_movements', 'activity_logs',
      'journal_entries', 'journal_lines', 'journal_entry_lines', 'sales_invoices',
    ]) {
      expect(_offenders('x', 'delete\n FROM $table WHERE id = 1'), {'x:$table'});
    }
  });

  test('DAOs لا تحذف السجلات المحمية إلا باستثناء مبرر صريح', () {
    final found = <String>{};
    for (final file in Directory('lib/data/database/daos').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      final path = file.path.replaceAll(r'\', '/');
      found.addAll(_offenders(path, file.readAsStringSync()));
    }
    expect(found.difference(_exceptions.keys.toSet()), isEmpty,
        reason: 'حذف سجلات محمية بلا استثناء مبرر');
    expect(_exceptions.keys.toSet().difference(found), isEmpty,
        reason: 'استثناء لم يعد لازماً');
    for (final reason in _exceptions.values) {
      expect(reason.trim().length, greaterThan(20));
    }
  });
}
