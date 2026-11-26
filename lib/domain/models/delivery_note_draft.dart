// سند (إذن) التسليم للمندوبين — النماذج والحساب النقي.
//
// المرجع: `.agents/qa/schema_201_spec_v2.md` §2. **بلا أيّ اعتمادٍ على قاعدة
// البيانات أو الواجهة** — الدوالُّ هنا هي نفسُها التي يعيد الخادمُ حسابَها عند
// الإصدار والتأكيد (P3-ج1).
//
// ═══ دورة الحياة (بنص الشركة) ═══
//  • حالتان فقط: `not_delivered` (لم يتم) ثم `delivered` (تم). **الإلغاء ليس
//    حالةً ثالثة**: أعمدةٌ مستقلة (`cancelled_at/by/reason`) والحالةُ تبقى
//    `not_delivered`؛ والمسلَّمُ لا يُلغى. **لا تعديلَ بعد الإصدار**: الكمياتُ
//    تُحدَّد عند الإصدار ضمن المتبقي ثم تُقفَل.
//
// ═══ القواعد ═══
//  • **المطلوب** = كمية سطر الفاتورة − المرتجع المخصَّص للسطر.
//  • **المحسوب على الأذون** = Σ qty في الأذون غير الملغاة وغير المحذوفة،
//    **مسلَّمةً ومفتوحةً معاً** (المفتوحُ يحجز كميتَه).
//  • **المتبقي** = max(0، المطلوب − المحسوب). وإن صار الفرقُ سالباً
//    (مرتجعٌ بعد إصدار) يُنبَّه، ويُرفض التأكيد.
//  • **التحقق**: الكميةُ ≥ 0 وعددٌ حقيقيّ وَ≤ المتبقي.
//  • **المرتجع يُحسب بالصنف وبالوحدة الأساسية** ويُوزَّع على أسطر الصنف نفسِه
//    بترتيب `sort_order` تصاعدياً ثمّ يُقسم على `quantity_in_base`.
//  • **تقدّمُ التسليم** رقمٌ مشتقّ (مسلَّم ÷ مطلوب) لا حالةٌ مخزَّنة.
//
// 🔴 **السند مستندُ شحنٍ بلا أثرٍ مخزنيٍّ ولا ماليّ**: لا شيءَ في هذا الملفّ
// ولا في واجهة المستودع المقابلة يمسّ المخزونَ أو الحركاتِ أو القيود.
import 'dart:math' show Random;

/// حالةُ الإذن (`status`): حالتان فقط. الإلغاءُ علامةٌ منفصلة لا حالة.
enum DeliveryNoteStatus {
  notDelivered('not_delivered'),
  delivered('delivered');

  const DeliveryNoteStatus(this.code);
  final String code;

  static DeliveryNoteStatus fromCode(String? code) =>
      DeliveryNoteStatus.values.firstWhere(
        (s) => s.code == code,
        orElse: () => DeliveryNoteStatus.notDelivered,
      );
}

/// فارقٌ يُهمَل في الكميات الكسرية (دونه خطأُ الفاصلة العائمة لا فرقٌ حقيقيّ).
const double kDeliveryQtyEpsilon = 1e-9;

/// يُسقط ضجيجَ الفاصلة العائمة: `0.1 + 0.2` تصير `0.3` تماماً.
double normalizeDeliveryQty(double v) {
  if (v.isNaN || v.isInfinite) return v;
  final r = (v * 1e9).round() / 1e9;
  return r == 0 ? 0.0 : r;
}

/// سطرُ الفاتورة كما يراه الإذن (حقائقُ للقراءة فقط).
class DeliveryInvoiceLineInfo {
  const DeliveryInvoiceLineInfo({
    required this.invoiceItemId,
    required this.productId,
    required this.productName,
    required this.quantity,
    this.productCode = '',
    this.barcode = '',
    this.unitName,
    this.quantityInBase = 1,
    this.sortOrder = 0,
    this.lineTotal = 0,
  });

  /// قيمةُ السطر (`sales_invoice_items.total` الصافي) — وزنُ السطر في تقدّم التسليم.
  final double lineTotal;

  final int invoiceItemId;
  final int productId;
  final String productName;
  final String productCode;

  /// باركودُ الصنف — لالتقاط الماسح فقط (لا عمودَ جديد: من `products`).
  final String barcode;

