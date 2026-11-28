// ═══════════════════════════════════════════════════════════════════════════
// Sales Orders DAO Extension
// ═══════════════════════════════════════════════════════════════════════════
// Provides CRUD and workflow methods for sales order management.
//
// Status flow: draft → sent → confirmed → delivered → (converted to invoice)
//            ↘ cancelled

part of '../database.dart';

extension SalesOrdersDao on AppDatabase {
  // -----------------------------------------------------------------------
  // WATCH / READ
  // -----------------------------------------------------------------------

  /// Watch all sales orders, sorted by newest first
  Stream<List<SalesOrderData>> watchSalesOrders() {
    return (select(salesOrders)
          ..orderBy([(so) => OrderingTerm.desc(so.createdAt)]))
        .watch();
  }

  /// Watch sales orders filtered by status
  Stream<List<SalesOrderData>> watchSalesOrdersByStatus(String status) {
    return (select(salesOrders)
          ..where((so) => so.status.equals(status))
          ..orderBy([(so) => OrderingTerm.desc(so.createdAt)]))
        .watch();
  }

  /// P3-ج3: معرّفاتُ الطلبات التي فُوتر بعضُ أي سطرٍ منها (`invoiced_qty` > 0)
  /// — لتسمية العرض «مفوتر جزئياً» للملغى. للقراءة فقط.
  Stream<Set<int>> watchSalesOrderIdsWithInvoicedQty() {
    return customSelect(
      'SELECT DISTINCT order_id FROM sales_order_items WHERE invoiced_qty > 0',
      readsFrom: {salesOrderItems},
    ).watch().map((rows) => {for (final r in rows) r.read<int>('order_id')});
  }

  /// Get single SO by ID
  Future<SalesOrderData?> getSalesOrderById(int id) {
    return (select(salesOrders)..where((so) => so.id.equals(id)))
        .getSingleOrNull();
  }

  /// Get items for a sales order
  Future<List<SalesOrderItem>> getSalesOrderItems(int orderId) {
    return (select(salesOrderItems)
          ..where((i) => i.orderId.equals(orderId)))
        .get();
  }

  /// Watch items for a sales order
  Stream<List<SalesOrderItem>> watchSalesOrderItems(int orderId) {
    return (select(salesOrderItems)
          ..where((i) => i.orderId.equals(orderId)))
        .watch();
  }

  /// Generate next SO number
  Future<String> _nextSONumber() => allocateDocumentNumber(this,
      prefix: 'SO-', table: 'sales_orders', column: 'order_number', width: 5);

  // -----------------------------------------------------------------------
  // CREATE / UPDATE / DELETE
  // -----------------------------------------------------------------------

