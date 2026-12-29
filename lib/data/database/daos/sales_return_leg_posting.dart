// Server-path return legs (POST /api/sales/return and the exchange return leg):
// reverse the original sale's recipe consumption rows FIRST, then write the one
// return entry from the frozen costs (DEFECT-022). Plain library (not a `part`)
// so it adds no bytes to the size-ratcheted database files.
import 'package:drift/drift.dart';

import '../../../core/constants/payment_methods.dart';
import '../../../core/constants/stock_movement_types.dart';
import '../../../core/utils/accounting_post_failure.dart';
import '../../../core/utils/financial_utils.dart';
import '../../../core/utils/uuid_v7.dart';
import '../database.dart';
import '../created_return_loyalty.dart';
import 'sales_return_value_cap.dart' show linkedReturnDocs;

extension SalesReturnLegPosting on AppDatabase {
  /// [returnId] was created with `deferAutoPost: true`. Reverses the consumption
  /// rows of [original] (when linked) for the returned products, then posts the
  /// return entry: recipe lines at the frozen materials cost
  /// (`reversalCogs`), ordinary lines at their frozen line cost. Runs inside the
  /// caller's transaction; a failure rolls the whole return back.
  ///
  /// [damaged] (BUGS-1): the goods came back unfit, as the device said. What
  /// `createSalesInvoice` restocked leaves again as waste, recipe materials are
  /// not restored, and the cost goes to the shrinkage account — the same books
  /// as `ReturnsRepositoryImpl.processSalesReturn(isDamaged: true)`.
  Future<void> reverseAndPostReturnLeg({
    required SalesInvoiceData? original,
    required int returnId,
    bool damaged = false,
  }) async {
    final ret = await getSalesInvoiceById(returnId);
    if (ret == null) {
      throw StateError('return invoice #$returnId not found after insert');
    }
    final retItems = await getSalesInvoiceItems(returnId);

    var reversal = <CogsLine>[];
    final coveredProductIds = <int>{};
    final componentsOnlyProductIds = <int>{};
    if (original != null) {
      final (:covered, :componentsOnly) =
          await saleConsumptionCoverage(original.id);
      final sold = await getSalesInvoiceItems(original.id);
      final returned = {
        for (final ri in retItems)
          if (ri.quantity > 0) ri.productId,
      };
      for (final oi in sold) {
        if (!returned.contains(oi.productId)) continue;
        if (covered.contains(oi.id)) coveredProductIds.add(oi.productId);
        if (componentsOnly.contains(oi.id)) {
          componentsOnlyProductIds.add(oi.productId);
        }
      }
      final fractions = coveredProductIds.isEmpty
          ? const <int, double>{}
          : await _returnedFractions(original, returnId, sold, retItems);
      if (damaged) {
        reversal = await writeOffSaleConsumption(
          saleInvoiceId: original.id,
          salesReturnId: returnId,
          itemReturnFractions: fractions,
        );
      } else if (fractions.isNotEmpty) {
        reversal = (await reverseSaleConsumption(
          saleInvoiceId: original.id,
          salesReturnId: returnId,
          itemReturnFractions: fractions,
        ))
            .cogsBreakdown;
      }
    }

    // Same amounts as createSalesInvoice Phase 8, except that lines covered by
    // consumption rows are costed from the rows (never summed with their own
    // finished-unit cost — N1).
    final pm = ret.paymentMethod;
    final isSplit = pm == 'multiple' || pm == 'mixed';
    final bankRefund =
        isBankPaymentMethod(pm) ? ret.paid : (isSplit ? ret.bankPaid : 0.0);
    // Every other method is refunded from the drawer (_recordSalesReceipt): a
    // credit sale a voucher settled has credit here and a cash refund.
    final cashRefund = isSplit
        ? ret.cashPaid
        : (isBankPaymentMethod(pm) || pm == 'click' ? 0.0 : ret.paid);
    // P-0 (v4§8-و): ساق كليك (الفرد: كامل المدفوع؛ المختلط: الشق المخزَّن).
    final clickRefund = pm == 'click' ? ret.paid : (isSplit ? ret.clickPaid : 0.0);
    final shortfall = await createdReturnShortfall(ret);
    // ث-1: فرقُ التقريب له سطرُه في القيد، فلا يُعدّ ذمّةً أيضاً.
    final arRefund = FinancialUtils.writerRound(
            ret.total - ret.paid - ret.roundingAdjustment - shortfall)
        .clamp(0.0, double.infinity);
    final ordinaryItems =
        retItems.where((i) => !coveredProductIds.contains(i.productId)).toList();
    final cogsAmount = ordinaryItems.fold<double>(
        0.0, (s, i) => s + i.costPrice * i.quantity * i.quantityInBase);
    // DEFECT-096 (B): each item type's own inventory account.
    final cogsByPurpose = await costByInventoryPurpose([
      for (final i in ordinaryItems)
        (productId: i.productId, cost: i.costPrice * i.quantity * i.quantityInBase),
    ]);
    await guardAccountingPost(
      'sales_return',
      () => autoPostSalesReturn(
        originalInvoice: ret,
        returnAmount: ret.total,
        cogsAmount: cogsAmount,
        cogsByPurpose: cogsByPurpose,
        cashRefund: cashRefund,
        bankRefund: bankRefund,
        clickRefund: clickRefund,
        arRefund: arRefund,
        loyaltyShortfallValue: shortfall,
        vatAmount: ret.tax,
        costCenterId: ret.costCenterId,
        reversalCogs: reversal.isEmpty ? null : reversal,
      ),
    );
    if (!damaged) return;
    for (final item in retItems) {
      if (componentsOnlyProductIds.contains(item.productId)) continue;
      final product = await getProductById(item.productId);
      if (product == null || !product.trackInventory) continue;
      await adjustStock(
        productId: item.productId,
        warehouseId: ret.warehouseId,
        quantity: -item.quantity * item.quantityInBase,
        type: 'waste',
        postAdjustmentJournal: false, // the one loss entry is below
        unitCost: item.costPrice, // ... at this cost, not today's average
        referenceType: 'sales_return_damaged',
        referenceId: returnId,
        userId: ret.userId,
        notes: 'إتلاف مباشر مع مرتجع ${ret.invoiceNumber}',
      );
    }
    final addOns = await wasteReturnedAddOns(ret);
    final loss =
        cogsAmount +
        [...reversal, ...addOns].fold<double>(0, (sum, l) => sum + l.totalCost);
    if (loss > 0) {
      await postSalesReturnDamagedJournal(ret, loss,
          returnEventId: ret.invoiceNumber,
          byPurpose: cogsByPurpose, materials: [...reversal, ...addOns]);
    }
  }

