// حدُّ **قيمة** المرتجع وقفلُ التسلسل — مصدرٌ واحدٌ للمسارين (الخادم
// `server_return_exchange_guard.dart` والمستودع `ReturnsRepositoryImpl`).
// ملفٌّ عاديّ (ليس `part`) فلا يزيد بايتاً على ملفات قاعدة البيانات المسقَّفة.
import 'dart:async';

import 'package:drift/drift.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/utils/financial_utils.dart';
import '../../../domain/models/return_original_link.dart';
import '../../../domain/models/return_refund_calculator.dart';
import '../database.dart';

/// سماحيةُ التقريب في حدّ القيمة (نفسُها عند الخادم والمستودع).
/// Quantity tolerance (base units), half of the smallest quantity step (3 dp).
/// One constant for the repository and the server guard.
const double kReturnQtyTolerance = 0.0005;

/// True when [newValue] exceeds [remaining] by more than half a minor unit of
/// the active currency (compared in minor units via [FinancialUtils]).
bool returnValueExceeds(double newValue, double remaining) =>
    FinancialUtils.toMinorUnits(newValue.abs()) >
    FinancialUtils.toMinorUnits(remaining);

/// يُرمى حين يتجاوز مجموعُ المرتجعات على فاتورةٍ قيمتَها.
class ReturnValueOverInvoiceException implements Exception {
  const ReturnValueOverInvoiceException();

  static const String message = 'مجموع المرتجعات على هذه الفاتورة يتجاوز قيمتها';

  @override
  String toString() => message;
}

/// قفلُ FIFO غيرُ متداخلٍ بحسب معرّف الفاتورة الأصلية. **نسخةٌ واحدةٌ** يأخذها
/// معالجُ الـAPI ومستودعُ المرتجعات معاً، فطلبان متزامنان من المسارين
/// يتسلسلان. [acquire] يعيد دالةَ التحرير (idempotent)؛ المفتاحُ null لا يأخذ
/// قفلاً. **غيرُ متداخل**: لا تستدعِ أخذَ القفل نفسِه ممّن يحمله.
class ReturnInvoiceLock {
  ReturnInvoiceLock._();
  static final Map<int, Future<void>> _tails = {};

  static Future<void Function()> acquire(int? invoiceId) async {
    if (invoiceId == null) return () {};
    final previous = _tails[invoiceId] ?? Future<void>.value();
    final gate = Completer<void>();
    final tail = previous.then((_) => gate.future);
    _tails[invoiceId] = tail;
    await previous;
    var released = false;
    return () {
      if (released) return;
      released = true;
      gate.complete();
      if (identical(_tails[invoiceId], tail)) _tails.remove(invoiceId);
    };
  }

  /// [action] تحت قفل [invoiceId]، ويُحرَّر في `finally`.
  static Future<T> run<T>(int? invoiceId, Future<T> Function() action) async {
    final release = await acquire(invoiceId);
    try {
      return await action();
    } finally {
      release();
    }
  }
}

/// مستنداتُ المردود (`sale_type='return'`) المرتبطة بـ[original] عبر `notes`.
Future<List<SalesInvoiceData>> linkedReturnDocs(
    AppDatabase db, SalesInvoiceData original) async {
  final gid = original.globalId;
  final rows = await (db.select(db.salesInvoices)
        ..where((s) =>
            s.saleType.equals('return') &
            s.isDeleted.equals(false) &
            s.notes.like('Return for invoice #%') &
            (s.notes.like('%#${original.id}%') |
                (gid == null || gid.isEmpty
                    ? const Constant(false)
                    : s.notes.like('%|gid:$gid%')))))
      .get();
  return [
    for (final r in rows)
      if (() {
        final noteGid = returnOriginalGidFromNote(r.notes);
        return noteGid != null && gid != null && gid.isNotEmpty
            ? noteGid == gid
            : returnOriginalIdFromNote(r.notes) == original.id;
      }())
        r,
  ];
}

extension SalesReturnValueCap on AppDatabase {
  /// قيمةُ المرتجعات السابقة على [original] بالشكلين المحفوظين:
  ///  1. مستنداتُ المرتجع: `|total|` كما سُجِّل (قد يعلو سعرُه سعرَ البيع).
  ///  2. حركاتُ مرتجع المكتب/المسودات (بلا مستند): صافي كميّتها (بوحدة الأساس)
  ///     مسعَّراً بصيغة `calculateReturnRefundTotal` نفسِها التي صُرف بها.
  Future<double> returnedValueOnInvoice(SalesInvoiceData original) async {
    final docs = (await linkedReturnDocs(this, original))
        .fold<double>(0, (s, r) => s + r.total.abs());
    return docs + await _standaloneReturnedValue(original);
  }

  /// ما بقي من قيمة [original] بعد المرتجعات السابقة (قد يكون سالباً).
  Future<double> returnValueRemaining(SalesInvoiceData original) async =>
      original.total - await returnedValueOnInvoice(original);

  /// يرمي [ReturnValueOverInvoiceException] إن جاوز [newValue] المتبقي.
  Future<void> assertReturnValueWithinInvoice(
    SalesInvoiceData original,
    double newValue,
  ) async {
    final remaining = await returnValueRemaining(original);
    if (returnValueExceeds(newValue, remaining)) {
      throw const ReturnValueOverInvoiceException();
    }
  }

  Future<double> _standaloneReturnedValue(SalesInvoiceData original) async {
    final net = await getStandaloneReturnedNetByProduct(original.id);
    net.removeWhere((_, qty) => qty <= 0);
    if (net.isEmpty) return 0;
    final items = await (select(salesInvoiceItems)
          ..where((i) => i.invoiceId.equals(original.id) & i.deletedAt.isNull()))
        .get();
    final soldBase = <int, double>{};
    for (final i in items) {
      final f = i.quantityInBase > 0 ? i.quantityInBase : 1.0;
      soldBase[i.productId] = (soldBase[i.productId] ?? 0) + i.quantity * f;
    }
    // كسرُ كلِّ صنفٍ المرتجَع يُوزَّع على أسطره بالتساوي النسبيّ.
    final quantities = <int, double>{};
    for (final i in items) {
      final sold = soldBase[i.productId] ?? 0;
      final qty = net[i.productId];
      if (qty == null || sold <= 0) continue;
      final fraction = qty / sold > 1 ? 1.0 : qty / sold;
      quantities[i.id] = i.quantity * fraction;
    }
    return calculateReturnRefundTotal(
      lines: [
        for (final i in items)
          (id: i.id, quantity: i.quantity, lineTotal: i.total),
      ],
      invoiceTotal: original.total,
      invoiceDeliveryFee: original.deliveryFee,
      returnQuantities: quantities,
      decimalPlaces: AppConstants.decimalPlaces,
    );
  }
}
