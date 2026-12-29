// حدُّ **قيمة** المرتجع وقفلُ التسلسل — مصدرٌ واحدٌ للمسارين (الخادم
// `server_return_exchange_guard.dart` والمستودع `ReturnsRepositoryImpl`).
// ملفٌّ عاديّ (ليس `part`) فلا يزيد بايتاً على ملفات قاعدة البيانات المسقَّفة.
import 'dart:async';
import 'dart:convert';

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
    AppDatabase db, SalesInvoiceData original,
    {bool includeVoided = false}) async {
  final gid = original.globalId;
  final rows = await (db.select(db.salesInvoices)
        ..where((s) =>
            s.saleType.equals('return') &
            (includeVoided
                ? const Constant(true)
                : s.isDeleted.equals(false)) &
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
    // ما رُدّ بلا حركةٍ ولا كميّةٍ مسجَّلة (سجلٌّ أقدم) تبقى قيمتُه المصروفة.
    if (net.isEmpty) return await _recordedReturnValue(original) ?? 0;
    final items = await (select(salesInvoiceItems)
          ..where((i) => i.invoiceId.equals(original.id) & i.deletedAt.isNull()))
        .get();
    final soldBase = <int, double>{};
    for (final i in items) {
      final f = i.quantityInBase > 0 ? i.quantityInBase : 1.0;
      soldBase[i.productId] = (soldBase[i.productId] ?? 0) + i.quantity * f;
    }
    double valueOf(Map<int, double> quantities) => calculateReturnRefundTotal(
          lines: [
            for (final i in items)
              (id: i.id, quantity: i.quantity, lineTotal: i.total),
          ],
          invoiceTotal: original.total,
          invoiceDeliveryFee: original.deliveryFee,
          returnQuantities: quantities,
          decimalPlaces: AppConstants.decimalPlaces,
        );

    // كسرُ كلِّ صنفٍ المرتجَع يُوزَّع على أسطره بالتساوي النسبيّ.
    final quantities = <int, double>{};
    for (final i in items) {
      final sold = soldBase[i.productId] ?? 0;
      final qty = net[i.productId];
      if (qty == null || sold <= 0) continue;
      final fraction = qty / sold > 1 ? 1.0 : qty / sold;
      quantities[i.id] = i.quantity * fraction;
    }
    final estimate = valueOf(quantities);

    // صنفٌ على سطرين بسعرين (وحدةٌ في عرضٍ ووحدةٌ مفردة): الحركةُ لا تقول من
    // أيّهما رجع، والتقديرُ يخطئ بفرق السعرين — يحجب مرتجعاً مشروعاً أو يردّ
    // أكثر ممّا دُفع، حتى بعد رجوع كلّ الوحدات (السطرُ الأغلى أُرجِع مرّتين).
    // فتُقرأ القيمةُ المسجَّلةُ لكلّ مرتجع.
    final twoPrices = _soldAtTwoPrices(items, net.keys.toSet());
    if (!twoPrices && !await _mayReturnUnseen(original, items, net)) {
      return estimate;
    }
    final recorded = await _recordedReturnValue(original);
    if (recorded == null) return estimate;
    final least =
        twoPrices ? valueOf(_cheapestFirst(items, net)) : estimate;
    return recorded > least ? recorded : least;
  }

  /// أعلى الفاتورة سطرٌ لا يترك مرتجعُه حركةً، ولم تُسجَّل له كميّة؟ قد يكون
  /// رُدّ قبل أن تُسجَّل الكميات.
  Future<bool> _mayReturnUnseen(SalesInvoiceData original,
      List<SalesInvoiceItem> items, Map<int, double> net) async {
    final unseen = [
      for (final i in items)
        if (!net.containsKey(i.productId)) i,
    ];
    if (unseen.isEmpty) return false;
    final recipes = (await saleConsumptionCoverage(original.id)).componentsOnly;
    if (unseen.any((i) => recipes.contains(i.id))) return true;
    final products =
        await getProductsByIds([for (final i in unseen) i.productId]);
    return products.values.any((p) => !p.trackInventory);
  }

  double _baseFactor(SalesInvoiceItem i) =>
      i.quantityInBase > 0 ? i.quantityInBase : 1.0;

  /// قيمةُ وحدة الأساس في السطر.
  double _unitValue(SalesInvoiceItem i) =>
      i.quantity > 0 ? i.total / (i.quantity * _baseFactor(i)) : 0;

  bool _soldAtTwoPrices(List<SalesInvoiceItem> items, Set<int> products) {
    final first = <int, double>{};
    for (final i in items) {
      if (!products.contains(i.productId)) continue;
      final value = _unitValue(i);
      if ((value - first.putIfAbsent(i.productId, () => value)).abs() >=
          0.0005) {
        return true;
      }
    }
    return false;
  }

  /// الكميّاتُ المرتجعة موزّعةً على أرخص أسطر كلّ صنفٍ أوّلاً (الحدُّ الأدنى لقيمتها).
  Map<int, double> _cheapestFirst(
      List<SalesInvoiceItem> items, Map<int, double> net) {
    final left = {...net};
    final out = <int, double>{};
    for (final i in [...items]
      ..sort((a, b) => _unitValue(a).compareTo(_unitValue(b)))) {
      final want = left[i.productId] ?? 0;
      final sold = i.quantity * _baseFactor(i);
      if (want <= 0 || sold <= 0) continue;
      final taken = want < sold ? want : sold;
      out[i.id] = taken / _baseFactor(i);
      left[i.productId] = want - taken;
    }
    return out;
  }

  /// قيمةُ مرتجعات الاستمارة **الحيّة** على الفاتورة، من مصدرين أيُّهما أكبر:
  ///  * سجلُّ العمليات `refund`: قيمةُ البضاعة لكلّ مرتجع (لا ينقصها خصمُ نقاط
  ///    الولاء ولا دمجُ مذكّرات الذمّة).
  ///  * صفوفُ الخزنة (نقدٌ وبنكٌ وتسويةُ ذمّة) إن حُذف السجلُّ القديم.
  /// الملغى (`cancel_return`) والمعكوس (`sales_return_reversed`) مستثنيان.
  /// `null` إن لم يبقَ ما يُقرأ.
  Future<double?> _recordedReturnValue(SalesInvoiceData original) async {
    final logs = await (select(activityLogs)
          ..where((l) =>
              l.entityType.equals('invoice') &
              l.entityId.equals(original.id) &
              l.action.isIn(
                  const ['refund', 'cancel_return', 'sales_return_reversed']))
          ..orderBy([(l) => OrderingTerm.asc(l.id)]))
        .get();
    // `cancel_return` يُكتب أيضاً لإلغاء **مستند** مرتجع، وذاك لا يمسّ مرتجعاتِ
    // الاستمارة. فمتى وُجد مستندٌ (ولو ملغى) لا يُسقَط شيء: التشدّدُ أسلم.
    final cancelsForm = logs.any((l) => l.action == 'cancel_return') &&
        (await linkedReturnDocs(this, original, includeVoided: true)).isEmpty;
    final live = <ActivityLog>[];
    final reversed = <String>{};
    var cancelled = false;
    for (final l in logs) {
      if (l.action == 'cancel_return') {
        if (!cancelsForm) continue;
        cancelled = true;
        live.clear();
      } else if (l.action == 'sales_return_reversed') {
        reversed.add((jsonDecode(l.newValue!) as Map)['returnVoucher'] as String);
      } else {
        live.add(l);
      }
    }
    // القيدُ يقول أيُّ سندٍ أُلغي بعينه، ولو كان مع الإلغاء مستندُ مرتجعٍ آخر.
    reversed.addAll(await undoneReturnVouchers(original, {
      for (final l in logs)
        if (l.action == 'refund') ?l.newValue,
    }));
    // سجلٌّ قديمٌ بلا رقم سندٍ لا يقول أهو المعكوس: تكفي حينها صفوفُ الخزنة.
    final logsUsable =
        reversed.isEmpty || live.every((l) => l.newValue != null);
    final logged = logsUsable
        ? live
            .where((l) => !reversed.contains(l.newValue))
            .fold<double>(0, (s, l) => s + (l.amount ?? 0))
        : 0.0;
    // الإلغاءُ الكامل يُبقي صفوفَ الصرف القديمة، فلا تُجمَع بعده.
    final paidOut = cancelled ? 0.0 : await _paidOut(original.id, reversed);
    final value = logged > paidOut ? logged : paidOut;
    return value > 0 ? value : null;
  }

  Future<double> _paidOut(int invoiceId, Set<String> reversed) async {
    final rows = await (select(safeTransactions)
          ..where((t) =>
              t.referenceType.equals('sales_return') &
              t.referenceId.equals(invoiceId) &
              t.category.isIn(const ['sales_return', 'sales_return_balance']) &
              t.deletedAt.isNull()))
        .get();
    return rows
        .where((t) => !reversed.contains(t.voucherNumber))
        .fold<double>(0, (s, t) => s + t.amount);
  }
}
