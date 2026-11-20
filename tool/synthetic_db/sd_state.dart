// حالة التوليد في الذاكرة: أرقام تعريف المراجع وظلّ المخزون/الأرصدة لاتخاذ قرارات واقعية
// (لا يُستعمل لأي قيد مالي؛ الحقيقة دائماً في القاعدة التي كتبتها الخدمات).
import 'sd_core.dart';

class SUnit {
  SUnit(this.name, this.qtyInBase, this.price);
  final String name;
  final double qtyInBase;
  final double price;
}

class SProduct {
  SProduct({
    required this.id,
    required this.code,
    required this.name,
    required this.cat,
    required this.price,
    required this.cost,
    required this.pop,
    this.byWeight = false,
    this.taxExempt = false,
    this.allowNeg = false,
    this.rawMaterial = false,
  });
  final int id;
  final String code;
  final String name;
  final int cat;
  double price;
  double cost;
  final double pop; // شعبية نسبية (وزن اختيار)
  final bool byWeight;
  final bool taxExempt;
  final bool allowNeg;
  final bool rawMaterial;
  final List<SUnit> units = [];

  /// ظلّ المخزون لكل مستودع (يُحدَّث بعد كل عملية ناجحة).
  final Map<int, double> stock = {};
  double total() => stock.values.fold<double>(0, (a, b) => a + b);
}

class SCustomer {
  SCustomer(this.id, this.name, this.kind, this.creditLimit);
  final int id;
  final String name;

  /// retail (يشتري كثيراً نقداً)، credit (آجل بحد)، vip (ولاء/خصم)، late (متأخر سداد)، dormant (خامل)
  final String kind;
  final double creditLimit;
  double owed = 0; // ظلّ المتبقي من الآجل
  int lastPayDay = -1;
}

class SSupplier {
  SSupplier(this.id, this.name);
  final int id;
  final String name;
  double owed = 0;
  final List<int> products = [];
}

class SBranch {
  SBranch({required this.id, required this.warehouseId, required this.cashSafe, required this.bankSafe, required this.clickSafe, required this.share});
  final int id;
  final int warehouseId;
  final int cashSafe;
  final int bankSafe;
  final int clickSafe;
  final double share;
  final List<int> cashiers = [];
}

class SBom {
  SBom(this.id, this.finished, this.comps, this.expectedQty);
  final int id;
  final SProduct finished;
  final List<(SProduct, double)> comps; // (خامة، كمية لكل expectedQty)
  final double expectedQty;
}

class SOffer {
  SOffer(this.id, this.products);
  final int id;
  final List<(SProduct, double)> products;
}

class SynthState {
  SynthState(this.rng, this.profile);
  final Rng rng;
  final Profile profile;
  final branches = <SBranch>[];
  final products = <SProduct>[];
  final customers = <SCustomer>[];
  final suppliers = <SSupplier>[];
  final categoryIds = <int>[];
  int adminId = 1;
  int accountantId = 0;
  int centralSafe = 0;
  int cashCustomerId = 0; // العميل النقدي المبذور إن وُجد
  final boms = <SBom>[];
  final offers = <SOffer>[];
  final employeeIds = <int>[];
  final assetCategoryIds = <int>[];
  int assetsToBuy = 0;
  int assetSerial = 0;
  bool loyaltyActive = false;
  // عدّادات تقرير
  final counts = <String, int>{};
  final failures = <String>[];
  void bump(String k, [int n = 1]) => counts[k] = (counts[k] ?? 0) + n;
  void fail(String what, Object e) {
    bump('fail:$what');
    if (failures.length < 200) failures.add('$what: ${e.toString().split('\n').first}');
  }
}
