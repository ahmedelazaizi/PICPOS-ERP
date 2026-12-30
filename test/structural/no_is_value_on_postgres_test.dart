// `isValue(x)` / `isNotValue(x)` في Drift يبثّان `IS $n` / `IS NOT $n`، وPostgreSQL
// لا تقبل معاملاً بعد `IS` (‏42601) — وSQLite تقبله، فلا يظهر العطبُ إلّا على
// الرئيسي. البديل: `equals(x)` أو `equals(x).not()`، ومع عمودٍ يقبل `NULL`
// يُضاف `| column.isNull()` حيث يلزم.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('lib/ لا تستدعي isValue ولا isNotValue', () {
    final call = RegExp(r'\bis(Not)?Value\s*\(');
    final offenders = <String>[
      for (final file in Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart')))
        for (final (i, line) in file.readAsLinesSync().indexed)
          if (call.hasMatch(line)) '${file.path}:${i + 1}',
    ];

    expect(offenders, isEmpty);
  });
}
