part of '../database.dart';


extension QuotationsDao on AppDatabase {



  Stream<List<QuotationData>> watchAllQuotations() {
    return (select(
      quotations,
    )..orderBy([(t) => OrderingTerm.desc(t.quotationDate)])).watch();
  }

  Future<QuotationData?> getQuotationById(int id) {
    return (select(
      quotations,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
  }

  Future<List<QuotationItem>> getQuotationItems(int quotationId) {
    return (select(quotationItems)
          ..where((t) => t.quotationId.equals(quotationId))
          ..orderBy([(t) => OrderingTerm.asc(t.sortOrder)]))
        .get();
  }

  Future<int> insertQuotation(
    QuotationsCompanion quotation,
    List<QuotationItemsCompanion> items,
  ) async {
    final qHasGid = quotation.globalId.present &&
        (quotation.globalId.value?.isNotEmpty ?? false);
    final quotationGid = qHasGid ? quotation.globalId.value! : UuidV7.generate();
    final quotationWithGid = qHasGid ? quotation : quotation.copyWith(globalId: Value(quotationGid));

    if (SyncInterceptor.isClientMode) {
      T? readV<T>(Value<T> v, [T? fallback]) => v.present ? v.value : fallback;
      final qData = {
        'globalId': quotationGid,
        'quotationNumber': readV(quotation.quotationNumber),
        'customerId': readV(quotation.customerId),
        'warehouseId': readV(quotation.warehouseId),
        'userId': readV(quotation.userId),
        'quotationDate': readV(quotation.quotationDate)?.toIso8601String(),
        'validityDate': readV(quotation.validityDate)?.toIso8601String(),
        'subtotal': readV(quotation.subtotal) ?? 0.0,
        'discount': readV(quotation.discount) ?? 0.0,
        'tax': readV(quotation.tax) ?? 0.0,
        'total': readV(quotation.total) ?? 0.0,
        'notes': readV(quotation.notes),
        'status': readV(quotation.status) ?? 'draft',
      };
      final itemMaps = items.map((item) {
        final hasGid = item.globalId.present && (item.globalId.value?.isNotEmpty ?? false);
        return {
          'globalId': hasGid ? item.globalId.value : UuidV7.generate(),
          'productId': item.productId.value,
          'quantity': item.quantity.value,
          'unitPrice': item.unitPrice.value,
          'discount': item.discount.present ? item.discount.value : 0.0,
          'total': item.total.value,
          'taxRate': item.taxRate.present ? item.taxRate.value : 0.0,
          'taxAmount': item.taxAmount.present ? item.taxAmount.value : 0.0,
        };
      }).toList();
      final serverId = await SyncInterceptor.instance?.createQuotation(qData, itemMaps);
      if (serverId != null) return serverId;
    }

    return transaction(() async {
      final quotationId = await into(quotations).insert(quotationWithGid);
      for (var item in items) {
        final hasGid = item.globalId.present && (item.globalId.value?.isNotEmpty ?? false);
        final itemWithGid = hasGid
            ? item.copyWith(quotationId: Value(quotationId))
            : item.copyWith(quotationId: Value(quotationId), globalId: Value(UuidV7.generate()));
        await into(quotationItems).insert(itemWithGid);
      }
      return quotationId;
    });
  }

  Future<void> updateQuotationStatus(
    int id,
    String status, {
    int? convertedInvoiceId,
  }) async {
    // P5-أ (خ-11): خريطةُ الانتقال — نسخةٌ مطابقةٌ لـ`quotationTransitionAllowed`
    // (domain/models/quotation_flow.dart؛ اختبارُ تكافؤٍ يحرس التطابق) لأن
    // ملفّات الـDAO لا تستورد نماذجَ النطاق الجديدة بلا تعديل database.dart.
    final cur = await getQuotationById(id);
    if (cur == null) throw Exception('عرض السعر غير موجود');
    if (!_quotationStatusMoveAllowed(cur.status, status)) {
      throw Exception('لا يمكن نقل عرض السعر من «${cur.status}» إلى «$status»');
    }
    if (convertedInvoiceId != null && status != 'converted') {
      throw Exception('رقم الفاتورة لا يُقبل إلا مع الحالة «converted»');
    }
    if (status == 'converted' && cur.status != 'converted' && convertedInvoiceId == null) {
      throw Exception('تحويل عرض السعر يتطلب رقم الفاتورة');
    }
    if (cur.status == 'converted' &&
        cur.convertedToInvoiceId != null &&
        convertedInvoiceId != null &&
        convertedInvoiceId != cur.convertedToInvoiceId) {
      throw Exception('عرض السعر محوَّل سابقاً إلى فاتورةٍ أخرى');
    }
    if (SyncInterceptor.isClientMode) {
      await SyncInterceptor.instance?.updateQuotationStatus(
        id,
        status,
        convertedInvoiceId: convertedInvoiceId,
      );
    }
    await (update(quotations)..where((t) => t.id.equals(id))).write(
      QuotationsCompanion(
        status: Value(status),
        convertedToInvoiceId: convertedInvoiceId != null
            ? Value(convertedInvoiceId)
            : const Value.absent(),
      ),
    );
  }

  Future<void> deleteQuotation(int id) async {
    if (SyncInterceptor.isClientMode) {
      await SyncInterceptor.instance?.deleteQuotation(id);
    }
    await (delete(quotations)..where((t) => t.id.equals(id))).go();
  }

  Future<void> deleteQuotationAndItems(int id) async {
    if (SyncInterceptor.isClientMode) {
      await SyncInterceptor.instance?.deleteQuotation(id);
    }
    await transaction(() async {
      await (delete(quotationItems)..where((t) => t.quotationId.equals(id))).go();
      await (delete(quotations)..where((t) => t.id.equals(id))).go();
    });
  }

  Future<int> updateFullQuotation(
    int id,
    QuotationsCompanion quotation,
    List<QuotationItemsCompanion> items,
  ) async {
    if (SyncInterceptor.isClientMode) {
      T? readV<T>(Value<T> v, [T? fallback]) => v.present ? v.value : fallback;
      final qData = <String, dynamic>{
        if (quotation.customerId.present) 'customerId': readV(quotation.customerId),
        if (quotation.warehouseId.present) 'warehouseId': readV(quotation.warehouseId),
        if (quotation.userId.present) 'userId': readV(quotation.userId),
        if (quotation.quotationDate.present)
          'quotationDate': readV(quotation.quotationDate)?.toIso8601String(),
        if (quotation.validityDate.present)
          'validityDate': readV(quotation.validityDate)?.toIso8601String(),
        if (quotation.subtotal.present) 'subtotal': readV(quotation.subtotal),
        if (quotation.discount.present) 'discount': readV(quotation.discount),
        if (quotation.tax.present) 'tax': readV(quotation.tax),
        if (quotation.total.present) 'total': readV(quotation.total),
        if (quotation.notes.present) 'notes': readV(quotation.notes),
        if (quotation.status.present) 'status': readV(quotation.status),
      };
      final itemMaps = items.map((item) {
        final hasGid = item.globalId.present && (item.globalId.value?.isNotEmpty ?? false);
        return {
          'globalId': hasGid ? item.globalId.value : UuidV7.generate(),
          'productId': item.productId.value,
          'quantity': item.quantity.value,
          'unitPrice': item.unitPrice.value,
          'discount': item.discount.present ? item.discount.value : 0.0,
          'total': item.total.value,
          'taxRate': item.taxRate.present ? item.taxRate.value : 0.0,
          'taxAmount': item.taxAmount.present ? item.taxAmount.value : 0.0,
        };
      }).toList();
      await SyncInterceptor.instance?.updateQuotation(id, qData, itemMaps);
    }

    return transaction(() async {
      await (update(
        quotations,
      )..where((t) => t.id.equals(id))).write(quotation);
      await (delete(
        quotationItems,
      )..where((t) => t.quotationId.equals(id))).go();
      for (var item in items) {
        final hasGid = item.globalId.present && (item.globalId.value?.isNotEmpty ?? false);
        final itemWithGid = hasGid
            ? item.copyWith(quotationId: Value(id))
            : item.copyWith(quotationId: Value(id), globalId: Value(UuidV7.generate()));
        await into(quotationItems).insert(itemWithGid);
      }
      return id;
    });
  }

  Future<List<QuotationDto>> getQuotationsPaginated({
    int limit = 50,
    int offset = 0,
    String? searchQuery,
    DateTime? startDate,
    DateTime? endDate,
    String? status,
  }) async {
    final query = select(quotations).join([
      leftOuterJoin(parties, parties.id.equalsExp(quotations.customerId)),
      leftOuterJoin(users, users.id.equalsExp(quotations.userId)),
    ]);

    if (searchQuery != null && searchQuery.isNotEmpty) {
      final searchExp = '%$searchQuery%';
      query.where(
        quotations.quotationNumber.like(searchExp) |
            parties.name.like(searchExp),
      );
    }

    if (startDate != null && endDate != null) {
      query.where(quotations.quotationDate.isBetweenValues(startDate, endDate));
    }

    if (status != null && status != 'all') {
      query.where(quotations.status.equals(status));
    }

    query.orderBy([OrderingTerm.desc(quotations.quotationDate)]);
    query.limit(limit, offset: offset);

    final result = await query.get();

    return result.map((row) {
      return QuotationDto(
        quotation: row.readTable(quotations),
        customerName: row.readTableOrNull(parties)?.name,
        userName: row.readTableOrNull(users)?.displayName ?? 'غير معروف',
      );
    }).toList();
  }

  Future<QuotationWithDetailsDto?> getQuotationWithDetails(int id) async {
    final qQuery = select(quotations).join([
      leftOuterJoin(parties, parties.id.equalsExp(quotations.customerId)),
      leftOuterJoin(users, users.id.equalsExp(quotations.userId)),
    ])..where(quotations.id.equals(id));

    final qResult = await qQuery.getSingleOrNull();
    if (qResult == null) return null;

    final qData = qResult.readTable(quotations);

    final itemsQuery = select(quotationItems).join([
      // Assuming a products table exists, but we don't have it in the @DriftAccessor yet.
      // So we'll just return the item without joining products for now, or we can add Products to the accessor.
    ])..where(quotationItems.quotationId.equals(id));

    final itemsResult = await itemsQuery.get();

    final itemsList = itemsResult.map((row) {
      return QuotationItemDto(
        item: row.readTable(quotationItems),
        productName:
            'صنف ${row.readTable(quotationItems).productId}', // Placeholder
        productCode: null,
      );
    }).toList();

    return QuotationWithDetailsDto(
      quotation: qData,
      customerName: qResult.readTableOrNull(parties)?.name,
      userName: qResult.readTableOrNull(users)?.displayName ?? 'غير معروف',
      items: itemsList,
    );
  }

  /// P3-ج2 (3): تحويلٌ **جزئيّ** من عرضٍ «معتمد» إلى **طلب بيع** (مسودة) — م-7:
  /// عرض ← طلب فقط. [lines]: `quotation_items.id` ← الكمية (≤ المتبقي).
  /// تحديثٌ شرطيٌّ `converted_qty + ? <= quantity` لكلّ سطر داخل المعاملة
  /// (`rowsAffected = 0` ⇒ «تم تحويله مسبقاً» وتتراجع المعاملة)؛ يُكتب
  /// `sales_orders.quotation_id` (عدة طلبات للعرض الواحد) وينتقل مندوبُ العرض
  /// ومرجعُ العميل إلى الطلب (و-6). حالةُ العرض: `converted` حين تُغطّى كلُّ
  /// الأسطر كاملةً وإلا تبقى `approved` ويُشتقّ «محوَّل جزئياً».
  Future<int> convertQuotationToSalesOrderPartial(
    int quotationId,
    Map<int, double> lines, {
    int? userId,
  }) {
    const eps = 1e-9;
    return transaction(() async {
      if (isPostgres) {
        await customSelect('SELECT id FROM quotations WHERE id = ? FOR UPDATE',
            variables: [Variable<int>(quotationId)]).get();
      }
      final q = await getQuotationById(quotationId);
      if (q == null) throw Exception('عرض السعر غير موجود');
      if (q.status == 'cancelled') throw Exception('لا يمكن تحويل عرض سعر ملغى');
      if (q.status == 'converted' || q.convertedToInvoiceId != null) {
        throw Exception('تم تحويله مسبقاً');
      }
      if (q.status != 'approved') {
        throw Exception('لا يُحوَّل إلا عرض سعر معتمد (الحالة «${q.status}»)');
      }
      final validity = q.validityDate;
      if (validity != null &&
          DateTime(validity.year, validity.month, validity.day, 23, 59, 59)
              .isBefore(DateTime.now())) {
        throw Exception('انتهت صلاحية عرض السعر');
      }
      final items = await getQuotationItems(quotationId);
      final byId = {for (final i in items) i.id: i};
      if (lines.isEmpty) throw Exception('لا أسطر للتحويل');
      final selection = <(QuotationItem, double)>[];
      lines.forEach((id, qty) {
        final i = byId[id];
        if (i == null) throw Exception('سطر غير تابع لهذا العرض');
        if (qty.isNaN || qty <= eps) throw Exception('كمية التحويل يجب أن تكون موجبة');
        selection.add((i, qty));
      });
      for (final (item, qty) in selection) {
        final n = await customUpdate(
          'UPDATE quotation_items SET converted_qty = converted_qty + ? '
          'WHERE id = ? AND quotation_id = ? AND converted_qty + ? <= quantity + ?',
          variables: [
            Variable<double>(qty),
            Variable<int>(item.id),
            Variable<int>(quotationId),
            Variable<double>(qty),
            const Variable<double>(eps),
          ],
          updates: {quotationItems},
        );
        if (n == 0) throw Exception('تم تحويله مسبقاً');
      }

      double r2(double v) => (v * 100).roundToDouble() / 100;
      final wh = await (select(warehouses)..where((w) => w.id.equals(q.warehouseId)))
          .getSingleOrNull();
      var selected = 0.0;
      final lineVals = <double>[];
      for (final (item, qty) in selection) {
        final whole = (qty - item.quantity).abs() <= eps || item.quantity <= 0;
        final v = whole ? item.total : r2(item.total * qty / item.quantity);
        lineVals.add(v);
        selected += v;
      }
      final all = items.fold<double>(0, (s, i) => s + i.total);
      final coversAllNow = items.every((i) =>
          selection.any((s) => s.$1.id == i.id && (s.$2 - i.quantity).abs() <= eps));
      double hdr(double h) => coversAllNow || all <= 0 ? h : r2(h * selected / all);
      final gid = UuidV7.generate();
      final orderId = await into(salesOrders).insert(SalesOrdersCompanion.insert(
        orderNumber: await _nextSONumber(),
        customerId: Value(q.customerId),
        warehouseId: q.warehouseId,
        orderDate: DateTime.now(),
        subtotal: Value(hdr(q.subtotal)),
        discount: Value(hdr(q.discount)),
        tax: Value(hdr(q.tax)),
        total: Value(hdr(q.total)),
        notes: Value(q.notes),
        globalId: Value(gid),
        // و-6: مندوب العرض ومرجع العميل ينتقلان إلى الطلب؛ ورابطُ العرض المصدر.
        repEmployeeId: Value(q.repEmployeeId),
        customerRef: Value(q.customerRef),
        quotationId: Value(quotationId),
        userId: Value(userId ?? q.userId),
        branchId: Value(q.branchId ?? wh?.branchId),
        currencyId: Value(q.currencyId),
        exchangeRate: Value(q.exchangeRate),
        pricesIncludeTax: Value(q.pricesIncludeTax),
      ));
      var no = 0;
      for (final (item, qty) in selection) {
        final f = item.quantity <= 0 ? 1.0 : qty / item.quantity;
        final whole = (qty - item.quantity).abs() <= eps;
        await into(salesOrderItems).insert(SalesOrderItemsCompanion.insert(
          orderId: orderId,
          productId: item.productId,
          quantity: qty,
          unitPrice: item.unitPrice,
          total: lineVals[no],
          discount: Value(item.discount),
          taxRate: Value(item.taxRate),
          taxAmount: Value(whole ? item.taxAmount : r2(item.taxAmount * f)),
          unitName: Value(item.unitName),
          quantityInBase: Value(item.quantityInBase),
          lineNo: Value(no),
          globalId: Value(UuidV7.generate()),
        ));
        no++;
      }

      final fresh = await getQuotationItems(quotationId);
      final covered = fresh.isNotEmpty &&
          fresh.every((i) => i.quantity - i.convertedQty <= eps);
      if (covered) {
        await (update(quotations)..where((t) => t.id.equals(quotationId)))
            .write(const QuotationsCompanion(status: Value('converted')));
      }
      return orderId;
    });
  }

  /// P3-ج2 (3): إلغاء العرض بسببٍ إلزامي + `cancelled_at/by`. المحوَّلُ كلياً أو
  /// إلى فاتورةٍ لا يُلغى؛ والمحوَّلُ جزئياً يُلغى جزؤه غير المحوَّل (الطلباتُ
  /// المنشأةُ تبقى).
  Future<void> cancelQuotation(int id,
      {required String? reason, int? userId}) async {
    final r = reason?.trim() ?? '';
    if (r.isEmpty) throw Exception('سبب الإلغاء إلزامي');
    if (r.length > 500) throw Exception('سبب الإلغاء أطول من 500 حرف');
    await transaction(() async {
      final q = await getQuotationById(id);
      if (q == null) throw Exception('عرض السعر غير موجود');
      if (q.status == 'cancelled') return;
      if (q.status == 'converted' || q.convertedToInvoiceId != null) {
        throw Exception('لا يمكن إلغاء عرض سعر محوَّل');
      }
      await (update(quotations)..where((t) => t.id.equals(id))).write(
        QuotationsCompanion(
          status: const Value('cancelled'),
          cancelReason: Value(r),
          cancelledAt: Value(DateTime.now()),
          cancelledBy: Value(userId),
        ),
      );
    });
  }

  /// P3-ج2 (3): المتابعة التجارية `sent`/`accepted`/`rejected` — بمسارٍ منفصل
  /// عن `status` ولا تُشترط للتحويل. بلا CHECK فالكاتبُ يتحقّق من القيمة؛
  /// `null` يمسح المتابعة.
  Future<void> setQuotationFollowup(int id, String? followup) async {
    if (followup != null && !const ['sent', 'accepted', 'rejected'].contains(followup)) {
      throw Exception('قيمة المتابعة التجارية غير صالحة');
    }
    final q = await getQuotationById(id);
    if (q == null) throw Exception('عرض السعر غير موجود');
    await (update(quotations)..where((t) => t.id.equals(id))).write(
      QuotationsCompanion(followupStatus: Value(followup)),
    );
  }
}

bool _quotationStatusMoveAllowed(String from, String to) {
  const all = {'draft', 'approved', 'converted', 'cancelled'};
  if (!all.contains(from) || !all.contains(to)) return false;
  if (from == to) return true;
  return switch (from) {
    'draft' => to == 'approved' || to == 'converted' || to == 'cancelled',
    'approved' => to == 'converted' || to == 'cancelled',
    _ => false,
  };
}

class QuotationDto {
  final QuotationData quotation;
  final String? customerName;
  final String userName;
  QuotationDto({
    required this.quotation,
    this.customerName,
    required this.userName,
  });
}

class QuotationWithDetailsDto {
  final QuotationData quotation;
  final String? customerName;
  final String userName;
  final List<QuotationItemDto> items;
  QuotationWithDetailsDto({
    required this.quotation,
    this.customerName,
    required this.userName,
    required this.items,
  });
}

class QuotationItemDto {
  final QuotationItem item;
  final String? productName;
  final String? productCode;
  QuotationItemDto({required this.item, this.productName, this.productCode});
}
