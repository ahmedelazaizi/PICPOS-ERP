/// No user-facing admin string may expose an internal project phase code
/// such as `M-1` or `M-3`.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_admin/l10n/admin_design_strings.dart';
import 'package:picpos_admin/l10n/strings.dart';

final _phaseCode = RegExp(r'\bM-\d');
final _arabic = RegExp(r'[\u0600-\u06FF]');

void main() {
  test('the design-system strings live in their own partial and reach the table', () {
    expect(adminDesignStrings, isNotEmpty);
    adminDesignStrings.forEach((key, value) {
      expect(S.table.entries[key], value, reason: '$key is not merged into S.table');
      final (ar, en) = value;
      expect(ar.trim(), isNotEmpty, reason: key);
      expect(en.trim(), isNotEmpty, reason: key);
      expect(ar, contains(_arabic), reason: 'Arabic "$key" has no Arabic text: "$ar"');
      expect(en, isNot(contains(_arabic)), reason: 'English "$key" has Arabic text: "$en"');
      expect(ar, isNot(contains(_phaseCode)), reason: key);
      expect(en, isNot(contains(_phaseCode)), reason: key);
    });
  });

  test('the lab TLS banner and the preview status are table strings, not literals', () {
    expect(adminDesignStrings.keys, containsAll(['labTlsPinActive', 'dashStatusOffline']));
    expect(S.table.lookup('labTlsPinActive', ar: false), 'LAB TLS PIN ACTIVE');
    final offenders = [
      for (final f in Directory('lib/screens').listSync(recursive: true).whereType<File>())
        if (f.readAsStringSync().contains("'LAB TLS PIN ACTIVE'")) f.path,
    ];
    expect(offenders, isEmpty, reason: 'move the banner text into the string table');
  });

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