  /// كميةُ السطر بوحدته.
  final double quantity;
  final String? unitName;

  /// معاملُ تحويل وحدة السطر إلى الأساسية (`quantity_in_base`).
  final double quantityInBase;
  final int sortOrder;
}

/// سطرٌ في إذنٍ **سابق** (مسلَّماً كان أو مفتوحاً أو ملغى).
class DeliveryPriorEntry {
  const DeliveryPriorEntry({
    required this.noteId,
    required this.noteNumber,
    required this.status,
    required this.invoiceItemId,
    required this.qty,
    this.noteDate,
    this.cancelled = false,
    this.deleted = false,
  });

  final int noteId;
  final String noteNumber;

  /// تاريخُ الإذن (`delivery_notes.note_date`) — للعرض في شريحة الإذن السابق.
  final DateTime? noteDate;
  final DeliveryNoteStatus status;
  final int invoiceItemId;

  /// كميةُ هذا الإذن (`delivery_note_items.qty`).
  final double qty;

  /// ملغى (`cancelled_at IS NOT NULL`) — الحالةُ تبقى `not_delivered`.
  final bool cancelled;

  /// حذفٌ منطقيٌّ (`deleted_at IS NOT NULL`).
  final bool deleted;

  /// هل يُحتسب (يحجز كميتَه)؟ كلُّ إذنٍ غير ملغى وغير محذوف، **مسلَّماً كان أو
  /// مفتوحاً**.
  bool get counts => !cancelled && !deleted;

  /// هل هو مسلَّمٌ فعلاً (لتقدّم التسليم)؟
  bool get isDelivered => counts && status == DeliveryNoteStatus.delivered;
}

/// إذنٌ سابقٌ على الفاتورة كما تعرضه الشريحة: رقمُه وتاريخُه وحالتُه ومجموعُ ما
/// سلّمه. [counts] ⇒ يُحتسب (غيرُ ملغى).
class DeliveryPriorNote {
  const DeliveryPriorNote({
    required this.noteId,
    required this.noteNumber,
    required this.status,
    required this.itemCount,
    this.noteDate,
    this.cancelled = false,
  });

  final int noteId;
  final String noteNumber;
  final DateTime? noteDate;
  final DeliveryNoteStatus status;
  final bool cancelled;

  /// عددُ الأصناف (الأسطر) في الإذن. **لا مجموعَ كمّيّاتٍ**: أسطرُه بوحداتٍ
  /// مختلفة فجمعُها رقمٌ مضلِّل (ردّ الشركة §05).
  final int itemCount;

  bool get counts => !cancelled;
}

/// فاتورةٌ مرجعيّةٌ بكلّ ما يلزم الحساب.
class DeliveryInvoiceInfo {
  const DeliveryInvoiceInfo({
    required this.invoiceId,
    required this.invoiceNumber,
    required this.lines,
    this.invoiceDate,
    this.total = 0,
    this.partyId,
    this.partyName = '',
    this.warehouseId,
    this.warehouseName = '',
    this.repEmployeeId,
    this.voided = false,
    this.isReturn = false,
    this.returnedBaseByProduct = const {},
    this.priorEntries = const [],
  });

  final int invoiceId;
  final String invoiceNumber;
  final DateTime? invoiceDate;
  final double total;
  final int? partyId;
  final String partyName;
  final int? warehouseId;
  final String warehouseName;

  /// ختمُ مندوب الفاتورة — القيمةُ الافتراضيةُ لمندوب الإذن.
  final int? repEmployeeId;

  /// فاتورةٌ ملغاة (`status` ملغى) — لا يُصدَر عليها إذن.
  final bool voided;

  /// فاتورةُ مرتجع (`sale_type='return'` أو `status='returned'`).
  final bool isReturn;
  final List<DeliveryInvoiceLineInfo> lines;

  /// المرتجعُ **بالوحدة الأساسية لكلّ صنف** (`productId` ← الكمية).
  final Map<int, double> returnedBaseByProduct;
  final List<DeliveryPriorEntry> priorEntries;

