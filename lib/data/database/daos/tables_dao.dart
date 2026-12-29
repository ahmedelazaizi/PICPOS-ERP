// ---------------------------------------------------------------------------
// TABLES DAO - Restaurant Table and Section Operations
// ---------------------------------------------------------------------------

part of '../database.dart';

extension TablesDao on AppDatabase {
  // -----------------------------------------------------------------------
  // SECTIONS
  // -----------------------------------------------------------------------

  /// Get all active sections
  Future<List<TableSection>> getAllSections() {
    return (select(tableSections)..where((t) => t.isActive.equals(true))).get();
  }

  /// Watch all active sections
  Stream<List<TableSection>> watchAllSections() {
    return (select(
      tableSections,
    )..where((t) => t.isActive.equals(true))).watch();
  }

  /// Create a new section
  Future<int> createSection(String name) {
    return into(
      tableSections,
    ).insert(TableSectionsCompanion.insert(
        name: name, globalId: Value(UuidV7.generate())));
  }

  /// Update section
  Future<void> updateSection(int id, String name) {
    return (update(tableSections)..where((t) => t.id.equals(id))).write(
      TableSectionsCompanion(name: Value(name)),
    );
  }

  /// Delete section (validate if empty first)
  Future<void> deleteSection(int id) async {
    // Check if any active tables exist in this section
    final tables =
        await (select(restaurantTables)
              ..where((t) => t.sectionId.equals(id))
              ..where((t) => t.isActive.equals(true)))
            .get();

    if (tables.isNotEmpty) {
      throw Exception('لا يمكن حذف القسم لأنه يحتوي على طاولات نشطة');
    }

    // Soft delete or hard delete? TableSection has isActive but CreateSection uses Insert.
    // Let's check TableSection definition.
    // Assuming hard delete is fine if we check constraints, OR use isActive if it exists.
    // Looking at defined tables earlier:
    // class TableSections extends Table { ... BoolColumn get isActive ... }
    // So soft delete is better.
    await (update(tableSections)..where((t) => t.id.equals(id))).write(
      const TableSectionsCompanion(isActive: Value(false)),
    );
  }

  // -----------------------------------------------------------------------
  // TABLES
  // -----------------------------------------------------------------------

  /// Watch tables for a specific section
  Stream<List<RestaurantTable>> watchTablesBySection(int sectionId) {
    return (select(restaurantTables)
          ..where((t) => t.sectionId.equals(sectionId))
          ..where((t) => t.isActive.equals(true)))
        .watch();
  }

  /// Watch all tables
  Stream<List<RestaurantTable>> watchAllTables() {
    return (select(
      restaurantTables,
    )..where((t) => t.isActive.equals(true))).watch();
  }

  /// Create a new table
  Future<int> createTable({
    required String name,
    int? sectionId,
    int capacity = 4,
  }) {
    return into(restaurantTables).insert(
      RestaurantTablesCompanion.insert(
        name: name,
        sectionId: Value(sectionId),
        capacity: Value(capacity),
        globalId: Value(UuidV7.generate()),
      ),
    );
  }

  /// Update table status and refresh timer
  Future<void> updateTableStatus(int tableId, String status) {
    return (update(restaurantTables)..where((t) => t.id.equals(tableId))).write(
      RestaurantTablesCompanion(
        status: Value(status),
        lastStatusAt: Value(DateTime.now()),
      ),
    );
  }

  /// Update table info
  Future<void> updateTableInfo(
    int tableId, {
    String? name,
    int? sectionId,
    int? capacity,
  }) {
    return (update(restaurantTables)..where((t) => t.id.equals(tableId))).write(
      RestaurantTablesCompanion(
        name: name != null ? Value(name) : const Value.absent(),
        sectionId: sectionId != null ? Value(sectionId) : const Value.absent(),
        capacity: capacity != null ? Value(capacity) : const Value.absent(),
      ),
    );
  }

  /// Check if table has order history
  Future<bool> tableHasOrders(int tableId) async {
    final orderCount =
        await (selectOnly(tableOrders)
              ..addColumns([tableOrders.id.count()])
              ..where(tableOrders.tableId.equals(tableId)))
            .map((row) => row.read(tableOrders.id.count())!)
            .getSingle();
    return orderCount > 0;
  }

