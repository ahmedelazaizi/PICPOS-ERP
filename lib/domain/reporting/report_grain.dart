/// حبيبة مصدر البيانات: ماذا يمثّل الصف الواحد فيه.
///
/// [parent] هو المستند الذي تتكرر بياناته على هذه الحبيبة. فاتورة بثلاثة أسطر
/// ودفعتين لها إجمالي واحد، وجمعه من الأسطر يضاعفه ثلاثاً ومن الدفعات مرتين؛
/// ولذلك يقرأ `ReportMeasure.fits` هذه العلاقة ويرفض الجمع المتكرر.
enum ReportGrain {
  /// فاتورة بيع أو مرتجع بيع، صف لكل مستند.
  salesDocument,
  salesLine(salesDocument),
  salesPayment(salesDocument),
  materialConsumption(salesLine),

  /// فاتورة شراء أو مرتجع شراء، صف لكل مستند.
  purchaseDocument,
  purchaseLine(purchaseDocument),
  purchaseOrder,

  product,

  /// رصيد صنف في مستودع واحد.
  stockBalance(product),
  stockBatch(product),
  stockMovement,
  stocktakeLine,

  tableSession,
  shift,
  cashMovement,

  /// صندوق أو حساب بنكي أو محفظة.
  safe,
  expense,

  journalEntry,
  journalLine(journalEntry),
  ledgerAccount,
  taxEntry,
  reconciliationLine,
  einvoiceSubmission,

  party,

  /// مستند مفتوح على طرف، وهو أساس أعمار الذمم.
  openItem(party),
  partyMovement(party),

  rep,
  repDocument,
  routeCustomer,
  vanStock,
  commission,

  productionOrder,
  asset,
  assetDepreciation(asset),
  attendanceDay,
  payrollLine,

  activity;

  const ReportGrain([this.parent]);

  final ReportGrain? parent;

  /// هل هذه الحبيبة أدق من [other] وتحتها مباشرة أو بوسيط؟
  bool isWithin(ReportGrain other) {
    for (var g = parent; g != null; g = g.parent) {
      if (g == other) return true;
    }
    return false;
  }
}