  /// كلُّ إذنٍ سابقٍ **غيرِ محذوف** (مسلَّماً كان أو مفتوحاً أو ملغى) مرّةً
  /// واحدة، بترتيب ظهوره. المحتسَبُ منها [DeliveryPriorNote.counts] وحدَه.
  List<DeliveryPriorNote> get priorNotes {
    final items = <int, Set<int>>{};
    final first = <int, DeliveryPriorEntry>{};
    for (final e in priorEntries) {
      if (e.deleted) continue;
      first.putIfAbsent(e.noteId, () => e);
      final s = items.putIfAbsent(e.noteId, () => <int>{});
      if (e.qty > kDeliveryQtyEpsilon) s.add(e.invoiceItemId);
    }
    return [
      for (final id in first.keys)
        DeliveryPriorNote(
          noteId: id,
          noteNumber: first[id]!.noteNumber,
          noteDate: first[id]!.noteDate,
          status: first[id]!.status,
          cancelled: first[id]!.cancelled,
          itemCount: items[id]!.length,
        ),
    ];
  }

  /// تقدّمُ التسليم للفاتورة (0..1) **موزوناً بقيمة السطر (P3-ج2)**:
  /// Σ(نسبة التسليم للسطر × قيمته) ÷ Σ(قيم الأسطر ذات المطلوب). فاتورةٌ مجموعُ
  /// قيمها صفر ⇒ متوسّطُ النِّسَب (سلوكُ P3-ج1). لا مجموعَ كمّيّات (وحداتٌ مختلفة).
  /// المسلَّمُ هنا هو المؤكَّدُ فقط (لا المفتوح). لا أسطرَ بمطلوبٍ ⇒ 0.
  double get deliveryProgress {
    final returned = allocateReturnedToLines(lines, returnedBaseByProduct);
    final pairs = <(double, double, double)>[];
    for (final l in lines) {
      final need = deliveryOrderedQty(
        invoiceQty: l.quantity,
        returnedQty: returned[l.invoiceItemId] ?? 0,
      );
      var delivered = 0.0;
      for (final e in priorEntries) {
        if (e.invoiceItemId == l.invoiceItemId && e.isDelivered) {
          delivered += e.qty;
        }
      }
      pairs.add((need, delivered, l.lineTotal));
    }
    return deliveryProgressWeightedOf(pairs);
  }
}

/// تقدّمُ التسليم الموزون من ثلاثيات (مطلوب، مسلَّم، قيمةُ السطر): الأسطرُ ذات
/// المطلوب الموجب وحدَها، ومجموعُ قيمها صفرٌ أو أقلّ ⇒ [deliveryProgressOf].
double deliveryProgressWeightedOf(Iterable<(double, double, double)> triples) {
  var weight = 0.0;
  var sum = 0.0;
  for (final (need, delivered, value) in triples) {
    final r = normalizeDeliveryQty(need);
    if (r <= kDeliveryQtyEpsilon || value <= 0) continue;
    final ratio = normalizeDeliveryQty(delivered) / r;
    sum += (ratio < 0 ? 0.0 : (ratio > 1 ? 1.0 : ratio)) * value;
    weight += value;
  }
  if (weight <= 0) {
    return deliveryProgressOf([for (final (n, d, _) in triples) (n, d)]);
  }
  return sum / weight;
}

// ═══════════════════════ الدوالُّ النقية ═══════════════════════

/// تقدّمُ التسليم من أزواج (مطلوب، مسلَّم) لكلّ سطر: متوسّطُ النِّسَب (كلُّ نسبةٍ
/// محصورةٌ في 0..1) على الأسطر ذات المطلوب الموجب. المصدرُ الوحيدُ للرقم في
/// الواجهة والخادم.
double deliveryProgressOf(Iterable<(double, double)> pairs) {
  var n = 0;
  var sum = 0.0;
  for (final (need, delivered) in pairs) {
    final r = normalizeDeliveryQty(need);
    if (r <= kDeliveryQtyEpsilon) continue;
    n++;
    final ratio = normalizeDeliveryQty(delivered) / r;
    sum += ratio < 0 ? 0.0 : (ratio > 1 ? 1.0 : ratio);
  }
  return n == 0 ? 0.0 : sum / n;
}

