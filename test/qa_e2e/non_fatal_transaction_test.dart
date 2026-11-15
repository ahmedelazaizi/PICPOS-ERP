@Tags(['qa'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/non_fatal_transaction.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'DEFECT-038 optional SQL failure rolls back inner writes and logs while outer commits',
    () async {
      final db = AppDatabase.forTesting();
      addTearDown(db.close);
      DiagnosticLogger.enableTestMode();
      await db.customSelect('SELECT 1').get();
      await db.transaction(() async {
        await db.setSetting('outer_before', 'kept');
        final completed = await runNonFatal(
          db,
          'qa optional SQL probe',
          () async {
            await db.setSetting('inner_partial', 'rolled back');
            await db.customStatement(
              'INSERT INTO qa_missing_optional_table VALUES (1)',
            );
          },
        );
        expect(completed, isFalse);
        await db.setSetting('outer_after', 'kept');
      });
      expect(await db.getSettingValue('inner_partial'), isNull);
      expect(await db.getSettingValue('outer_before'), 'kept');
      expect(await db.getSettingValue('outer_after'), 'kept');
      expect(
        DiagnosticLogger.testLog.any(
          (line) =>
              line.contains('NONFATAL') &&
              line.contains('qa optional SQL probe') &&
              line.contains('qa_missing_optional_table'),
        ),
        isTrue,
      );
    },
  );

  test('successful optional work remains atomic with outer rollback', () async {
    final db = AppDatabase.forTesting();
    addTearDown(db.close);
    await db.customSelect('SELECT 1').get();
    await expectLater(
      db.transaction(() async {
        expect(
          await runNonFatal(
            db,
            'qa success',
            () => db.setSetting('inner_success', 'must not survive'),
          ),
          isTrue,
        );
        throw StateError('outer refused');
      }),
      throwsStateError,
    );
    expect(await db.getSettingValue('inner_success'), isNull);
  });
}