  /// {sold line id: the share of it that return document [returnId] brings back}.
  ///
  /// A returned line that names its sold line (`originalLineGlobalId`) is that
  /// line; one that does not is spread over the product's lines still open, so
  /// the same item on two lines gives back both. Earlier returns are replayed
  /// first the same way.
  Future<Map<int, double>> _returnedFractions(
    SalesInvoiceData original,
    int returnId,
    List<SalesInvoiceItem> sold,
    List<SalesInvoiceItem> returned,
  ) async {
    double base(SalesInvoiceItem i) =>
        i.quantity * (i.quantityInBase > 0 ? i.quantityInBase : 1.0);
    final lines = [...sold]..sort((a, b) => a.id.compareTo(b.id));
    final open = {for (final l in lines) l.id: base(l)};
    Map<int, double> take(List<SalesInvoiceItem> items) {
      final taken = <int, double>{};
      double takeFrom(SalesInvoiceItem line, double want) {
        final left = open[line.id]!;
        final got = want < left ? want : (left > 0 ? left : 0.0);
        open[line.id] = left - got;
        taken.update(line.id, (v) => v + got, ifAbsent: () => got);
        return want - got;
      }

      final unnamed = <int, double>{};
      for (final item in items) {
        final named = lines
            .where((l) =>
                l.globalId != null &&
                l.globalId == item.originalLineGlobalId &&
                l.productId == item.productId)
            .firstOrNull;
        final rest = named == null ? base(item) : takeFrom(named, base(item));
        unnamed.update(item.productId, (v) => v + rest, ifAbsent: () => rest);
      }
      for (final MapEntry(key: product, value: quantity) in unnamed.entries) {
        var left = quantity;
        for (final line in lines) {
          if (left <= 1e-9) break;
          if (line.productId == product) left = takeFrom(line, left);
        }
      }
      return taken;
    }

    final screen = await returnedWithoutMovement(original);
    for (final line in lines) {
      final quantity = screen[returnLineKey(line)];
      if (quantity == null || line.quantity <= 0) continue;
      open[line.id] = open[line.id]! - quantity / line.quantity * base(line);
    }
    for (final doc in await linkedReturnDocs(this, original)) {
      if (doc.id != returnId) take(await getSalesInvoiceItems(doc.id));
    }
    final now = take(returned);
    return {
      for (final line in lines)
        if ((now[line.id] ?? 0) > 0 && base(line) > 0)
          line.id: (now[line.id]! / base(line)).clamp(0.0, 1.0).toDouble(),
    };
  }

  /// Cancelling return [returnId]: what it wrote off is taken back. Its loss
  /// entry is reversed with the return entry (reverseReturnAccountingEntry).
  Future<void> undoReturnWriteOff(
    int returnId, {
    required String notes,
    int? userId,
  }) async {
    for (final m in await liveReturnWaste(returnId)) {
      await undoReturnMovement(m, type: 'waste', notes: notes, userId: userId);
    }
    await reopenUnreturnedConsumption(returnId);
  }