  /// Create a new sales order with items
  Future<int> createSalesOrder({
    int? customerId,
    required int warehouseId,
    required DateTime orderDate,
    DateTime? expectedDate,
    String? notes,
    int? costCenterId,
    required List<SalesOrderItemsCompanion> items,
    // 062 (D1-004): caller's userId for the overrideCreditLimit gate.
    int? userId,
  }) async {
    double subtotal = 0;
    for (final item in items) {
      subtotal += item.total.value;
    }

    // Credit limit check (always, regardless of mode)
    // 062 (D1-004): allow override for users with overrideCreditLimit.
    if (customerId != null && subtotal > 0.01) {
      final customer = await getPartyById(customerId);
      if (customer != null && customer.creditLimit > 0) {
        final projectedBalance = customer.balance + subtotal;
        if (projectedBalance > customer.creditLimit) {
          final hasOverride = await permissionEnforcer.hasCriticalOp(
            userId, PermissionCodes.overrideCreditLimit);
          if (!hasOverride) {
            throw Exception(
              'تجاوز العميل الحد الائتماني المسموح به\n'
              'الرصيد الحالي: ${customer.balance.toStringAsFixed(2)}\n'
              'قيمة الطلب: ${subtotal.toStringAsFixed(2)}\n'
              'الحد المسموح: ${customer.creditLimit.toStringAsFixed(2)}',
            );
          }
          unawaited(DiagnosticLogger.log('CREDIT-OVERRIDE',
              'sales-order user=$userId customer=${customer.id} '
              'projected=$projectedBalance limit=${customer.creditLimit}'));
        }
      }
    }

    final orderGid = UuidV7.generate();

    if (SyncInterceptor.isClientMode) {
      final orderData = {
        'globalId': orderGid,
        // تلميحٌ فقط (لا يُقدّم العدّاد): الخادم هو من يخصّص الرقم الفعلي.
        'orderNumber': await peekDocumentNumber(this,
            prefix: 'SO-',
            table: 'sales_orders',
            column: 'order_number',
            width: 5),
        'customerId': customerId,
        'warehouseId': warehouseId,
        'orderDate': orderDate.toIso8601String(),
        'expectedDate': expectedDate?.toIso8601String(),
        'subtotal': subtotal,
        'total': subtotal,
        'notes': notes,
        'costCenterId': costCenterId,
      };
      final itemMaps = items.map((item) {
        final hasGid = item.globalId.present && (item.globalId.value?.isNotEmpty ?? false);
        return {
          'globalId': hasGid ? item.globalId.value : UuidV7.generate(),
          'productId': item.productId.value,
          'quantity': item.quantity.value,
          'unitPrice': item.unitPrice.value,
          'total': item.total.value,
        };
      }).toList();
      final serverId = await SyncInterceptor.instance?.createSalesOrder(orderData, itemMaps);
      if (serverId != null) return serverId;
    }

    return transaction(() async {
      // الرقمُ يُحجز داخل معاملة الإدخال (لا سباق بين استدعاءين).
      final orderId = await into(salesOrders).insert(
        SalesOrdersCompanion.insert(
          orderNumber: await _nextSONumber(),
          customerId: Value(customerId),
          warehouseId: warehouseId,
          orderDate: orderDate,
          expectedDate: Value(expectedDate),
          subtotal: Value(subtotal),
          total: Value(subtotal),
          notes: Value(notes),
          costCenterId: Value(costCenterId),
          globalId: Value(orderGid),
          // P5-أ: المنشئ يُحفظ (تدقيق، وأساسٌ للمحرك القادم)؛ لا يُكتب إن لم يُعرف.
          userId: Value(userId != null && userId > 0 ? userId : null),
        ),
      );
      for (final item in items) {
        final hasGid = item.globalId.present && (item.globalId.value?.isNotEmpty ?? false);
        final itemWithGid = hasGid
            ? item.copyWith(orderId: Value(orderId))
            : item.copyWith(orderId: Value(orderId), globalId: Value(UuidV7.generate()));
        await into(salesOrderItems).insert(itemWithGid);
      }
      return orderId;
    });
  }

