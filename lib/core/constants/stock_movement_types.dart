/// Canonical strings for the `stock_movements.movement_type` column.
///
/// The column itself is plain TEXT — these constants exist for
/// **grep-ability and refactor safety**. Use them in DAO writes and
/// report queries instead of raw string literals.
///
/// Existing values (left as raw literals throughout the codebase):
///   - 'manufacturing_out'   raw materials consumed by a production order
///   - 'manufacturing_in'    finished products produced by a production order
///   - 'sale'                normal sale of a finished product
///   - 'purchase'            stock receipt from a purchase invoice
///   - 'return'              sale return (raw stock back in)
///   - 'transfer_in/out'     warehouse-to-warehouse transfers
///   - 'adjustment'          manual stock corrections
///
/// Feature 009 (Auto-Deplete BOM on Sale) introduces:
library;

/// Raw materials consumed at sale time by an auto-deplete BOM
/// (T015 — `applyAutoDepleteForSale` writes one row per leaf raw material).
const String stockMovementSaleAutoDeplete = 'sale_auto_deplete';

/// Raw materials returned to stock when a sale with auto-deplete consumption
/// is fully or partially returned (T030 — `reverseSaleConsumption`).
const String stockMovementSaleAutoDepleteReturn = 'sale_auto_deplete_return';

/// ح-5/ب-4 (DEFECT-182): أنواع الحركات التي تُقيَّم في مطابقة دفتر الحركات
/// بـ`quantity × unit_cost` (الكمية بإشارتها: وارد يُدين المخزون وصادر
/// يُدائنه) لأن قيدها يُرحَّل بالمبلغ نفسه. الجدول والأسباب في
/// `.agents/qa/rounding_fix_b4_report.md`.
const Set<String> kValuedMovementTypes = {
  'purchase', 'purchase_return', 'purchase_return_reverse', 'void_reversal',
  'sale', 'return', 'return_cancel', 'edit_reversal', 'edit_adjustment',
  'adjustment', 'cycle_count', 'waste', 'damage', 'write_off', 'loss',
  'opening_stock', 'transfer_in', 'transfer_out', 'bond_in', 'bond_out',
  'manufacturing_in', 'manufacturing_out', 'manufacturing_reverse',
  'butchery_in', 'butchery_out', 'butchery_reverse',
  stockMovementSaleAutoDeplete, stockMovementSaleAutoDepleteReturn,
};

/// حركات بلا قيد وصافيها صفر (نقل بين مواقع المستودع نفسه): لا تُقيَّم ولا
/// تُعدّ غير قابلة للقياس.
const Set<String> kZeroNetMovementTypes = {'bin_move'};

/// قيمة دفتر الحركات والأنواع التي تعذّر قياسها (أي نوع ليس في
/// [kValuedMovementTypes] ولا [kZeroNetMovementTypes]، مثل `legacy_sale`
/// و`sale_finished_refund` ولا قيد لهما، أو نوع مجهول). لا تُعدّ متزنة.
class MovementBookValuation {
  final double value;
  final List<String> unmeasurableTypes;
  const MovementBookValuation(this.value, this.unmeasurableTypes);
}

/// [netValueByType]: Σ(quantity × unit_cost) لكل `movement_type`.
MovementBookValuation valueMovementBook(Map<String, double> netValueByType) {
  var value = 0.0;
  final unmeasurable = <String>[];
  netValueByType.forEach((type, v) {
    if (kValuedMovementTypes.contains(type)) {
      value += v;
    } else if (!kZeroNetMovementTypes.contains(type)) {
      unmeasurable.add(type);
    }
  });
  return MovementBookValuation(value, unmeasurable..sort());
}
