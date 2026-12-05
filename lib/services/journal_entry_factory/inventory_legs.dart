part of '../journal_entry_factory.dart';

/// DEFECT-096 (المرحلة B): ساقُ مخزونٍ لكل حساب نوعِ صنف (خام 1131 · تام 1134 ·
/// بضاعة/مجهول 1136) بدل ساقٍ واحدة على `inventory`. نوعٌ بلا حسابٍ مربوط أو
/// منتجٌ لا يُقرأ ⇒ يسقط إلى `inventory`؛ بلا [costByProduct] ⇒ ساقٌ واحدة
/// بـ[total] على `inventory` (السلوك القديم).
extension JournalEntryFactoryInventoryLegs on JournalEntryFactory {
  Future<List<JournalLine>> inventoryLegsByType(
    Map<int, double>? costByProduct,
    double total, {
    required bool credit,
    required String description,
    int? costCenterId,
  }) async {
    final byAccount = <int, double>{};
    final cache = <int, String>{};
    for (final e in (costByProduct ?? const <int, double>{}).entries) {
      if (e.value == 0) continue;
      var purpose = cache[e.key];
      if (purpose == null) {
        try {
          purpose = inventoryPurposeForPosting(
            (await _productRepo.getProductById(e.key))?.productType,
          );
        } on Object {
          purpose = 'inventory';
        }
        cache[e.key] = purpose;
      }
      final acc = (purpose == 'inventory'
              ? null
              : await _accountingRepo.getLeafAccountByPurpose(purpose)) ??
          await _requireAccount('inventory');
      byAccount[acc.id] = (byAccount[acc.id] ?? 0) + e.value;
    }
    if (byAccount.isEmpty) {
      byAccount[(await _requireAccount('inventory')).id] = total;
    }
    return [
      for (final e in byAccount.entries)
        JournalLine(
          accountId: e.key,
          debit: credit ? 0 : e.value,
          credit: credit ? e.value : 0,
          description: description,
          costCenterId: costCenterId,
        ),
    ];
  }

  /// DEFECT-209: ساقا خروج المخزون لبيع الكاشير (حسب النوع + تفصيل التصنيع)
  /// ومجموعهما بالوحدات الصغرى كما يقرّب الكاتب كل سطر؛ منه يُشتق مدين التكلفة
  /// فتتوازن الأطراف بالبناء. الأسطر نفسها وبترتيبها كما كانت داخل المصنع.
  Future<({List<JournalLine> legs, int minor})> saleInventoryCreditLegs({
    required Map<int, double> cogsByProduct,
    required double cogsTotal,
    required double breakdownTotal,
    List<CogsLine>? cogsBreakdown,
    required String description,
    int? costCenterId,
  }) async {
    final legs = <JournalLine>[];
    if (cogsTotal > 0.001) {
      legs.addAll(await inventoryLegsByType(cogsByProduct, cogsTotal,
          credit: true, description: description, costCenterId: costCenterId));
    }
    if (breakdownTotal > 0.001) {
      final aggregated = <int, double>{};
      for (final line in cogsBreakdown!) {
        aggregated.update(line.inventoryAccountId, (v) => v + line.totalCost,
            ifAbsent: () => line.totalCost);
      }
      for (final e in aggregated.entries) {
        legs.add(JournalLine(
            accountId: e.key,
            credit: e.value,
            description: description,
            costCenterId: costCenterId));
      }
    }
    final minor = legs.fold<int>(
        0, (s, l) => s + FinancialUtils.writerMinorUnits(l.credit));
    return (legs: legs, minor: minor);
  }
}