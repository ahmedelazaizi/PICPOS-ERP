// بياناتُ الاختيار التي تستقبلها شاشتا طلب البيع وعرض السعر من المستدعي
// (أنواعٌ نقيّة من domain — لا `data/database`). الربطُ بالقاعدة في S6C.
import '../../domain/models/picpos_invoice_draft.dart';

class PicPosCurrencyOption {
  const PicPosCurrencyOption({
    required this.id,
    required this.code,
    required this.name,
  });
  final int id;
  final String code;
  final String name;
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