  /// Delete table (with order history check and soft-delete)
  Future<void> deleteTable(int tableId) async {
    // Check for order history before allowing deletion
    final hasOrders = await tableHasOrders(tableId);
    if (hasOrders) {
      throw Exception(
        'لا يمكن حذف هذه الطاولة - لديها سجل طلبات سابق. يمكنك إلغاء تنشيطها بديلاً عن ذلك.',
      );
    }

    // Soft delete - mark as inactive
    await (update(restaurantTables)..where((t) => t.id.equals(tableId))).write(
      const RestaurantTablesCompanion(isActive: Value(false)),
    );
  }

  // -----------------------------------------------------------------------
  // TABLE ORDERS
  // -----------------------------------------------------------------------

  /// يقفل الطلبَ (PG) قبل تغيير بنوده، ويرفض إن أُغلق أو كانت عليه دفعةٌ
  /// معلّقة: وإلا أُغلقت الطاولةُ وعليها صنفٌ بلا فاتورة.
  Future<void> lockOpenTableOrder(int orderId) async {
    if (isPostgres) {
      await customSelect('SELECT id FROM table_orders WHERE id = ? FOR UPDATE',
          variables: [Variable.withInt(orderId)]).get();
    }
    final order = await (select(tableOrders)
          ..where((o) => o.id.equals(orderId)))
        .getSingle();
    if (order.status != 'open' && order.status != 'bill_requested') {
      throw StateError('الطلبُ #$orderId أُغلق (${order.status}) — لا تتغيّر بنودُه');
    }
    final pending = await (select(tableOrderPayments)
          ..where((p) =>
              p.tableOrderId.equals(orderId) & p.status.equals('pending'))
          ..limit(1))
        .getSingleOrNull();
    if (pending != null) {
      throw StateError('على الطلب #$orderId دفعةٌ قيد التحصيل — لا تتغيّر بنودُه');
    }
  }

  /// Get active order for a table
  Future<TableOrder?> getActiveOrderForTable(int tableId) {
    return (select(tableOrders)
          ..where((o) => o.tableId.equals(tableId))
          ..where(
            (o) => o.status.equals('open') | o.status.equals('bill_requested'),
          ))
        .getSingleOrNull();
  }

  /// Watch active order for a table
  Stream<TableOrder?> watchActiveOrderForTable(int tableId) {
    return (select(tableOrders)
          ..where((o) => o.tableId.equals(tableId))
          ..where(
            (o) => o.status.equals('open') | o.status.equals('bill_requested'),
          ))
        .watchSingleOrNull();
  }