  /// Update SO status
  Future<void> updateSalesOrderStatus(int orderId, String newStatus,
      {int? userId, String? reason}) async {
    // الإلغاءُ مساراً واحداً: سببٌ إلزامي (يُرفض قبل أي إرسال) وختم cancelled_at/by.
    if (newStatus == 'cancelled') {
      return cancelSalesOrder(orderId, reason: reason, userId: userId);
    }
    return transaction(() async {
      final so = await getSalesOrderById(orderId);
      if (so == null) throw Exception('طلب بيع غير موجود');
      final currentStatus = so.status;

      if (currentStatus == newStatus) return;
      // QA بند ٢: انتقالٌ غير مسموح (مثلاً من «مفوتر») يُرفَض بوضوح بدل حجزٍ مزدوج.
      if (currentStatus == 'delivered' || newStatus == 'delivered') {
        throw Exception('لا يمكن نقل طلب البيع من «$currentStatus» إلى «$newStatus»');
      }
      // P3-ج2: المفوترُ جزئياً لا يُعاد إلى مسودة ولا يُعاد تفعيله بعد إلغاء
      // جزئه غير المفوتر (الفواتيرُ المصدَرة قائمة؛ الباقي مُلغى).
      if ((newStatus != 'cancelled' && newStatus != 'confirmed') ||
          currentStatus == 'cancelled') {
        final invoiced = await customSelect(
          'SELECT COUNT(*) AS c FROM sales_order_items '
          'WHERE order_id = ? AND invoiced_qty > ?',
          variables: [Variable<int>(orderId), const Variable<double>(_kSoQtyEps)],
        ).getSingle();
        if ((invoiced.data['c'] as num).toInt() > 0) {
          throw Exception(
              'لا يمكن نقل طلب بيع مفوتر جزئياً من «$currentStatus» إلى «$newStatus»');
        }
      }

      // قرار الشركة 24/11/2026 (ب-1): طلب البيع لا يحجز الكميات مطلقاً ولا
      // يمسّ المخزون ولا القيود؛ التحقق من توفر المخزون عند إصدار الفاتورة.
      if (SyncInterceptor.isClientMode) {
        await SyncInterceptor.instance?.updateSalesOrderStatus(orderId, newStatus);
      }
      await (update(salesOrders)..where((so) => so.id.equals(orderId))).write(
          SalesOrdersCompanion(
        status: Value(newStatus),
        // §5: اكتمالُ الاعتماد وختمُ من اعتمد/ألغى (الإلغاءُ بسببٍ: cancelSalesOrder).
        approvedAt: newStatus == 'confirmed'
            ? Value(DateTime.now())
            : const Value.absent(),
        approvedBy: newStatus == 'confirmed' && userId != null
            ? Value(userId)
            : const Value.absent(),
        cancelledAt: newStatus == 'cancelled'
            ? Value(DateTime.now())
            : const Value.absent(),
        cancelledBy: newStatus == 'cancelled' && userId != null
            ? Value(userId)
            : const Value.absent(),
      ));
    });
  }

  /// Delete a draft SO (only drafts can be deleted)
  Future<void> deleteSalesOrder(int orderId) async {
    final so = await getSalesOrderById(orderId);
    if (so == null) throw Exception('طلب بيع غير موجود');
    if (so.status != 'draft') throw Exception('لا يمكن حذف طلب بيع غير مسودة');

    if (SyncInterceptor.isClientMode) {
      await SyncInterceptor.instance?.deleteSalesOrder(orderId);
    }
    await deleteDraftSalesOrderRows(orderId);
  }

  /// حذفُ مسودةٍ مادياً (للمضيف وللمحلي): **المسودةُ فقط** (المرسلُ والمعتمد
  /// والمفوترُ والملغى لا تُحذف مادياً: أ-9). المسودةُ المشتقّةُ من عرضٍ يُخفَّض
  /// `converted_qty` للعرض المصدر في المعاملة نفسها (§10 «عميل 200 يحذف طلباً
  /// مشتقّاً») فيعود العرضُ «معتمداً» إن كان «محوَّلاً كلياً»؛ ورابطُ العرض
  /// يزول بحذف الطلب.
  Future<void> deleteDraftSalesOrderRows(int orderId) => transaction(() async {
        final so = await getSalesOrderById(orderId);
        if (so == null) throw Exception('طلب بيع غير موجود');
        if (so.status != 'draft') throw Exception('لا يمكن حذف طلب بيع غير مسودة');
        final qid = so.quotationId;
        if (qid != null) {
          final soItems = await getSalesOrderItems(orderId);
          final qItems = await getQuotationItems(qid);
          for (final s in soItems) {
            var left = s.quantity;
            for (final q in qItems) {
              if (left <= _kSoQtyEps) break;
              if (q.productId != s.productId || q.convertedQty <= _kSoQtyEps) continue;
              final dec = left < q.convertedQty ? left : q.convertedQty;
              await customUpdate(
                'UPDATE quotation_items SET converted_qty = converted_qty - ? '
                'WHERE id = ? AND converted_qty - ? >= 0',
                variables: [
                  Variable<double>(dec),
                  Variable<int>(q.id),
                  Variable<double>(dec)
                ],
                updates: {quotationItems},
              );
              left -= dec;
            }
            // إعادة القراءة كي لا يُخصم السطرُ نفسه مرتين لصنفٍ مكرَّر.
            qItems
              ..clear()
              ..addAll(await getQuotationItems(qid));
          }
          final fresh = await getQuotationItems(qid);
          final q = await getQuotationById(qid);
          if (q != null && q.status == 'converted') {
            final covered = fresh.isNotEmpty &&
                fresh.every((i) => i.quantity - i.convertedQty <= _kSoQtyEps);
            if (!covered) {
              await (update(quotations)..where((t) => t.id.equals(qid)))
                  .write(const QuotationsCompanion(status: Value('approved')));
            }
          }
        }
        await (delete(salesOrderItems)..where((i) => i.orderId.equals(orderId))).go();
        await (delete(salesOrders)..where((so) => so.id.equals(orderId))).go();
      });