/// يوزّع المرتجعَ الأساسيَّ لكلّ صنفٍ على أسطره (ترتيبُ `sort_order` تصاعدياً)
/// ويعيده **بوحدة السطر**: `invoiceItemId` ← كميةٌ مرتجعة.
Map<int, double> allocateReturnedToLines(
  List<DeliveryInvoiceLineInfo> lines,
  Map<int, double> returnedBaseByProduct,
) {
  final byProduct = <int, List<DeliveryInvoiceLineInfo>>{};
  for (final l in lines) {
    byProduct.putIfAbsent(l.productId, () => []).add(l);
  }
  final out = <int, double>{for (final l in lines) l.invoiceItemId: 0.0};
  byProduct.forEach((productId, group) {
    group.sort((a, b) {
      final c = a.sortOrder.compareTo(b.sortOrder);
      return c != 0 ? c : a.invoiceItemId.compareTo(b.invoiceItemId);
    });
    var left = returnedBaseByProduct[productId] ?? 0.0;
    for (final l in group) {
      if (left <= kDeliveryQtyEpsilon) break;
      final qib = l.quantityInBase > 0 ? l.quantityInBase : 1.0;
      final capBase = l.quantity * qib;
      final take = left < capBase ? left : capBase;
      out[l.invoiceItemId] = normalizeDeliveryQty(take / qib);
      left -= take;
    }
  });
  return out;
}

/// المطلوب = كمية السطر − المرتجع منه (لا يقلّ عن الصفر).
double deliveryOrderedQty({
  required double invoiceQty,
  required double returnedQty,
}) {
  final v = normalizeDeliveryQty(invoiceQty - returnedQty);
  return v < 0 ? 0.0 : v;
}

/// المحسوبُ على الأذون لسطرٍ = Σ qty في الأذون **غير الملغاة وغير المحذوفة**
/// (مسلَّمةً ومفتوحةً). [excludeNoteId] يستثني إذناً بعينه (عرضُ إذنٍ محفوظ).
double deliveryPreviouslyDelivered(
  int invoiceItemId,
  Iterable<DeliveryPriorEntry> entries, {
  int? excludeNoteId,
}) {
  var sum = 0.0;
  for (final e in entries) {
    if (e.invoiceItemId != invoiceItemId || !e.counts) continue;
    if (excludeNoteId != null && e.noteId == excludeNoteId) continue;
    sum += e.qty;
  }
  return normalizeDeliveryQty(sum);
}

/// المتبقي **الخام** = المطلوب − المحسوب على الأذون — وقد يكون سالباً (مرتجعٌ
/// بعد إصدار) فيُنبَّه عليه.
double deliveryRemainingRaw({
  required double ordered,
  required double previouslyDelivered,
}) => normalizeDeliveryQty(ordered - previouslyDelivered);

/// المتبقي = max(0, الخام).
double deliveryRemaining({
  required double ordered,
  required double previouslyDelivered,
}) {
  final raw = deliveryRemainingRaw(
    ordered: ordered,
    previouslyDelivered: previouslyDelivered,
  );
  return raw < 0 ? 0.0 : raw;
}

/// لونُ المتبقي: صفرٌ ⇒ أخضر، موجبٌ ⇒ برتقالي، سالبٌ ⇒ تنبيهٌ أحمر.
enum DeliveryRemainingTone { done, pending, over }

DeliveryRemainingTone deliveryRemainingTone(double rawRemaining) {
  if (rawRemaining < -kDeliveryQtyEpsilon) return DeliveryRemainingTone.over;
  if (rawRemaining > kDeliveryQtyEpsilon) return DeliveryRemainingTone.pending;
  return DeliveryRemainingTone.done;
}

/// خطأُ حقل «الكمية».
enum DeliveredError { notANumber, negative, exceedsRemaining }

/// يتحقّق من الكمية: `null` ⇒ صالح. القيمةُ `NaN` تعني نصّاً غيرَ مقروء.
DeliveredError? validateDelivered(double delivered, double remaining) {
  if (delivered.isNaN || delivered.isInfinite) return DeliveredError.notANumber;
  final d = normalizeDeliveryQty(delivered);
  if (d < 0) return DeliveredError.negative;
  if (d > normalizeDeliveryQty(remaining) + kDeliveryQtyEpsilon) {
    return DeliveredError.exceedsRemaining;
  }
  return null;
}

/// سطرُ الإذن في المسودّة.
class DeliveryNoteLine {
  const DeliveryNoteLine({
    required this.invoiceItemId,
    required this.productId,
    required this.productName,
    required this.orderedQty,
    required this.previouslyDelivered,
    this.productCode = '',
    this.barcode = '',
    this.unitName,
    this.quantityInBase = 1,
    this.sortOrder = 0,
    this.deliveredNow = 0,
  });