  /// Create a new table order.
  ///
  /// حارسٌ أخير: طلبان حيّان على طاولةٍ واحدةٍ يجعلان
  /// [getActiveOrderForTable] — وهي `getSingleOrNull()` — ترمي `StateError`
  /// على **كلّ** قراءةٍ لاحقةٍ للطاولة: الإغلاقُ والإلغاءُ وبطاقةُ الطاولة
  /// ونافذةُ الطلب كلُّها تتوقّف، والطاولةُ تحمل مالاً محصَّلاً ولا تُستعاد
  /// إلا بجراحةٍ على القاعدة. الانتقالاتُ المصونةُ تمرّ عبر
  /// `TableSessionService`، وهذا يحمي ما بقي من مستدعين مباشرين.
  ///
  /// [taxRate] نسبةُ الضريبة **كسريّةً** (0.16) تُنسَخ من إعداد
  /// `pos_default_tax_rate` وتُثبَّت على الطلب لقطةً — اقرأ
  /// `TableOrders.taxRate`. الطبقةُ هنا لا تقرأ الإعدادَ بنفسها، فالمستدعي
  /// يمرّره.
  ///
  /// وافتراضُه صفرٌ ليس «بلا ضريبة» بل «لم تُقرأ نسبةٌ بعد»، ولذلك يحرس
  /// `TableSessionService.setOrderTax` تفعيلَ الضريبة على طلبٍ نسبتُه دون
  /// `TaxRateBounds.minRate`: طلبٌ `taxEnabled=true` بنسبةٍ لا تُحصَّل حالةٌ
  /// تكذب على الكاشير — الزرُّ يقول «مفعلة» ولا ضريبةَ تُحصَّل، ولا حارسَ
  /// يُطلق لأن المحرّكين يتّفقان على الصفر بعد التقريب. تُمنَع عند الكتابة
  /// لا تُكتشَف على الفاتورة.
  ///
  /// والحدُّ ليس الصفرَ منذ v157: `tax_rate > 0` كانت تقبل `0.0000001` فتمرّ
  /// الكذبةُ نفسُها من تحت القيد — اقرأ [TableOrders.customConstraints].
  Future<int> createTableOrder(
    int tableId, {
    int? userId,
    double taxRate = 0,
  }) async {
    return transaction(() async {
      if (isPostgres) {
        await customSelect(
            'SELECT id FROM restaurant_tables WHERE id = ? FOR UPDATE',
            variables: [Variable.withInt(tableId)]).get();
      }
      final existing = await getActiveOrderForTable(tableId);
      if (existing != null) {
        throw StateError(
          'لا يُفتح طلبٌ ثانٍ على الطاولة #$tableId — الطلبُ #${existing.id} '
          'ما زال حيّاً (${existing.status})',
        );
      }

      // Mark table as occupied
      await updateTableStatus(tableId, 'occupied');

      return into(tableOrders).insert(
        TableOrdersCompanion.insert(
          tableId: tableId,
          userId: Value(userId),
          taxEnabled:
              Value(await isNewTableOrderTaxed(getSettingValue, taxRate)),
          taxRate: Value(taxRate),
          openedAt: Value(DateTime.now()),
          globalId: Value(UuidV7.generate()),
          sessionNo: Value(await nextTableSessionNo(this)),
        ),
      );
    });
  }

  /// Add item to table order
  ///
  /// [taxRate] نسبةُ ضريبة الصنف **مئويّةً** (16 لا 0.16) منسوخةً عن
  /// `Products.taxRate` — نفسُ ما تفعله سلّةُ نقطة البيع لحظةَ الإضافة.
  /// العمودُ موجودٌ من قديمٍ وكان يبقى صفراً دائماً، ولذلك لم تُطبَّق نسبةُ
  /// صنفٍ قطُّ على طاولة.
  ///
  /// وعلى الصفِّ القائم **لا تُطمَس نسبةٌ محفوظة**: الموجودةُ لقطةٌ أُخذت
  /// لحظةَ أوّل إضافة، فتغييرُ ضريبة المنتج في منتصف الوجبة لا يُعيد تسعير
  /// ما طُلب قبله. تُملأ الخانةُ الفارغة فقط (صفرٌ ⇐ نسبةٌ موجبة)، وهو ما
  /// يُصلح صفوفَ ما قبل هذه النسخة بلا أثرٍ جانبيّ.
  Future<void> addOrUpdateTableOrderItem({
    required int orderId,
    required int productId,
    required double quantity,
    required double unitPrice,
    double taxRate = 0,
  }) async {
    return transaction(() async {
      await lockOpenTableOrder(orderId);
      final existing = (await (select(tableOrderItems)..where((i) => i.tableOrderId.equals(orderId) & i.productId.equals(productId) & i.unitPrice.equals(unitPrice) & i.quantityInBase.equals(1) & (i.notes.isNull() | i.notes.equals('')))).get()).firstOrNull; // plain rows only; >1 after merge

      if (existing != null) {
        final newQty = existing.quantity + quantity;
        final fillsBlankRate = existing.taxRate <= 0 && taxRate > 0;
        await (update(
          tableOrderItems,
        )..where((i) => i.id.equals(existing.id))).write(
          TableOrderItemsCompanion(
            quantity: Value(newQty),
            total: Value(newQty * unitPrice),
            taxRate: fillsBlankRate ? Value(taxRate) : const Value.absent(),
          ),
        );
      } else {
        await into(tableOrderItems).insert(
          TableOrderItemsCompanion.insert(
            tableOrderId: orderId,
            productId: productId,
            quantity: quantity,
            unitPrice: unitPrice,
            total: quantity * unitPrice,
            taxRate: Value(taxRate),
            notes: const Value(''),
            globalId: Value(UuidV7.generate()),
          ),
        );
      }

      // Update order total
      await _updateTableOrderTotal(orderId);
    });
  }