  /// Convert SO to Sales Invoice — **التحويل الكلي**: حالةٌ خاصّة من الجزئي
  /// (كلُّ الأسطر بكمياتها المتبقّية). سلوكُه القائم محفوظ: طلبٌ مفوترٌ يعيد
  /// فاتورتَه ولا يُنشئ ثانية. P3-ج3 (قرار المالك 2026-11-26): يشترط الاعتماد
  /// كالجزئي (المسودة/المرسَل يُرفضان بالرسالة نفسها).
  Future<int> convertSOToInvoice(int orderId) =>
      convertSalesOrderToInvoice(orderId, requireApproved: true);

  /// P3-ج2 (1): تحويلٌ **جزئيّ** إلى فاتورة. [lines]: `sales_order_items.id` ←
  /// الكمية (≤ المتبقي = quantity − invoiced_qty)، و`null` ⇒ كلُّ المتبقي.
  ///
  /// داخل معاملةٍ واحدة: قفل صفّ الطلب (PG: `FOR UPDATE`) ← تحديثٌ شرطيٌّ لكلّ
  /// سطر `invoiced_qty = invoiced_qty + ? WHERE invoiced_qty + ? <= quantity`
  /// (`rowsAffected = 0` ⇒ «تم تحويله مسبقاً» وتتراجع المعاملة كلُّها ولا
  /// فاتورة) ← الفاتورة بالمخزون وسقف الائتمان القائمين ← `sales_order_id`
  /// على الفاتورة ← `converted_to_invoice_id` = **آخر** فاتورة ← الحالةُ
  /// `delivered` فقط إن غُطّيت كلُّ الأسطر بالكمية الكاملة وإلا تبقى كما هي.
  Future<int> convertSalesOrderToInvoice(
    int orderId, {
    Map<int, double>? lines,
    bool requireApproved = true,
    int? userId,
  }) async {
    return transaction(() async {
      if (isPostgres) {
        await customSelect('SELECT id FROM sales_orders WHERE id = ? FOR UPDATE',
            variables: [Variable<int>(orderId)]).get();
      }
      final so = await getSalesOrderById(orderId);
      if (so == null) throw Exception('طلب بيع غير موجود');
      final items = await getSalesOrderItems(orderId);
      final anyInvoiced = items.any((i) => i.invoicedQty > _kSoQtyEps);
      // QA بند ٢: آمنُ التكرار — طلبٌ مفوترٌ يعيد فاتورتَه ولا يُنشئ ثانية.
      // (الكلّي فقط؛ المفوترُ جزئياً يُكمَل بالمتبقّي لا يعيد آخر فاتورة.)
      if (lines == null &&
          so.convertedToInvoiceId != null &&
          (so.status == 'delivered' || !anyInvoiced)) {
        return so.convertedToInvoiceId!;
      }
      if (so.status == 'cancelled') throw Exception('لا يمكن تحويل طلب بيع ملغي');
      if (requireApproved && so.status != 'confirmed') {
        throw Exception('لا يُحوَّل إلا طلب بيع معتمد (الحالة «${so.status}»)');
      }

      // الاختيار: (سطر، كمية).
      final selection = <(SalesOrderItem, double)>[];
      if (lines == null) {
        for (final i in items) {
          final rem = i.quantity - i.invoicedQty;
          if (rem > _kSoQtyEps) selection.add((i, rem));
        }
      } else {
        final byId = {for (final i in items) i.id: i};
        lines.forEach((id, q) {
          final i = byId[id];
          if (i == null) throw Exception('سطر غير تابع لهذا الطلب');
          if (q.isNaN || q <= _kSoQtyEps) {
            throw Exception('كمية التحويل يجب أن تكون موجبة');
          }
          selection.add((i, q));
        });
      }
      if (selection.isEmpty) throw Exception(kSoAlreadyConverted);

      // DEFECT-010: التحويل آجل بالكامل ⇒ يحتاج عميلاً حقيقياً.
      final soCustomer = so.customerId;
      if (so.total > 0.01 &&
          (soCustomer == null || await isCashCustomer(soCustomer))) {
        throw Exception('customer_required_for_credit — '
            'تحويل طلب البيع إلى فاتورة آجلة يتطلّب عميلاً غير العميل النقدي');
      }

      // تحديثٌ شرطي لكلّ سطر: لا تحويل مكرَّر ولا تجاوزُ الكمية.
      for (final (item, q) in selection) {
        final n = await customUpdate(
          'UPDATE sales_order_items SET invoiced_qty = invoiced_qty + ? '
          'WHERE id = ? AND order_id = ? AND invoiced_qty + ? <= quantity + ?',
          variables: [
            Variable<double>(q),
            Variable<int>(item.id),
            Variable<int>(orderId),
            Variable<double>(q),
            const Variable<double>(_kSoQtyEps),
          ],
          updates: {salesOrderItems},
        );
        if (n == 0) throw Exception(kSoAlreadyConverted);
      }

      // Get user or fallback to first user (auditors prefer explicit user, but for conversion we might need a system/default user)
      final defaultUser = userId ?? (await (select(users)..limit(1)).getSingleOrNull())?.id;
      if (defaultUser == null) throw Exception('لا يوجد مستخدمين في النظام لإجراء التحويل');

      // Resolve branchId from warehouse to maintain branch isolation
      final warehouse = await (select(warehouses)..where((w) => w.id.equals(so.warehouseId))).getSingleOrNull();
      final branchId = warehouse?.branchId;

      // أسطر الفاتورة: الكمية المختارة وقيمتها بنسبتها من السطر.
      var selectedValue = 0.0;
      final invoiceItems = <SalesInvoiceItemsCompanion>[];
      for (final (item, q) in selection) {
        final whole = (q - item.quantity).abs() <= _kSoQtyEps;
        final lineTotal = whole || item.quantity <= 0
            ? item.total
            : ((item.total * q / item.quantity) * 100).roundToDouble() / 100;
        selectedValue += lineTotal;
        invoiceItems.add(SalesInvoiceItemsCompanion.insert(
          invoiceId: 0, // Placeholder — overwritten by createSalesInvoice
          productId: item.productId,
          quantity: q,
          unitPrice: item.unitPrice,
          total: lineTotal,
          discount: Value(item.discount),
          // costPrice will be auto-resolved from WAC in createSalesInvoice
        ));
      }

      // رأسُ الفاتورة: كاملٌ (حرفياً كالقديم) إن غطّى التحويلُ الطلبَ كلَّه دفعةً
      // واحدة، وإلا نسبةُ القيمة؛ والتحويلُ المُكمِل يأخذ الباقي من الرأس.
      final allValue = items.fold<double>(0, (s, i) => s + i.total);
      final coversAllNow = items.every((i) => selection.any((s) => s.$1.id == i.id && (s.$2 - i.quantity).abs() <= _kSoQtyEps));
      var subtotal = so.subtotal, discount = so.discount, tax = so.tax, total = so.total;
      if (!coversAllNow) {
        double part(double h) =>
            allValue <= 0 ? h : ((h * selectedValue / allValue) * 100).roundToDouble() / 100;
        subtotal = part(so.subtotal);
        discount = part(so.discount);
        tax = part(so.tax);
        total = part(so.total);
        final completes = items.every((i) =>
            i.quantity - i.invoicedQty - (selection.where((s) => s.$1.id == i.id).fold<double>(0, (a, s) => a + s.$2)) <= _kSoQtyEps);
        if (completes) {
          final prior = await customSelect(
            'SELECT COALESCE(SUM(subtotal),0) AS s, COALESCE(SUM(discount),0) AS d, '
            'COALESCE(SUM(tax),0) AS t, COALESCE(SUM(total),0) AS tt '
            'FROM sales_invoices WHERE sales_order_id = ?',
            variables: [Variable<int>(orderId)],
          ).getSingle();
          double rest(double h, String k) {
            final r = h - (prior.data[k] as num).toDouble();
            return r < 0 ? 0.0 : (r * 100).roundToDouble() / 100;
          }
          subtotal = rest(so.subtotal, 's');
          discount = rest(so.discount, 'd');
          tax = rest(so.tax, 't');
          total = rest(so.total, 'tt');
        }
      }

      // CREATION VIA HARDENED DAO (SalesMutationsDao)
      // This ensures accounting (Autopost), Inventory (Stock adjust), and Treasury (Safe) are handled.
      // Note: we pass paid=0 as it's typically a credit invoice upon conversion unless specified.
      final invoiceId = await createSalesInvoice(
        customerId: so.customerId,
        warehouseId: so.warehouseId,
        userId: defaultUser,
        subtotal: subtotal,
        discount: discount,
        tax: tax,
        total: total,
        paid: 0, 
        paymentMethod: 'credit',
        notes: 'تم التحويل من طلب بيع ${so.orderNumber}',
        items: invoiceItems,
        // DEFECT-024: same path as a normal invoice — recipe items deduct only
        // their components, the entry is written once AFTER the consumption.
        deferAutoPost: true,
        recipeComponentsOnly: true,
      );
      await consumeRecipeAndPostSale(invoiceId, branchId: branchId);
      // §4: رابطُ الفاتورة بالطلب المصدر (يتعدّد للطلب الواحد).
      await customUpdate(
        'UPDATE sales_invoices SET sales_order_id = ? WHERE id = ?',
        variables: [Variable<int>(orderId), Variable<int>(invoiceId)],
        updates: {salesInvoices},
      );

      // الحالة: delivered فقط إن غُطّيت كلُّ الأسطر كاملةً؛ المفوترُ جزئياً يبقى كما هو.
      final fresh = await getSalesOrderItems(orderId);
      final covered = fresh.isNotEmpty &&
          fresh.every((i) => i.quantity - i.invoicedQty <= _kSoQtyEps);
      final linked = await (update(salesOrders)
            ..where((o) => o.id.equals(orderId) & o.status.equals(so.status)))
          .write(SalesOrdersCompanion(
        status: Value(covered ? 'delivered' : so.status),
        convertedToInvoiceId: Value(invoiceId), // آخر فاتورة (توافق عميل 200)
      ));
      if (linked == 0) {
        throw Exception(kSoAlreadyConverted);
      }

      return invoiceId;
    });
  }

