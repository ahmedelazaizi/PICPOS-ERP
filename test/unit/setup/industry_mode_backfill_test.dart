// SETUP-1 (1): installs finished before the fix chose tables but carry no
// `industry_mode`, so their tables are hidden. The boot backfill repairs them
// and nothing else.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/setup/industry_mode_backfill.dart';

void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase.forTesting());
  tearDown(() => db.close());

  Future<String?> backfilled(Map<String, String> settings) async {
    for (final e in settings.entries) {
      await db.setSetting(e.key, e.value);
    }
    await backfillIndustryModeForTables(db);
    return db.getSettingValue('industry_mode');
  }

  test('finished install that chose tables becomes a restaurant', () async {
    expect(
        await backfilled(
            {'setup_completed': 'true', 'feature.pos.tables': 'true'}),
        'restaurant');
  });

  for (final (name, settings, want) in [
    (
      'the owner already chose an industry',
      {
        'setup_completed': 'true',
        'feature.pos.tables': 'true',
        'industry_mode': 'supermarket',
      },
      'supermarket'
    ),
    (
      'tables were not chosen',
      {'setup_completed': 'true', 'feature.pos.tables': 'false'},
      null
    ),
    ('no tables flag', {'setup_completed': 'true'}, null),
    ('setup not finished', {'feature.pos.tables': 'true'}, null),
  ]) {
    test('left alone: $name', () async {
      expect(await backfilled(settings), want);
    });
  }

  test('main.dart runs it before warming the settings cache', () async {
    final main = File('lib/main.dart').readAsStringSync();
    final call = main.indexOf('await backfillIndustryModeForTables(sharedDb)');
    expect(call, greaterThan(0));
    expect(call, lessThan(main.indexOf('final preloadKeys = <String>[')));
  });
}
