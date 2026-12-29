// عملياتُ الطاولات التي أُضيفت بعد أن بلغ `tables_dao.dart` سقفَ الحجم —
// تعتمد الواجهةَ العامّةَ لقاعدة البيانات وحدَها.
import 'package:drift/drift.dart';

import '../../../core/utils/uuid_v7.dart';
import '../../../domain/models/line_config.dart';
import '../../../domain/models/line_extras.dart';
import '../../../domain/models/table_name_rules.dart';
import '../database.dart';

extension TablesCheckedDao on AppDatabase {
  /// طاولةٌ فعّالةٌ أخرى بنفس الاسم بعد التطبيع (`normalizeTableName`)، أو
  /// `null`. النطاقُ كلُّ القاعدة — اقرأ `table_name_rules.dart`.
  Future<RestaurantTable?> findTableNameConflict(
    String name, {
    int? excludeId,
  }) async {
    final wanted = normalizeTableName(name);
    if (wanted.isEmpty) return null;
    final rows = await (select(restaurantTables)
          ..where((t) => t.isActive.equals(true))
          ..where((t) => t.deletedAt.isNull()))
        .get();
    for (final t in rows) {
      if (t.id == excludeId) continue;
      if (normalizeTableName(t.name) == wanted) return t;
    }
    return null;
  }

  /// `createTable` بحارس الاسم المكرَّر — يرمي [TableNameDuplicateException].
  Future<int> createTableChecked({
    required String name,
    int? sectionId,
    int capacity = 4,
  }) async {
    if (await findTableNameConflict(name) != null) {
      throw TableNameDuplicateException(name.trim());
    }
    return createTable(name: name, sectionId: sectionId, capacity: capacity);
  }

  /// `updateTableInfo` بحارس الاسم المكرَّر. الاسمُ يُفحَص إن **تغيّر**
  /// فقط: طاولةٌ مكرَّرةُ الاسم من قبل الحارس تبقى قابلةً لتعديل سعتها وقسمها
  /// (التكرارُ القديمُ يُنبَّه إليه ولا يُحجَب).
  Future<void> updateTableInfoChecked(
    int tableId, {
    String? name,
    int? sectionId,
    int? capacity,
  }) async {
    if (name != null) {
      final current = await (select(restaurantTables)
            ..where((t) => t.id.equals(tableId)))
          .getSingleOrNull();
      final changed = current == null ||
          normalizeTableName(current.name) != normalizeTableName(name);
      if (changed &&
          await findTableNameConflict(name, excludeId: tableId) != null) {
        throw TableNameDuplicateException(name.trim());
      }
    }
    await updateTableInfo(tableId,
        name: name, sectionId: sectionId, capacity: capacity);
  }

  /// يضيف [quantity] إلى السطر الذي له الصنفُ والسعرُ والنصُّ والوحدةُ أنفسُها، أو
  /// سطراً جديداً. النصُّ يُحفظ فارغاً لسطرٍ عاديّ: NULL تعني «كتبه إصدارٌ سابقٌ لا
  /// يعرف النصوص». وتكوينُ السطر القائم لا يُطمَس؛ يُملأ الفارغُ وحدَه.
  Future<void> addTableOrderLine({
    required int orderId,
    required int productId,
    required double quantity,
    required double unitPrice,
    double taxRate = 0,
    String? note,
    LineExtras extras = LineExtras.plain,
  }) {
    return transaction(() async {
      await lockOpenTableOrder(orderId);
      final key = orderLineKey(productId, unitPrice, note, extras.unit);
      final existing = (await (select(tableOrderItems)
                ..where((i) => i.tableOrderId.equals(orderId))
                ..where((i) => i.productId.equals(productId))
                ..orderBy([(i) => OrderingTerm.asc(i.id)]))
              .get())
          .where((i) => _keyOf(i) == key)
          .firstOrNull;
      if (existing == null) {
        await into(tableOrderItems).insert(TableOrderItemsCompanion.insert(
          tableOrderId: orderId,
          productId: productId,
          quantity: quantity,
          unitPrice: unitPrice,
          total: quantity * unitPrice,
          taxRate: Value(taxRate),
          notes: Value(key.note),
          unitName: Value(extras.unitName),
          quantityInBase: Value(extras.quantityInBase),
          configJson: Value(extras.config),
          priceListId: Value(extras.priceListId),
          offerId: Value(extras.offerId),
          globalId: Value(UuidV7.generate()),
        ));
      } else {
        final sum = existing.quantity + quantity;
        // لا تُطمَس نسبةٌ محفوظة: تُملأ الخانةُ الفارغةُ فقط.
        final fillsBlankRate = existing.taxRate <= 0 && taxRate > 0;
        final fillsConfig =
            existing.configJson == null && extras.config != null;
        await (update(tableOrderItems)..where((i) => i.id.equals(existing.id)))
            .write(TableOrderItemsCompanion(
          quantity: Value(sum),
          total: Value(sum * existing.unitPrice),
          taxRate: fillsBlankRate ? Value(taxRate) : const Value.absent(),
          configJson:
              fillsConfig ? Value(extras.config) : const Value.absent(),
          priceListId:
              fillsConfig ? Value(extras.priceListId) : const Value.absent(),
          offerId: fillsConfig ? Value(extras.offerId) : const Value.absent(),
        ));
      }
      await _refreshOrderTotal(orderId);
    });
  }

  static OrderLineKey _keyOf(TableOrderItem row) => orderLineKey(row.productId,
      row.unitPrice, row.notes, unitTag(row.unitName, row.quantityInBase));

  Future<void> _refreshOrderTotal(int orderId) async {
    final items = await getTableOrderItems(orderId);
    await (update(tableOrders)..where((o) => o.id.equals(orderId))).write(
      TableOrdersCompanion(
          total: Value(items.fold<double>(0, (s, i) => s + i.total))),
    );
  }

  /// ينقص [quantity] من صنفٍ على الطلب — من أحدث صفٍّ ويحذف ما فرغ. للصنف
  /// أكثرُ من صفٍّ بعد الدمج، وبكلّ تكوينٍ له؛ و[line] يقصره على سطرٍ بعينه.
  /// يعيد ما نُقص فعلاً.
  Future<double> reduceTableOrderProductQuantity(
    int orderId,
    int productId,
    double quantity, {
    OrderLineKey? line,
  }) {
    return transaction(() async {
      await lockOpenTableOrder(orderId);
      final rows = await (select(tableOrderItems)
            ..where((i) => i.tableOrderId.equals(orderId))
            ..where((i) => i.productId.equals(productId))
            ..orderBy([(i) => OrderingTerm.desc(i.id)]))
          .get();
      var remaining = quantity;
      for (final row in rows) {
        if (remaining <= 1e-9) break;
        if (line != null && _keyOf(row) != line) continue;
        final take = remaining < row.quantity ? remaining : row.quantity;
        final left = row.quantity - take;
        if (left <= 1e-9) {
          await (delete(tableOrderItems)..where((i) => i.id.equals(row.id)))
              .go();
        } else {
          await (update(tableOrderItems)..where((i) => i.id.equals(row.id)))
              .write(TableOrderItemsCompanion(
            quantity: Value(left),
            total: Value(left * row.unitPrice),
          ));
        }
        remaining -= take;
      }
      await _refreshOrderTotal(orderId);
      return quantity - remaining;
    });
  }
}