  /// P3-ج2 (2): إلغاء الطلب بسببٍ إلزامي. مفوترٌ كلياً (`delivered`) ⇒ مرفوض؛
  /// مفوترٌ جزئياً ⇒ يُلغى **الجزءُ غير المفوتر فقط**: تبقى الفواتيرُ المصدَرة
  /// و`invoiced_qty` كما هي، وتصير الحالةُ `cancelled` (انظر تقرير P3-ج2: لا
  /// حالةَ جديدة بقرار الوثيقة). يكتب cancelled_at/by وcancel_reason.
  Future<void> cancelSalesOrder(int orderId,
      {required String? reason, int? userId}) async {
    final r = reason?.trim() ?? '';
    if (r.isEmpty) throw Exception('سبب الإلغاء إلزامي');
    if (r.length > 500) throw Exception('سبب الإلغاء أطول من 500 حرف');
    await transaction(() async {
      final so = await getSalesOrderById(orderId);
      if (so == null) throw Exception('طلب بيع غير موجود');
      if (so.status == 'cancelled') return;
      if (so.status == 'delivered') {
        throw Exception('لا يمكن إلغاء طلب بيع مفوتر كلياً');
      }
      // وضع العميل: يصل السببُ المضيفَ (هو الحكَم) ثم يُكتب محلياً.
      if (SyncInterceptor.isClientMode) {
        await SyncInterceptor.instance
            ?.updateSalesOrderStatus(orderId, 'cancelled', reason: r);
      }
      final n = await (update(salesOrders)
            ..where((o) => o.id.equals(orderId) & o.status.equals(so.status)))
          .write(SalesOrdersCompanion(
        status: const Value('cancelled'),
        cancelReason: Value(r),
        cancelledAt: Value(DateTime.now()),
        cancelledBy: Value(userId),
      ));
      if (n == 0) throw Exception('تغيّرت حالة الطلب — أعد المحاولة');
    });
  }
}

