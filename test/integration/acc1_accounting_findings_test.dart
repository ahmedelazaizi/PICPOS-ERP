// ACC-1 على SQLite، ومعه ما يخصّه وحدَه: فهرسُ منع التكرار القائم في قاعدةٍ
// رُكّبت قبل إعفاء `sales_return_damaged` يُستبدل عند الإقلاع.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../integration_pg/_support/acc1_cases.dart';

/// شكلُ v177: ما تحمله القواعدُ القائمة.
const _v177Index = 'CREATE UNIQUE INDEX idx_je_autopost_dedup '
    'ON journal_entries(reference_type, reference_id) WHERE is_auto_posted = 1 '
    "AND reference_type NOT IN ('sales_return', 'purchase_return', 'sale', "
    "'commercial_paper', 'partial_collection', 'asset_depreciation', "
    "'asset_transfer', 'asset_revaluation')";

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SQLite', () {
    late AppDatabase db;
    defineAcc1Cases(
      open: () async => db = AppDatabase.forTesting(),
      close: () => db.close(),
    );
  });

  group('الفهرس القائم', () {
    late AppDatabase db;
    var seq = 0;

    setUp(() async {
      db = AppDatabase.forTesting();
      await db.customStatement('DROP INDEX IF EXISTS $kJeAutopostDedupIndexName');
      await db.customStatement(_v177Index);
    });
    tearDown(() => db.close());

    Future<void> entry(String type) => db.into(db.journalEntries).insert(
        JournalEntriesCompanion.insert(
            entryNumber: 'ACC1-IDX-${++seq}',
            entryDate: DateTime(2026, 1, 15),
            referenceType: Value(type),
            referenceId: const Value(77),
            isAutoPosted: const Value(true)));

    test('بشكله القديم يرفض قيد الإتلاف الثاني، وبعد الإقلاع يقبله', () async {
      await entry('sales_return_damaged');
      await expectLater(entry('sales_return_damaged'), throwsA(anything));

      await db.ensureSchemaDefaults();
      await entry('sales_return_damaged');
    });

    test('وبعد الإقلاع يبقى رافضاً لتكرار الأنواع الأخرى', () async {
      await db.ensureSchemaDefaults();
      await entry('purchase');
      await expectLater(entry('purchase'), throwsA(anything));
    });
  });
}
