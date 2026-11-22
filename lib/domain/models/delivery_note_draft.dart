// سند (إذن) التسليم للمندوبين — النماذج والحساب النقي (S6A.1).
//
// المرجع: `.agents/qa/schema_201_spec.md` القسم 2، و`company_requests_roadmap`
// هـ-9. **بلا أيّ اعتمادٍ على قاعدة البيانات أو الواجهة** — الدوالُّ هنا هي
// نفسُها التي يعيد الخادمُ حسابَها عند الاعتماد (S6C.1).
//
// ═══ القواعد (هـ-9) ═══
//  • **المطلوب** = كمية سطر الفاتورة − المرتجع المخصَّص للسطر.
//  • **المسلَّم سابقاً** = Σ المسلَّم في الأذون `approved` غير المحذوفة. المسودّاتُ
//    والملغاةُ لا تُحسب.
//  • **المتبقي** = max(0, المطلوب − المسلَّم سابقاً). وإن صار الفرقُ سالباً
//    (مرتجعٌ بعد تسليم) يُنبَّه ولا يُرفض شيءٌ بأثرٍ رجعيّ.
//  • **التحقق**: المسلَّمُ الآن ≥ 0 وعددٌ حقيقيّ وَ≤ المتبقي.
//  • **المرتجع يُحسب بالصنف وبالوحدة الأساسية** ويُوزَّع على أسطر الصنف نفسِه
//    بترتيب `sort_order` تصاعدياً ثمّ يُقسم على `quantity_in_base`.
//
// 🔴 **السند مستندُ شحنٍ بلا أثرٍ مخزنيٍّ ولا ماليّ**: لا شيءَ في هذا الملفّ
// ولا في واجهة المستودع المقابلة يمسّ المخزونَ أو الحركاتِ أو القيود.

/// حالةُ التجهيز — قائمةٌ ثابتة (`prep_status`).
enum DeliveryPrepStatus {
  preparing('preparing'),
  ready('ready'),
  delivered('delivered');

  const DeliveryPrepStatus(this.code);

  /// القيمةُ المخزَّنة في العمود.
  final String code;

  static DeliveryPrepStatus fromCode(String? code) =>
      DeliveryPrepStatus.values.firstWhere(
        (s) => s.code == code,
        orElse: () => DeliveryPrepStatus.preparing,
      );
}

/// حالةُ الإذن (`status`).
enum DeliveryNoteStatus {
  draft('draft'),
  approved('approved'),
  cancelled('cancelled');

  const DeliveryNoteStatus(this.code);
  final String code;

  static DeliveryNoteStatus fromCode(String? code) =>
      DeliveryNoteStatus.values.firstWhere(
        (s) => s.code == code,
        orElse: () => DeliveryNoteStatus.draft,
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
  });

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

/// سطرٌ مسلَّمٌ في إذنٍ **سابق** (اعتُمد أو لا).
class DeliveryPriorEntry {
  const DeliveryPriorEntry({
    required this.noteId,
    required this.noteNumber,
    required this.status,
    required this.invoiceItemId,
    required this.deliveredQty,
    this.deleted = false,
  });

  final int noteId;
  final String noteNumber;
  final DeliveryNoteStatus status;
  final int invoiceItemId;
  final double deliveredQty;

  /// حذفٌ منطقيٌّ (`deleted_at IS NOT NULL`).
  final bool deleted;

  /// هل يُحتسب في «المسلَّم سابقاً»؟ المعتمدُ غيرُ المحذوف وحدَه.
  bool get counts => status == DeliveryNoteStatus.approved && !deleted;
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

  /// فاتورةٌ ملغاة (`status` ملغى) — لا يُعتمد عليها إذن.
  final bool voided;

  /// فاتورةُ مرتجع (`sale_type='return'` أو `status='returned'`).
  final bool isReturn;
  final List<DeliveryInvoiceLineInfo> lines;

  /// المرتجعُ **بالوحدة الأساسية لكلّ صنف** (`productId` ← الكمية).
  final Map<int, double> returnedBaseByProduct;
  final List<DeliveryPriorEntry> priorEntries;

  /// الأذونُ السابقةُ المعتمدة (غيرُ الملغاة والمحذوفة) بمجموع ما سلّمته.
  List<({int noteId, String noteNumber, double total})> get approvedNotes {
    final totals = <int, double>{};
    final numbers = <int, String>{};
    for (final e in priorEntries) {
      if (!e.counts) continue;
      totals[e.noteId] = (totals[e.noteId] ?? 0) + e.deliveredQty;
      numbers[e.noteId] = e.noteNumber;
    }
    return [
      for (final id in totals.keys)
        (
          noteId: id,
          noteNumber: numbers[id]!,
          total: normalizeDeliveryQty(totals[id]!),
        ),
    ];
  }
}

// ═══════════════════════ الدوالُّ النقية ═══════════════════════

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

/// المسلَّم سابقاً لسطرٍ = Σ المسلَّم في الأذون المعتمدة غير المحذوفة.
/// [excludeNoteId] يستثني إذناً بعينه (إعادةُ حساب إذنٍ قيد الاعتماد).
double deliveryPreviouslyDelivered(
  int invoiceItemId,
  Iterable<DeliveryPriorEntry> entries, {
  int? excludeNoteId,
}) {
  var sum = 0.0;
  for (final e in entries) {
    if (e.invoiceItemId != invoiceItemId || !e.counts) continue;
    if (excludeNoteId != null && e.noteId == excludeNoteId) continue;
    sum += e.deliveredQty;
  }
  return normalizeDeliveryQty(sum);
}

/// المتبقي **الخام** = المطلوب − المسلَّم سابقاً — وقد يكون سالباً (مرتجعٌ
/// بعد تسليم) فيُنبَّه عليه.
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

