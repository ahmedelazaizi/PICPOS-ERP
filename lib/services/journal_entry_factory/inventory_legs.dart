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
}