  /// Remove item from table order by product ID
  Future<void> removeTableOrderItem(int orderId, int productId) async {
    return transaction(() async {
      await lockOpenTableOrder(orderId);
      await (delete(tableOrderItems)
            ..where((i) => i.tableOrderId.equals(orderId))
            ..where((i) => i.productId.equals(productId)))
          .go();

      await _updateTableOrderTotal(orderId);
    });
  }

  /// Remove item from table order by item ID
  Future<void> removeTableOrderItemById(int orderItemId) async {
    return transaction(() async {
      final item = await (select(
        tableOrderItems,
      )..where((i) => i.id.equals(orderItemId))).getSingleOrNull();
      if (item != null) {
        await lockOpenTableOrder(item.tableOrderId);
        await (delete(
          tableOrderItems,
        )..where((i) => i.id.equals(orderItemId))).go();
        await _updateTableOrderTotal(item.tableOrderId);
      }
    });
  }

  /// Update order total based on items
  Future<void> _updateTableOrderTotal(int orderId) async {
    final items = await (select(
      tableOrderItems,
    )..where((i) => i.tableOrderId.equals(orderId))).get();
    final total = items.fold(0.0, (sum, item) => sum + item.total);

    await (update(tableOrders)..where((o) => o.id.equals(orderId))).write(
      TableOrdersCompanion(total: Value(total)),
    );
  }

  /// Get items for a table order
  Future<List<TableOrderItem>> getTableOrderItems(int orderId) {
    return (select(
      tableOrderItems,
    )..where((i) => i.tableOrderId.equals(orderId))).get();
  }

  /// Close/Cancel table order
  Future<void> closeTableOrder(int orderId, int tableId) async {
    await transaction(() async {
      await (update(tableOrders)..where((o) => o.id.equals(orderId))).write(
        TableOrdersCompanion(
          status: const Value('closed'),
          closedAt: Value(DateTime.now()),
        ),
      );

      await updateTableStatus(tableId, 'available');
    });
  }

  /// Request bill for table.
  ///
  /// طلبُ الفاتورة صفةٌ للطلب لا للطاولة — الطاولةُ تبقى على حالتها الحالية.
  /// كانت هذه الدالّةُ تضع الطاولةَ على `'billing'`، وهي إحدى الحالات
  /// الثمانِ التي شُطبت من مفردات الطاولة في v154؛ تركُها كان يُعيد حالةً
  /// ميتةً إلى الجدول من باب الطباعة. `tableId` لم يعد له مستعملٌ هنا بعد
  /// حذف نداء `updateTableStatus` الوحيد الذي احتاجه.
  Future<void> requestTableBill(int orderId) async {
    await (update(tableOrders)..where((o) => o.id.equals(orderId))).write(
      const TableOrdersCompanion(status: Value('bill_requested')),
    );
  }

  /// Clear all items in a table order
  Future<void> clearTableOrderItems(int orderId) async {
    await transaction(() async {
      await lockOpenTableOrder(orderId);
      await (delete(
        tableOrderItems,
      )..where((i) => i.tableOrderId.equals(orderId))).go();
      await _updateTableOrderTotal(orderId);
    });
  }

  /// Transfer an active order from one table to another
  Future<void> transferTableOrder(int fromTableId, int toTableId) async {
    await transaction(() async {
      // 1. Get active order for source table
      final order = await getActiveOrderForTable(fromTableId);
      if (order == null) {
        throw Exception('No active order found on source table');
      }

      // 2. Check if target table is available
      final targetTable = await (select(
        restaurantTables,
      )..where((t) => t.id.equals(toTableId))).getSingle();
      if (targetTable.status != 'available') {
        throw Exception('Target table is not available');
      }

      // 3. Update order's tableId
      await (update(tableOrders)..where((o) => o.id.equals(order.id))).write(
        TableOrdersCompanion(tableId: Value(toTableId)),
      );

      // 4. Update table statuses. طلبُ الفاتورة صفةٌ للطلب لا للطاولة (اقرأ
      // [requestTableBill])، فالهدفُ مشغولٌ لا `'billing'` المشطوبة.
      await updateTableStatus(fromTableId, 'available');
      await updateTableStatus(toTableId, 'occupied');
    });
  }