/// خطأُ حقل «المسلَّم الآن».
enum DeliveredError { notANumber, negative, exceedsRemaining }

/// يتحقّق من «المسلَّم الآن»: `null` ⇒ صالح. القيمةُ `NaN` تعني نصّاً غيرَ مقروء.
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

  /// المطلوب (لقطةٌ للعرض؛ الحقيقةُ تُعاد عند الاعتماد على الخادم).
  final double orderedQty;
  final double previouslyDelivered;

  /// المسلَّم الآن بوحدة السطر (`NaN` = نصٌّ غيرُ مقروء).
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

/// يبني أسطرَ الإذن من فاتورةٍ مرجعيّة: المطلوب والمسلَّم سابقاً محسوبان،
/// والمسلَّم الآن صفر.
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

/// أسبابُ منع الحفظ/الاعتماد.
enum DeliveryDraftIssue {
  noInvoice,
  invoiceVoided,
  invoiceIsReturn,
  invalidQuantity,
  noPositiveLine,
}

/// مسودّةُ الإذن — الحالةُ الكاملة التي تُسلَّم للمستودع.
class DeliveryNoteDraft {
  const DeliveryNoteDraft({
    this.invoice,
    this.lines = const [],
    this.repEmployeeId,
    this.deliveryDate,
    this.deliveryAddress = '',
    this.notes = '',
    this.prepStatus = DeliveryPrepStatus.preparing,
  });

  /// الفاتورةُ المرجعية — `null` ⇒ لم تُختَر بعد.
  final DeliveryInvoiceInfo? invoice;
  final List<DeliveryNoteLine> lines;
  final int? repEmployeeId;
  final DateTime? deliveryDate;

  /// عنوانُ التسليم — نصٌّ حرٌّ متعدّد الأسطر، يُحفَظ في العمود المستقلّ
  /// `delivery_notes.delivery_address` (قرارُ المالك 2026-11-22: لا دمجَ في الملاحظات).
  final String deliveryAddress;
  final String notes;
  final DeliveryPrepStatus prepStatus;

  int? get invoiceId => invoice?.invoiceId;

  /// مجموعُ ما سيُسلَّم الآن (للأسطر الصالحة).
  double get totalDeliveredNow {
    var s = 0.0;
    for (final l in lines) {
      if (l.error == null) s += l.deliveredNow;
    }
    return normalizeDeliveryQty(s);
  }

  /// الأسطرُ التي فيها تنبيه «مرتجعٌ بعد تسليم» (المتبقي الخام سالب).
  List<DeliveryNoteLine> get overDeliveredLines => [
    for (final l in lines)
      if (l.tone == DeliveryRemainingTone.over) l,
  ];

  /// مسلَّمٌ غيرُ صالحٍ في أيّ سطر (يتجاوز المتبقي أو سالبٌ أو غيرُ رقم).
  bool get hasInvalidQuantity => lines.any((l) => l.error != null);

  /// أسبابُ منع **الحفظ** (مسودّةً كان أو اعتماداً): الفاتورةُ شرطٌ إلزاميّ
  /// والكمّيّاتُ المخالفةُ تُمنع في الحالتين.
  List<DeliveryDraftIssue> saveIssues() {
    final inv = invoice;
    if (inv == null) return const [DeliveryDraftIssue.noInvoice];
    return [
      if (inv.voided) DeliveryDraftIssue.invoiceVoided,
      if (inv.isReturn) DeliveryDraftIssue.invoiceIsReturn,
      if (hasInvalidQuantity) DeliveryDraftIssue.invalidQuantity,
    ];
  }

  /// أسبابُ منع **الاعتماد**: ما سبق + سطرٌ موجبٌ واحدٌ على الأقلّ.
  List<DeliveryDraftIssue> approveIssues() => [
    ...saveIssues(),
    if (invoice != null &&
        !lines.any((l) => l.hasPositiveDelivery) &&
        !saveIssues().contains(DeliveryDraftIssue.invalidQuantity))
      DeliveryDraftIssue.noPositiveLine,
  ];

  bool get canSaveDraft => saveIssues().isEmpty;
  bool get canApprove => approveIssues().isEmpty;

  /// «تسليم كل المتبقي»: يضع المتبقي في كلّ سطر.
  DeliveryNoteDraft deliverAllRemaining() => copyWith(
    lines: [for (final l in lines) l.copyWith(deliveredNow: l.remaining)],
  );

  /// يصفّر المسلَّم في كلّ الأسطر.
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
    DeliveryPrepStatus? prepStatus,
  }) => DeliveryNoteDraft(
    invoice: clearInvoice ? null : (invoice ?? this.invoice),
    lines: lines ?? this.lines,
    repEmployeeId: clearRep ? null : (repEmployeeId ?? this.repEmployeeId),
    deliveryDate: deliveryDate ?? this.deliveryDate,
    deliveryAddress: deliveryAddress ?? this.deliveryAddress,
    notes: notes ?? this.notes,
    prepStatus: prepStatus ?? this.prepStatus,
  );

  /// مسودّةٌ جديدةٌ على فاتورةٍ مختارة: العميلُ والأصنافُ من الفاتورة،
  /// والمندوبُ من ختمها، والمسلَّمُ الآن صفر.
  factory DeliveryNoteDraft.forInvoice(
    DeliveryInvoiceInfo invoice, {
    DateTime? deliveryDate,
    DeliveryPrepStatus prepStatus = DeliveryPrepStatus.preparing,
  }) => DeliveryNoteDraft(
    invoice: invoice,
    lines: buildDeliveryLines(invoice),
    repEmployeeId: invoice.repEmployeeId,
    deliveryDate: deliveryDate,
    prepStatus: prepStatus,
  );
}
