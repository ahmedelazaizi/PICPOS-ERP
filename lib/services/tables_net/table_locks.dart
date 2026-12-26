// أقفالُ صفوف الطاولات على الرئيسي.
//
// قاعدةٌ واحدة: الطاولاتُ أوّلاً بترتيب المعرّف، ثم طلباتُها الحيّةُ بترتيب
// المعرّف. الترتيبُ الواحدُ هو ما يمنع التشابك (دمجُ ٣ في ٤ مع دمجِ ٤ في ٣).
// على SQLite المعاملةُ تسلسليّةٌ أصلاً فلا قفلَ يُصدَر.
import '../../data/database/database.dart';
import 'table_wire.dart';

/// دون مهلة العميل (٨ ث)، فيعود `table_busy` بدل انقطاعٍ مجهولِ النتيجة.
const String _lockTimeout = '5s';

/// انتهت مهلةُ القفل، أو اختار المحرّكُ هذه المعاملةَ ضحيّةَ تشابك.
bool isTableLockConflict(Object error) {
  final text = error.toString();
  return text.contains('55P03') || text.contains('40P01');
}

extension TableLocks on AppDatabase {
  /// يقفل [tableIds] وطلباتِها الحيّةَ، ومعها [orderIds] ولو أُغلقت.
  ///
  /// يُنادى **داخل معاملة** وقبل أيِّ قراءةٍ يُبنى عليها قرار: ما قُرئ قبل
  /// القفل قد يكون تغيّر أثناء انتظاره. ويرمي `table_busy` عند انتهاء المهلة.
  Future<void> lockRestaurantTables(
    Iterable<int> tableIds, {
    Iterable<int> orderIds = const [],
  }) async {
    if (!isPostgres) return;
    final tables = (tableIds.toSet().toList()..sort()).join(',');
    final byId = orderIds.isEmpty ? '' : 'OR id IN (${orderIds.join(',')}) ';
    try {
      await customStatement("SET LOCAL lock_timeout = '$_lockTimeout'");
      await customSelect('SELECT id FROM restaurant_tables '
              'WHERE id IN ($tables) ORDER BY id FOR UPDATE')
          .get();
      await customSelect('SELECT id FROM table_orders '
              'WHERE (table_id IN ($tables) '
              "AND status IN ('open', 'bill_requested')) $byId"
              'ORDER BY id FOR UPDATE')
          .get();
      // المهلةُ لأقفالِ الطاولة وحدَها، لا لبقيّة معاملةٍ أكبرَ (الفاتورة).
      await customStatement('SET LOCAL lock_timeout TO DEFAULT');
    } catch (e) {
      if (isTableLockConflict(e)) throw TableApiException(TableErrorCode.busy);
      rethrow;
    }
  }

  /// يقفل طاولةَ الطلب ثم الطلبَ، ويعيد الطلبَ **كما صار بعد القفل**.
  ///
  /// طلبٌ انتقل إلى طاولةٍ أخرى أثناء الانتظار يُرفَض بـ`table_busy`: قفلُ
  /// طاولته الجديدة الآن يخالف الترتيب.
  Future<TableOrder> lockTableOrder(int orderId) async {
    Future<TableOrder> read() => (select(tableOrders)
          ..where((o) => o.id.equals(orderId)))
        .getSingle();
    final before = await read();
    if (!isPostgres) return before;
    await lockRestaurantTables([before.tableId], orderIds: [orderId]);
    final after = await read();
    if (after.tableId != before.tableId) {
      throw TableApiException(TableErrorCode.busy);
    }
    return after;
  }
}