  /// 3.4: Partial transfer - move specific items (and quantities) from one table order to another
  Future<void> partialTransferTableOrder({
    required int sourceTableId,
    required int targetTableId,
    required Map<int, double> itemQuantities, // Map of itemId -> quantityToMove
  }) async {
    await transaction(() async {
      // 1. Get active order for source table
      final sourceOrder = await getActiveOrderForTable(sourceTableId);
      if (sourceOrder == null) {
        throw Exception('No active order found on source table');
      }

      // 2. Get or create order for target table
      var targetOrder = await getActiveOrderForTable(targetTableId);
      if (targetOrder == null) {
        // Create new order for target table
        // ضريبةُ المصدر تنتقل مع بنوده: الطلبُ المولودُ هنا يحمل نفسَ
        // الأصناف بنفس الأسعار، فلو وُلد بلا ضريبةٍ لَسقطت ضريبتُها بمجرّد
        // النقل — تسريبٌ صامتٌ لا يراه أحد.
        final targetOrderId = await into(tableOrders).insert(
          TableOrdersCompanion.insert(
            tableId: targetTableId,
            taxEnabled: Value(sourceOrder.taxEnabled),
            taxRate: Value(sourceOrder.taxRate),
            openedAt: Value(DateTime.now()),
            globalId: Value(UuidV7.generate()),
            sessionNo: Value(await nextTableSessionNo(this)),
          ),
        );
        targetOrder = await (select(
          tableOrders,
        )..where((o) => o.id.equals(targetOrderId))).getSingle();
        await updateTableStatus(targetTableId, 'occupied');
      }

      // 3. Move/Split selected items to target order
      for (final entry in itemQuantities.entries) {
        final itemId = entry.key;
        final qtyToMove = entry.value;

        final item = await (select(
          tableOrderItems,
        )..where((i) => i.id.equals(itemId))).getSingleOrNull();
        if (item != null &&
            item.tableOrderId == sourceOrder.id &&
            qtyToMove > 0) {
          final double finalQtyToMove = qtyToMove > item.quantity
              ? item.quantity
              : qtyToMove;
          final bool moveFullItem = finalQtyToMove == item.quantity;

          // Same product, price, unit AND text in the target; after a merge there
          // may be more than one row, and a difference in any is another line.
          final existingInTarget =
              (await (select(tableOrderItems)
                    ..where((i) => i.tableOrderId.equals(targetOrder!.id))
                    ..where((i) => i.productId.equals(item.productId))
                    ..where((i) => i.unitPrice.equals(item.unitPrice))
                    ..where(
                        (i) => i.quantityInBase.equals(item.quantityInBase)))
                  .get())
                  .where((i) => (i.notes ?? '') == (item.notes ?? ''))
                  .firstOrNull;

          if (existingInTarget != null) {
            // Merge quantities into existing target item
            final newTargetQty = existingInTarget.quantity + finalQtyToMove;
            await (update(
              tableOrderItems,
            )..where((i) => i.id.equals(existingInTarget.id))).write(
              TableOrderItemsCompanion(
                quantity: Value(newTargetQty),
                total: Value(newTargetQty * existingInTarget.unitPrice),
              ),
            );

            if (moveFullItem) {
              await (delete(
                tableOrderItems,
              )..where((i) => i.id.equals(itemId))).go();
            } else {
              // Deduct from source item
              final newSourceQty = item.quantity - finalQtyToMove;
              await (update(
                tableOrderItems,
              )..where((i) => i.id.equals(itemId))).write(
                TableOrderItemsCompanion(
                  quantity: Value(newSourceQty),
                  total: Value(newSourceQty * item.unitPrice),
                ),
              );
            }
          } else {
            if (moveFullItem) {
              // Move full item record to target order
              await (update(
                tableOrderItems,
              )..where((i) => i.id.equals(itemId))).write(
                TableOrderItemsCompanion(tableOrderId: Value(targetOrder.id)),
              );
            } else {
              // Split: Create new item in target, deduct from source
              // النسبةُ تُنقل مع الجزء المنقول: البندُ المقسومُ نصفان من
              // صنفٍ واحدٍ بسعرٍ واحد، فلا يصحّ أن يخرج نصفُه معفىً.
              await into(tableOrderItems).insert(
                TableOrderItemsCompanion.insert(
                  tableOrderId: targetOrder.id,
                  productId: item.productId,
                  quantity: finalQtyToMove,
                  unitPrice: item.unitPrice,
                  total: finalQtyToMove * item.unitPrice,
                  taxRate: Value(item.taxRate),
                  notes: Value(item.notes),
                  unitName: Value(item.unitName),
                  quantityInBase: Value(item.quantityInBase),
                  configJson: Value(item.configJson),
                  priceListId: Value(item.priceListId),
                  offerId: Value(item.offerId),
                  globalId: Value(UuidV7.generate()),
                ),
              );

              final newSourceQty = item.quantity - finalQtyToMove;
              await (update(
                tableOrderItems,
              )..where((i) => i.id.equals(itemId))).write(
                TableOrderItemsCompanion(
                  quantity: Value(newSourceQty),
                  total: Value(newSourceQty * item.unitPrice),
                ),
              );
            }
          }
        }
      }

      // 4. Update both order totals
      await _updateTableOrderTotal(sourceOrder.id);
      await _updateTableOrderTotal(targetOrder.id);

      // 5. Check if source order has remaining items
      final remainingItems = await getTableOrderItems(sourceOrder.id);
      if (remainingItems.isEmpty) {
        // Close source order and free table
        await closeTableOrder(sourceOrder.id, sourceTableId);
      }
    });
  }

