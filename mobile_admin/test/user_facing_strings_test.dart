/// No user-facing admin string may expose an internal project phase code
/// such as `M-1` or `M-3`.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_admin/l10n/strings.dart';

final _phaseCode = RegExp(r'\bM-\d');

void main() {
  test('no Arabic or English string contains a phase code (M-<digit>)', () {
    expect(S.table.entries, isNotEmpty);
    S.table.entries.forEach((key, value) {
      final (ar, en) = value;
      expect(ar, isNot(contains(_phaseCode)), reason: 'Arabic "$key" shows a phase code: "$ar"');
      expect(en, isNot(contains(_phaseCode)), reason: 'English "$key" shows a phase code: "$en"');
    });
  });

  test('the coming-soon strings use plain language in both languages', () {
    const keys = ['approvalsComing', 'reportsComing', 'operationsComing', 'notificationsComing', 'previewOnly'];
    for (final key in keys) {
      final ar = S.table.lookup(key, ar: true);
      final en = S.table.lookup(key, ar: false).toLowerCase();
      expect(ar, anyOf(contains('قيد الإنشاء'), contains('قريباً')), reason: 'Arabic $key: "$ar"');
      expect(en, anyOf(contains('coming soon'), contains('under construction')), reason: 'English $key: "$en"');
    }
  });
}
