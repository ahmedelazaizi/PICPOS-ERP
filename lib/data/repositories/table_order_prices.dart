// السعرُ المحفوظ لحظةَ الطلب يُحصَّل: سطرُ بيعةِ طاولةٍ بسعرٍ أقرّه الرئيسي
// ساعةَ طلبه ([LineConfig.basePrice]) ليس سعراً معدَّلاً، وإن رُفع سعرُ الصنف أو
// إضافتِه أو انتهى عرضُه قبل الدفع. وما لم يُقرّه يبقى للبوّابة كما كان.
import '../../domain/models/line_extras.dart';
import '../../domain/pricing/line_price_resolver.dart' show kLinePriceTolerance;
import '../database/database.dart';
import 'offer_price_verifier.dart';

/// مواضعُ [lines] التي على طلبات الدفعات [paymentGids] بسعرها ومعاملها. لا يُقبل
/// من سطرٍ أكثرُ مما طُلب منه.
Future<Set<int>> orderedPriceLines(
  AppDatabase db,
  Iterable<String> paymentGids,
  List<OfferSaleLine> lines,
) async {
  if (paymentGids.isEmpty) return const {};
  final payments = await (db.select(db.tableOrderPayments)
        ..where((p) => p.globalId.isIn(paymentGids)))
      .get();
  if (payments.isEmpty) return const {};
  final rows = [
    for (final row in await (db.select(db.tableOrderItems)
          ..where((i) =>
              i.tableOrderId.isIn({for (final p in payments) p.tableOrderId})))
        .get())
      if (_agreed(row)) row,
  ];

  final left = {for (final row in rows) row.id: row.quantity};
  final out = <int>{};
  for (final (index, line) in lines.indexed) {
    final same = [
      for (final row in rows)
        if (row.productId == line.productId &&
            row.quantityInBase == line.quantityInBase &&
            (row.unitPrice - line.unitPrice).abs() <= kLinePriceTolerance)
          row.id,
    ];
    final ordered = same.fold<double>(0, (sum, id) => sum + left[id]!);
    if (same.isEmpty || line.quantity > ordered + 1e-9) continue;
    var wanted = line.quantity;
    for (final id in same) {
      final part = left[id]! < wanted ? left[id]! : wanted;
      left[id] = left[id]! - part;
      wanted -= part;
    }
    out.add(index);
  }
  return out;
}
bool _agreed(TableOrderItem row) {
  final config = LineConfig.parse(row.configJson);
  final base = config?.basePrice;
  return base != null &&
      (base + config!.addOnsPrice - row.unitPrice).abs() <= kLinePriceTolerance;
}
