@Tags(['pg'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '_support/balance_sheet_closed_year_cases.dart';
import '_support/pg_fixture.dart';

void main() {
  if (Platform.environment['PG_TEST_DSN'] == null) {
    test('PostgreSQL balance sheet after year close', () {},
        skip: 'PG_TEST_DSN not set');
    return;
  }
  // المخطط يُبنى مرة واحدة؛ بين الحالات تُفرَّغ القيود والسنوات وحدها.
  AppDatabase? shared;
  tearDownAll(() async => shared?.close());
  balanceSheetClosedYearCases(() async {
    final existing = shared;
    if (existing == null) return shared = (await bootPgTestSchema()).db;
    await existing.customStatement('TRUNCATE journal_entry_lines, '
        'journal_entries, accounting_periods, fiscal_years CASCADE');
    return existing;
  }, release: (_) async {});
}