  /// Merge an order from one table into another active order
  Future<void> mergeTableOrders(int sourceTableId, int targetTableId) async {
    return transaction(() async {
      final sourceOrder = await getActiveOrderForTable(sourceTableId);
      final targetOrder = await getActiveOrderForTable(targetTableId);

      if (sourceOrder == null) {
        throw Exception('No active order on source table');
      }
      if (targetOrder == null) {
        throw Exception('No active order on target table');
      }

      final sourceItems = await getTableOrderItems(sourceOrder.id);
      unawaited(DiagnosticLogger.log(
          'TABLE-MERGE', '19/ DAO: بنودُ المصدر=${sourceItems.length}'));

      for (final item in sourceItems) {
        // لا بحثَ عن متشابهٍ في الهدف ولا جمعَ كميّات: البندُ يُنقل كما هو
        // موسوماً بمصدره. جمعُ الكميّات يمحو أصلَ الصنف فيسقط فكُّ الدمج
        // والطباعةُ المجمَّعة ونسبةُ الصنف إلى نادله.
        await (update(tableOrderItems)..where((i) => i.id.equals(item.id)))
            .write(TableOrderItemsCompanion(
          tableOrderId: Value(targetOrder.id),
          sourceTableOrderId: Value(item.sourceTableOrderId ?? sourceOrder.id),
        ));
      }

      unawaited(DiagnosticLogger.log('TABLE-MERGE', '20/ DAO: البنودُ نُقلت'));

      // Mark source order as merged
      await (update(
        tableOrders,
      )..where((o) => o.id.equals(sourceOrder.id))).write(
        TableOrdersCompanion(
          status: const Value('closed'),
          mergedToId: Value(targetOrder.id),
          closedAt: Value(DateTime.now()),
        ),
      );
      unawaited(
          DiagnosticLogger.log('TABLE-MERGE', '21/ DAO: المصدرُ أُغلق'));

      // Update both totals
      await _updateTableOrderTotal(sourceOrder.id); // Should be 0
      await _updateTableOrderTotal(targetOrder.id);
      unawaited(
          DiagnosticLogger.log('TABLE-MERGE', '22/ DAO: الإجماليّاتُ حُدّثت'));

      // Release source table
      await updateTableStatus(sourceTableId, 'available');
      unawaited(DiagnosticLogger.log(
          'TABLE-MERGE', '23/ DAO: الطاولةُ حُرّرت — انتهى'));
    });
  }

  // ---------------------------------------------------------------------------
  // TABLES REPORT
  // ---------------------------------------------------------------------------

