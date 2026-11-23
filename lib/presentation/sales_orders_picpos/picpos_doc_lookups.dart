// بياناتُ الاختيار التي تستقبلها شاشتا طلب البيع وعرض السعر من المستدعي
// (أنواعٌ نقيّة من domain — لا `data/database`). الربطُ بالقاعدة في S6C.
import '../../domain/models/picpos_invoice_draft.dart';

class PicPosCurrencyOption {
  const PicPosCurrencyOption({
    required this.id,
    required this.code,
    required this.name,
    this.decimalPlaces = 3,
  });
  final int id;
  final String code;
  final String name;

  /// دقّةُ العملة (currencies.decimalPlaces) — للعرض فقط؛ الحسابُ بثلاث.
  final int decimalPlaces;
}

class PicPosDocLookups {
  const PicPosDocLookups({
    required this.customers,
    required this.warehouses,
    required this.products,
    this.reps = const [],
    this.currencies = const [],
    this.priceLists = const [],
    this.systemPricesIncludeTax = false,
  });

  final List<PicPosPartyOption> customers;
  final List<PicPosWarehouseOption> warehouses;
  final List<PicPosProductOption> products;
  final List<PicPosNamedOption> reps;
  final List<PicPosCurrencyOption> currencies;
  final List<PicPosNamedOption> priceLists;

  /// إعدادُ النظام `prices_include_tax` — يُعرَض ولا يُعدَّل لكل مستند.
  final bool systemPricesIncludeTax;

  PicPosCurrencyOption? currencyOf(int? id) {
    for (final c in currencies) {
      if (c.id == id) return c;
    }
    return null;
  }

  /// خاناتُ عرض المبلغ: دقّةُ العملة إن قلّت عن ثلاث (قرار المالك س-6).
  int moneyDigitsOf(int? currencyId) {
    final p = currencyOf(currencyId)?.decimalPlaces ?? 3;
    return p < 0 ? 0 : (p > 3 ? 3 : p);
  }

  PicPosWarehouseOption? warehouseOf(int? id) {
    for (final w in warehouses) {
      if (w.id == id) return w;
    }
    return null;
  }

  PicPosPartyOption? customerOf(int? id) {
    for (final c in customers) {
      if (c.id == id) return c;
    }
    return null;
  }
}