/// سماحُ المقارنة العشرية لكميات التحويل (1.4 متر).
const double _kSoQtyEps = 1e-9;

/// رسالة المنع من التحويل المكرر (أ-9).
const String kSoAlreadyConverted = 'تم تحويله مسبقاً';

/// DEFECT-024/025: consume recipe components for a sale created with
/// `deferAutoPost` + `recipeComponentsOnly`, then write the ONE sale entry
/// (R1: posting after consumption). Runs inside the caller's transaction.
extension SaleRecipeConsumption on AppDatabase {
  Future<void> consumeRecipeAndPostSale(int invoiceId, {int? branchId}) async {
    final sale = await getSalesInvoiceById(invoiceId);
    if (sale == null) throw StateError('invoice #$invoiceId not found');
    final lines = await getSalesInvoiceItems(invoiceId);
    final policy = await StockShortagePolicyService.resolveWith(
      get: getSettingValue,
      terminalId: null,
      branchId: branchId,
    );
    await applyAutoDepleteForSale(
      saleInvoiceId: invoiceId,
      items: [
        for (final it in lines)
          SaleLineRef(
            saleItemId: it.id,
            productId: it.productId,
            qty: it.quantity * (it.quantityInBase > 0 ? it.quantityInBase : 1.0),
            warehouseId: sale.warehouseId,
          ),
      ],
      branchId: branchId,
      shortagePolicy: policy.wireName,
      saleGlobalId: sale.globalId ?? UuidV7.generate(),
    );
    await guardAccountingPost(
      'sale',
      () => dispatchSaleAutoPost(sale, costCenterId: sale.costCenterId),
    );
  }

  /// DEFECT-025 (client mode): does any of [productIds] deduct components only?
  Future<bool> anyRecipeComponentsOnly(Iterable<int> productIds) async {
    for (final id in productIds) {
      if (await isRecipeComponentsOnly(id)) return true;
    }
    return false;
  }
}