  /// طلباتُ الطاولات في مدىً زمنيّ، جاهزةً لـ`aggregateTablesReport`.
  ///
  /// **الترشيحُ هنا لا في العرض** — بما فيه [allowedBranchIds]: صفُّ فرعٍ آخر
  /// يصل الشاشةَ ثم يُخفى تسريبٌ لا ترشيح.
  ///
  /// [branchIds] اختيارُ المستخدم (فرعٌ أو فروعُ منطقة)، و[allowedBranchIds]
  /// سقفُ صلاحيته. عقدُ الأخير نفسُ عقد `getSalesByDateRange`:
  ///   • `null` → لا حدّ (وصولٌ كامل)
  ///   • `{}`   → لا صفوف (فشلٌ مقفول)
  ///   • `{ids}`→ تلك الفروعُ وما لا فرعَ له
  ///
  /// والاستبعادُ هنا لا هناك: `status = 'cancelled'` يحمل `closedAt` كذلك
  /// (‏`TableSessionService.cancelOrder`)، فيبدو للتجميع الخالص جلسةً مغلقةً
  /// ويدخل الإيرادَ بمالٍ لم يُحصَّل قطّ. الاستعلامُ يقرّر **ما الجلسة**،
  /// والنموذجُ الخالص يقرّر **كيف تُجمَع**.
  Future<List<TableOrderInput>> getTableOrdersForReport({
    required DateTime from,
    required DateTime to,
    int? sectionId,
    int? tableId,
    int? userId,
    Set<int>? branchIds,
    Set<int>? allowedBranchIds,
  }) async {
    final query = select(tableOrders).join([
      innerJoin(
        restaurantTables,
        restaurantTables.id.equalsExp(tableOrders.tableId),
      ),
    ])
      ..where(tableOrders.openedAt.isBetweenValues(from, to))
      ..where(tableOrders.status.equals('cancelled').not());

    if (sectionId != null) {
      query.where(restaurantTables.sectionId.equals(sectionId));
    }
    if (tableId != null) {
      query.where(tableOrders.tableId.equals(tableId));
    }
    if (userId != null) {
      query.where(tableOrders.userId.equals(userId));
    }
    if (branchIds != null) {
      query.where(_tableOrderInBranches(branchIds));
    }
    if (allowedBranchIds != null) {
      query.where(_tableOrderInBranches(allowedBranchIds));
    }

    query.orderBy([OrderingTerm.desc(tableOrders.openedAt)]);

    final rows = await query.get();
    final scopes = [?branchIds, ?allowedBranchIds];
    // بلا فاتورةٍ لا يُعرف فرعُه في SQL.
    final branches = scopes.isEmpty
        ? const <int, int>{}
        : await tableOrderBranches([
            for (final row in rows)
              if (row.readTable(tableOrders) case final o
                  when o.paidAmount <= 0)
                o,
          ]);
    return [
      for (final row in rows)
        if (branches[row.readTable(tableOrders).id] case final branch
            when branch == null || scopes.every((ids) => ids.contains(branch)))
          _toTableOrderInput(
            row.readTable(tableOrders),
            row.readTable(restaurantTables),
          ),
    ];
  }

  /// `الطاولة ← الفروع` التي فوترت على قاعتها (قسمِها) في آخر 2000 دفعة.
  /// الغائبةُ لم تُفوتَر بعد، وذاتُ الفرعين مشتركة.
  Future<Map<int, Set<int>>> tableBranches() async {
    final section = {
      for (final t in await select(restaurantTables).get()) t.id: t.sectionId,
    };
    Object hall(int id) => section[id] ?? 'table $id';
    final halls = <Object, Set<int>>{};
    for (final r in await customSelect(
      'SELECT DISTINCT o.table_id AS t, COALESCE(i.branch_id, w.branch_id) AS b '
      'FROM table_order_payments p JOIN table_orders o ON o.id = p.table_order_id '
      'JOIN sales_invoices i ON i.id = p.invoice_id '
      'LEFT JOIN warehouses w ON w.id = i.warehouse_id '
      'WHERE p.id > (SELECT MAX(id) - 2000 FROM table_order_payments)',
    ).get()) {
      final branch = r.readNullable<int>('b');
      if (branch != null) (halls[hall(r.read<int>('t'))] ??= {}).add(branch);
    }
    return {for (final id in section.keys) id: ?halls[hall(id)]};
  }

