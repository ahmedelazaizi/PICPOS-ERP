import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/trial/manual_journal_source.dart';

void main() {
  // F8: adding a desktop manual type must not silently exempt it from quota.
  for (final screen in {
    'lib/presentation/accounting_picpos/journal_voucher_picpos_screen.dart':
        RegExp(r"\(\s*value:\s*'([^']+)'\s*,\s*label:"),
    'lib/presentation/accounting_picpos/journal_entries_picpos_create_dialog.dart':
        RegExp(r"DropdownMenuItem\s*\(\s*value:\s*'([^']+)'"),
    'lib/presentation/screens/journal_entry_create_dialog.dart':
        RegExp(r"DropdownMenuItem\s*\(\s*value:\s*'([^']+)'"),
  }.entries) {
    test('manual trial vocabulary agrees with ${screen.key}', () {
      final source = File(screen.key).readAsStringSync();
      final types = screen.value.allMatches(source).map((match) => match[1]);
      expect(types, orderedEquals(manualJournalReferenceTypes));
    });
  }
}