  /// How the taking back of [written] is recorded: goods as 'return_cancel', and
  /// recipe materials as consumed again. ('return_cancel' would count against
  /// the material's own returned quantity if the invoice also sells it.)
  String undoneMovementType(StockMovement written) =>
      written.movementType == stockMovementSaleAutoDepleteReturn
          ? stockMovementSaleAutoDeplete
          : 'return_cancel';

  /// Takes back one movement of a return at the cost it was written with, and
  /// points at it, so no later cancellation takes it back again. Returned goods
  /// go out as 'return_cancel'; a waste stays 'waste', which the
  /// returned-quantity caps do not count. Returns the new movement's id.
  Future<int?> undoReturnMovement(
    StockMovement written, {
    required String type,
    required String notes,
    int? userId,
  }) async {
    final gid = UuidV7.generate();
    await adjustStock(
      productId: written.productId,
      warehouseId: written.warehouseId,
      quantity: -written.quantity,
      type: type,
      postAdjustmentJournal: false, // the return's entries are reversed as entries
      unitCost: written.unitCost,
      referenceType: 'return_cancel',
      referenceId: written.referenceId,
      userId: userId,
      notes: notes,
      adjustmentEventGid: gid,
    );
    await (update(stockMovements)..where((m) => m.globalId.equals(gid))).write(
        StockMovementsCompanion(
            sourceLineGlobalId: Value(written.sourceLineGlobalId),
            reversesMovementGlobalId: Value(written.globalId)));
    return (await (select(stockMovements)..where((m) => m.globalId.equals(gid)))
            .getSingleOrNull())
        ?.id;
  }

  /// Opens the consumption rows that return [returnId] closed, so the meal can be
  /// returned again at its materials cost: a written-off meal, or a sound one
  /// whose materials were taken back. Rows whose materials are still on the
  /// shelf (a live movement says so) stay closed.
  Future<void> reopenUnreturnedConsumption(int returnId) => customUpdate(
        'UPDATE sale_bom_consumptions SET reversed_by_return_id = NULL '
        'WHERE reversed_by_return_id = ? AND NOT EXISTS ('
        'SELECT 1 FROM stock_movements m WHERE m.reference_id = ? '
        "AND m.reference_type = 'sales_return' AND m.movement_type = ? "
        'AND m.product_id = sale_bom_consumptions.raw_material_id '
        'AND m.deleted_at IS NULL AND NOT EXISTS ('
        'SELECT 1 FROM stock_movements u '
        'WHERE u.reverses_movement_global_id = m.global_id '
        'AND u.deleted_at IS NULL))',
        variables: [
          Variable<int>(returnId),
          Variable<int>(returnId),
          const Variable<String>(stockMovementSaleAutoDepleteReturn),
        ],
        updates: {saleBomConsumptions},
      );

  /// DEFECT-023: a DAMAGED returned prepared meal does not restock its
  /// materials. Closes the consumption rows (so a void / later return cannot
  /// restore them) and returns their frozen cost as the return entry's
  /// inventory/COGS reversal — the caller then books the same amount to the
  /// damaged-return waste account. No stock movement. Mirrors the fraction
  /// semantics of `reverseSaleConsumption`.
  Future<List<CogsLine>> writeOffSaleConsumption({
    required int saleInvoiceId,
    required int salesReturnId,
    required Map<int, double> itemReturnFractions,
  }) async {
    if (itemReturnFractions.isEmpty) return const [];
    final rows = await (select(saleBomConsumptions)
          ..where((c) =>
              c.saleInvoiceId.equals(saleInvoiceId) &
              c.saleInvoiceItemId.isIn(itemReturnFractions.keys.toList()) &
              c.reversedByReturnId.isNull()))
        .get();
    if (rows.isEmpty) return const [];
    final inventoryAccount = await accountingDao.getAccountByCode(
      await accountingDao.getMappedAccountCode(
        'inventory',
        AccountingDao.accountPurposes['inventory']!,
      ),
    );
    if (inventoryAccount == null) {
      throw StateError('Inventory account not found — cannot write off '
          'BOM consumption for sale=$saleInvoiceId.');
    }
    final breakdown = <CogsLine>[];
    for (final row in rows) {
      final fraction = itemReturnFractions[row.saleInvoiceItemId] ?? 0.0;
      final qty = row.consumedQty * fraction;
      if (fraction <= 0 || qty <= 0) continue;
      breakdown.add(CogsLine(
        rawMaterialId: row.rawMaterialId,
        inventoryAccountId:
            (await inventoryAccountForProductId(row.rawMaterialId))?.id ??
                inventoryAccount.id,
        totalCost: qty * row.unitCostAtSale,
      ));
      if (fraction >= 0.999) {
        await (update(saleBomConsumptions)..where((c) => c.id.equals(row.id)))
            .write(SaleBomConsumptionsCompanion(
          reversedByReturnId: Value(salesReturnId),
        ));
      }
    }
    return breakdown;
  }
}