  final int invoiceItemId;
  final int productId;
  final String productName;
  final String productCode;
  final String barcode;
  final String? unitName;
  final double quantityInBase;
  final int sortOrder;

  /// المطلوب (لقطةٌ للعرض؛ الحقيقةُ تُعاد عند الإصدار على الخادم).
  final double orderedQty;

  /// المحسوبُ على الأذون الأخرى (مسلَّمةً ومفتوحةً، غيرَ الملغاة).
  final double previouslyDelivered;

  /// كميةُ هذا الإذن بوحدة السطر (`NaN` = نصٌّ غيرُ مقروء).
  final double deliveredNow;

  double get remainingRaw => deliveryRemainingRaw(
    ordered: orderedQty,
    previouslyDelivered: previouslyDelivered,
  );
  double get remaining => remainingRaw < 0 ? 0.0 : remainingRaw;
  DeliveryRemainingTone get tone => deliveryRemainingTone(remainingRaw);
  DeliveredError? get error => validateDelivered(deliveredNow, remaining);
  bool get hasPositiveDelivery => error == null && deliveredNow > 0;

  /// بعد هذا الإذن (للعرض فقط).
  double get remainingAfter =>
      normalizeDeliveryQty(remaining - (deliveredNow.isNaN ? 0 : deliveredNow));

  DeliveryNoteLine copyWith({double? deliveredNow}) => DeliveryNoteLine(
    invoiceItemId: invoiceItemId,
    productId: productId,
    productName: productName,
    productCode: productCode,
    barcode: barcode,
    unitName: unitName,
    quantityInBase: quantityInBase,
    sortOrder: sortOrder,
    orderedQty: orderedQty,
    previouslyDelivered: previouslyDelivered,
    deliveredNow: deliveredNow ?? this.deliveredNow,
  );
}

/// يبني أسطرَ الإذن من فاتورةٍ مرجعيّة: المطلوب والمحسوبُ على الأذون محسوبان،
/// والكميةُ صفر.
List<DeliveryNoteLine> buildDeliveryLines(DeliveryInvoiceInfo invoice) {
  final returned = allocateReturnedToLines(
    invoice.lines,
    invoice.returnedBaseByProduct,
  );
  final sorted = [...invoice.lines]
    ..sort((a, b) {
      final c = a.sortOrder.compareTo(b.sortOrder);
      return c != 0 ? c : a.invoiceItemId.compareTo(b.invoiceItemId);
    });
  return [
    for (final l in sorted)
      DeliveryNoteLine(
        invoiceItemId: l.invoiceItemId,
        productId: l.productId,
        productName: l.productName,
        productCode: l.productCode,
        barcode: l.barcode,
        unitName: l.unitName,
        quantityInBase: l.quantityInBase,
        sortOrder: l.sortOrder,
        orderedQty: deliveryOrderedQty(
          invoiceQty: l.quantity,
          returnedQty: returned[l.invoiceItemId] ?? 0,
        ),
        previouslyDelivered: deliveryPreviouslyDelivered(
          l.invoiceItemId,
          invoice.priorEntries,
        ),
      ),
  ];
}

/// أسبابُ منع **الإصدار**.
enum DeliveryDraftIssue {
  noInvoice,
  invoiceVoided,
  invoiceIsReturn,
  invalidQuantity,
  noPositiveLine,

  /// الإذنُ صادرٌ سلفاً: لا إعادةَ إصدارٍ ولا تعديل (لا تعديلَ بعد الإصدار).
  alreadyIssued,
}

/// مفتاحُ طلبٍ ثابتٌ للإذن الجديد: يُرسَل مع كلّ محاولةِ إصدار فلا يتكرّر الإذنُ
/// عند إعادة المحاولة بعد انقطاع. 128 بتاً عشوائيّاً بصيغة 32 خانة سداسيّة.
String newDeliveryRequestId() {
  final r = Random.secure();
  final b = StringBuffer();
  for (var i = 0; i < 16; i++) {
    b.write(r.nextInt(256).toRadixString(16).padLeft(2, '0'));
  }
  return b.toString();
}

/// اسمُ الوحدة حين لا وحدةَ للسطر (مفتاحُ [DeliveryNoteDraft.deliveredByUnit]).
const String kDeliveryNoUnit = '—';

