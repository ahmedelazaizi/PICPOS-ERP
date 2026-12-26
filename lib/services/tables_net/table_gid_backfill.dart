// ملءُ `global_id` الفارغِ في جداول الطاولات (NULL فقط، ولا يُستبدَل معرّف).
//
// مساراتُ الإدراج تولّده اليوم، وما كُتب قبلها وُلد فارغاً. وعلى السلك الهويّةُ
// هي `global_id`، فصفٌّ بلا معرّفٍ لا يبلغه أمرٌ من جهازٍ آخر.
import 'package:drift/drift.dart';

import '../../data/database/database.dart';
import 'table_wire.dart';

/// UUID v4 داخل المحرّك: جملةٌ واحدةٌ لكلّ جدولٍ مهما كبر تاريخُه.
String _uuidSql(bool isPostgres) => isPostgres
    ? 'gen_random_uuid()::text'
    : "lower(hex(randomblob(4)) || '-' || hex(randomblob(2)) || '-4' || "
        "substr(hex(randomblob(2)), 2) || '-a' || "
        "substr(hex(randomblob(2)), 2) || '-' || hex(randomblob(6)))";

/// يعيد عددَ الصفوف المملوءة. متساوي الأثر: التشغيلُ الثاني لا يجد فارغاً.
Future<int> backfillTableGlobalIds(AppDatabase db) async {
  var filled = 0;
  for (final table in const ['table_sections', ...kTableNetTables]) {
    filled += await db.customUpdate(
      'UPDATE $table SET global_id = ${_uuidSql(db.isPostgres)} '
      "WHERE global_id IS NULL OR global_id = ''",
      updateKind: UpdateKind.update,
    );
  }
  return filled;
}
