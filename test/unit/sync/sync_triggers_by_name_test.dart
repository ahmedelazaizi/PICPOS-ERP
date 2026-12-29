// م1 على SQLite: مشغّلات الختم تُعرف بأسمائها لا بعددها. قاعدة مرّت بمخطط 200
// تحمل مشغّلات جداول تقاعدت، فكان العدد يكتمل وجداول 203 بلا مشغّلات: صفها
// الجديد بلا ختم، فلا يصل جهازاً بعد أول سحب.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

const _missing = [
  'combo_groups', 'combo_items', 'product_channels', 'product_stations', //
  'table_bookings',
];

void main() {
  test('العدد مكتمل والأسماء ناقصة: تُركَّب، ويُختم ما وُلد بلا ختم', () async {
    final db = AppDatabase.forTesting();
    addTearDown(db.close);
    final product = await db.insertProduct(
        ProductsCompanion.insert(code: 'TRG', name: 'TRG'));
    for (final t in _missing) {
      await db.customStatement('DROP TRIGGER ${t}_bump_version');
      await db.customStatement('DROP TRIGGER ${t}_sync_stamp_insert');
      final old = 'retired_$t';
      await db.customStatement('CREATE TABLE $old (id INTEGER)');
      for (final n in ['bump_version', 'sync_stamp_insert']) {
        await db.customStatement('CREATE TRIGGER ${old}_$n AFTER INSERT ON $old '
            'BEGIN SELECT 1; END');
      }
    }
    Future<int> group(String name) => db.into(db.comboGroups).insert(
        ComboGroupsCompanion.insert(productId: product, name: name));
    Future<Object?> stamp(int id) async => (await db
            .customSelect(
                'SELECT last_modified_at AS t FROM combo_groups WHERE id = $id')
            .getSingle())
        .data['t'];
    final unseen = await group('قبل');
    expect(await stamp(unseen), isNull, reason: 'مرساة: الجدول بلا مشغّل');

    await db.ensureSqliteSyncStampTriggers();

    final names = {
      for (final r in await db
          .customSelect("SELECT name FROM sqlite_master WHERE type = 'trigger'")
          .get())
        r.data['name'],
    };
    for (final t in _missing) {
      expect(names, containsAll(['${t}_bump_version', '${t}_sync_stamp_insert']));
    }
    expect(await stamp(unseen), isNotNull);
    expect(await stamp(await group('بعد')), isNotNull);
  });
}