/// الإذنُ — الحالةُ الكاملة: جديدٌ قيدَ الإصدار ([isNew]) أو صادرٌ مقفلٌ.
class DeliveryNoteDraft {
  const DeliveryNoteDraft({
    this.invoice,
    this.lines = const [],
    this.repEmployeeId,
    this.deliveryDate,
    this.deliveryAddress = '',
    this.notes = '',
    this.status = DeliveryNoteStatus.notDelivered,
    this.cancelled = false,
    this.cancelReason,
    this.deliveredAt,
    this.noteId,
    this.noteNumber,
    this.clientRequestId = '',
  });

  /// `not_delivered` | `delivered`. الإلغاءُ في [cancelled] لا هنا.
  final DeliveryNoteStatus status;

  /// ملغى (غيرُ المسلَّم فقط) — الحالةُ تبقى `not_delivered`.
  final bool cancelled;
  final String? cancelReason;

  /// تاريخُ التسليم الفعليّ عند التأكيد.
  final DateTime? deliveredAt;

  /// معرّفُ الإذن المحفوظ ورقمُه الحقيقيّ — `null` قبل الإصدار (الرقمُ
  /// يُولَّد عند الإصدار ولا يُعرض رقمٌ متوقَّع).
  final int? noteId;
  final String? noteNumber;

  /// مفتاحُ منع التكرار الثابتُ (انظر [newDeliveryRequestId]).
  final String clientRequestId;

  /// الفاتورةُ المرجعية — `null` ⇒ لم تُختَر بعد.
  final DeliveryInvoiceInfo? invoice;
  final List<DeliveryNoteLine> lines;
  final int? repEmployeeId;

  /// تاريخُ الإصدار (`delivery_notes.note_date`).
  final DateTime? deliveryDate;

  /// عنوانُ التسليم — نصٌّ حرٌّ متعدّد الأسطر، يُحفَظ في العمود المستقلّ
  /// `delivery_notes.delivery_address` (قرارُ المالك 2026-11-22). يُكتب عند
  /// الإصدار فقط ثم يُجمَّد.
  final String deliveryAddress;
  final String notes;

  int? get invoiceId => invoice?.invoiceId;

  /// إذنٌ جديدٌ لم يُصدَر بعد.
  bool get isNew => noteId == null;

  /// **لا تعديلَ بعد الإصدار**: كلُّ حقلٍ وكميةٍ مقفلةٌ ما إن صدر الإذن.
  bool get isLocked => !isNew;

  /// يُؤكَّد تسليمُه: صادرٌ لم يُسلَّم ولم يُلغَ.
  bool get canConfirm =>
      !isNew && !cancelled && status == DeliveryNoteStatus.notDelivered;

  /// يُلغى: غيرُ المسلَّم وغيرُ الملغى (المسلَّمُ لا يُلغى).
  bool get canCancel => canConfirm;

  // 🔴 لا «مجموعَ مسلَّمٍ» واحداً: الأسطرُ بوحداتٍ مختلفة (كيس/عبوة/متر)
  // وجمعُها رقمٌ مضلِّل (ردّ الشركة §05). يُعرض بدلَه [itemsInNote] من
  // [lines].length، أو [deliveredByUnit] لكلّ وحدةٍ على حدة.

  /// عددُ الأصناف (الأسطر) ذاتِ الكمية الموجبة الصالحة ضمن هذا الإذن.
  int get itemsInNote => lines.where((l) => l.hasPositiveDelivery).length;

  /// عددُ الأسطر المخالفة (سالبٌ أو أكبرُ من المتبقي أو غيرُ رقم).
  int get violatingLines => lines.where((l) => l.error != null).length;

  /// الكميةُ **لكلّ وحدةٍ على حدة** (الأسطرُ الصالحةُ الموجبةُ فقط).
  Map<String, double> get deliveredByUnit {
    final out = <String, double>{};
    for (final l in lines) {
      if (!l.hasPositiveDelivery) continue;
      final u = (l.unitName == null || l.unitName!.isEmpty)
          ? kDeliveryNoUnit
          : l.unitName!;
      out[u] = normalizeDeliveryQty((out[u] ?? 0) + l.deliveredNow);
    }
    return out;
  }