  /// `الطلب ← فرعُه` من قاعته، ثم من فرع من فتحه؛ والغائبُ لا يُعرف فرعُه.
  Future<Map<int, int>> tableOrderBranches(Iterable<TableOrder> orders) async {
    final halls = await tableBranches();
    final openers = <int, List<int>>{};
    return {
      for (final o in orders)
        if (halls[o.tableId] ??
                (o.userId == null
                    ? null
                    : openers[o.userId!] ??=
                        await getUserAccessibleBranchIds(o.userId!))
            case final Iterable<int> b when b.length == 1)
          o.id: b.first,
    };
  }

  /// «هذا الطلبُ يخصّ أحدَ [ids]؟» — و`table_orders` لا عمودَ فرعٍ فيه.
  ///
  /// فرعُ الطلب يأتي من فاتورته: `table_order_payments → sales_invoices
  /// .branch_id`، وهو العمودُ الذي تُختم به كلُّ فاتورةٍ لحظةَ الإصدار.
  ///
  /// والشقُّ الثاني (`notExists`) الطلبُ الذي لم تصدر له فاتورةٌ بعد: يمرّ من
  /// هنا، ويقرّره بعدها [tableOrderBranches]. ومن لا يُعرف فرعُه يبقى مرئياً.
  Expression<bool> _tableOrderInBranches(Set<int> ids) {
    // مجموعةٌ فارغةٌ = «لا فرعَ مسموحاً» ⇒ لا صفوف. فشلٌ مقفولٌ لا مفتوح.
    if (ids.isEmpty) return const Constant(false);

    final stampedInScope = existsQuery(
      selectOnly(tableOrderPayments).join([
        innerJoin(
          salesInvoices,
          salesInvoices.id.equalsExp(tableOrderPayments.invoiceId),
        ),
      ])
        ..addColumns([tableOrderPayments.id])
        ..where(tableOrderPayments.tableOrderId.equalsExp(tableOrders.id) &
            salesInvoices.branchId.isIn(ids)),
    );

    final neverStamped = notExistsQuery(
      selectOnly(tableOrderPayments).join([
        innerJoin(
          salesInvoices,
          salesInvoices.id.equalsExp(tableOrderPayments.invoiceId),
        ),
      ])
        ..addColumns([tableOrderPayments.id])
        ..where(tableOrderPayments.tableOrderId.equalsExp(tableOrders.id) &
            salesInvoices.branchId.isNotNull()),
    );

    return stampedInScope | neverStamped;
  }

  /// جسرُ الصفِّ إلى النوع الخالص.
  ///
  /// والخصمُ يمرّ من **المحرّك الواحد** (`TableOrderTotals.compute`) لا من
  /// صيغةٍ منسوخةٍ في SQL: قاعدةُ الخصم دالّةٌ في المجمل ونوعِه وقيمته
  /// وحدَها — بما فيها القصُّ عند المجمل — فسطرٌ واحدٌ صافيه `total` يكفي
  /// لاستخراجها بلا قراءة البنود. ونسخُها هنا كان يصنع محرّكاً ثانياً
  /// لطاولةٍ واحدة، وهو بعينه ما عالجه `table_order_totals.dart`.
  TableOrderInput _toTableOrderInput(TableOrder order, RestaurantTable table) {
    final totals = TableOrderTotals.compute(
      lines: [TableOrderLine(quantity: 1, unitPrice: order.total)],
      discountType: order.discountType,
      discountValue: order.discountValue,
    );
    return TableOrderInput(
      // معرّفُ الطلب لا الطاولة: `mergedToId` يشير إلى طلبٍ، وبه وحدَه يعرف
      // التجميعُ أيَّ صفٍّ يستضيف ضيوفَ المدموج.
      id: order.id,
      tableId: order.tableId,
      tableName: table.name,
      total: order.total,
      guestCount: order.guestCount,
      discount: totals.discount,
      openedAt: order.openedAt,
      closedAt: order.closedAt,
      mergedToId: order.mergedToId,
    );
  }
}