  /// الأسطرُ التي فيها تنبيه «مرتجعٌ بعد إصدار» (المتبقي الخام سالب).
  List<DeliveryNoteLine> get overDeliveredLines => [
    for (final l in lines)
      if (l.tone == DeliveryRemainingTone.over) l,
  ];

  /// كميةٌ غيرُ صالحةٍ في أيّ سطر (تتجاوز المتبقي أو سالبٌ أو غيرُ رقم).
  bool get hasInvalidQuantity => lines.any((l) => l.error != null);

  /// أسبابُ منع **الإصدار**: الفاتورةُ شرطٌ إلزاميّ، والكمّيّاتُ المخالفةُ تُمنع،
  /// وسطرٌ موجبٌ واحدٌ على الأقلّ.
  List<DeliveryDraftIssue> issueIssues() {
    final inv = invoice;
    if (inv == null) return const [DeliveryDraftIssue.noInvoice];
    return [
      if (!isNew) DeliveryDraftIssue.alreadyIssued,
      if (inv.voided) DeliveryDraftIssue.invoiceVoided,
      if (inv.isReturn) DeliveryDraftIssue.invoiceIsReturn,
      if (hasInvalidQuantity) DeliveryDraftIssue.invalidQuantity,
      if (!lines.any((l) => l.hasPositiveDelivery) && !hasInvalidQuantity)
        DeliveryDraftIssue.noPositiveLine,
    ];
  }

  bool get canIssue => issueIssues().isEmpty;

  /// «تسليم كل المتبقي»: يضع المتبقي في كلّ سطر.
  DeliveryNoteDraft deliverAllRemaining() => copyWith(
    lines: [for (final l in lines) l.copyWith(deliveredNow: l.remaining)],
  );

  /// يصفّر الكميات في كلّ الأسطر.
  DeliveryNoteDraft clearDelivered() =>
      copyWith(lines: [for (final l in lines) l.copyWith(deliveredNow: 0)]);

  /// هل كلُّ الأسطر ذاتِ المتبقي الموجب مسلَّمةٌ بكاملها الآن؟
  bool get isAllRemainingDelivered {
    final open = lines.where((l) => l.remaining > kDeliveryQtyEpsilon);
    if (open.isEmpty) return false;
    return open.every(
      (l) =>
          !l.deliveredNow.isNaN &&
          (l.deliveredNow - l.remaining).abs() <= kDeliveryQtyEpsilon,
    );
  }

  DeliveryNoteDraft copyWith({
    DeliveryInvoiceInfo? invoice,
    bool clearInvoice = false,
    List<DeliveryNoteLine>? lines,
    int? repEmployeeId,
    bool clearRep = false,
    DateTime? deliveryDate,
    String? deliveryAddress,
    String? notes,
    DeliveryNoteStatus? status,
    bool? cancelled,
    String? cancelReason,
    DateTime? deliveredAt,
    int? noteId,
    String? noteNumber,
    String? clientRequestId,
  }) => DeliveryNoteDraft(
    invoice: clearInvoice ? null : (invoice ?? this.invoice),
    lines: lines ?? this.lines,
    repEmployeeId: clearRep ? null : (repEmployeeId ?? this.repEmployeeId),
    deliveryDate: deliveryDate ?? this.deliveryDate,
    deliveryAddress: deliveryAddress ?? this.deliveryAddress,
    notes: notes ?? this.notes,
    status: status ?? this.status,
    cancelled: cancelled ?? this.cancelled,
    cancelReason: cancelReason ?? this.cancelReason,
    deliveredAt: deliveredAt ?? this.deliveredAt,
    noteId: noteId ?? this.noteId,
    noteNumber: noteNumber ?? this.noteNumber,
    clientRequestId: clientRequestId ?? this.clientRequestId,
  );

  /// إذنٌ جديدٌ على فاتورةٍ مختارة: العميلُ والأصنافُ من الفاتورة، والمندوبُ من
  /// ختمها، والكميةُ صفر.
  factory DeliveryNoteDraft.forInvoice(
    DeliveryInvoiceInfo invoice, {
    DateTime? deliveryDate,
    String clientRequestId = '',
  }) => DeliveryNoteDraft(
    invoice: invoice,
    lines: buildDeliveryLines(invoice),
    repEmployeeId: invoice.repEmployeeId,
    deliveryDate: deliveryDate,
    clientRequestId: clientRequestId,
  );
}
