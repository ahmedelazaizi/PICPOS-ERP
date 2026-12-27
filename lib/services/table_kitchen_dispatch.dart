import '../data/database/daos/tables_checked_ext.dart';
import '../data/database/database.dart';

/// بادئةُ `WorkOrders.orderNumber` التي تميّز **تذكرةَ إلغاءٍ** عن تذكرة
/// تحضير (الملاحظاتُ نصٌّ يقرؤه الطبّاخ فلا تصلح علامةً).
///
/// لا عمودَ `sent_to_kitchen` على بنود الطلب (تغييرُ مخطَّط القاعدة ممنوعٌ في
/// هذا الإصدار) — فما أُرسل إلى المطبخ يُشتقّ من تذاكر المطبخ نفسِها:
/// مجموعُ كمّيّات تذاكر التحضير لكلّ صنفٍ ناقصاً مجموعَ تذاكر الإلغاء. وهي
/// الحقيقةُ الوحيدةُ لما وصل المطبخَ فعلاً، فلا تنحرف عنها علامةٌ ثانية.
const String kKitchenCancelPrefix = 'XL';

/// سطرٌ من سلّة الطاولة كما هو على الشاشة.
class KitchenCartLine {
  const KitchenCartLine({
    required this.productId,
    required this.productName,
    required this.quantity,
    required this.unitPrice,
    this.taxRate = 0,
    this.note,
  });

  final int productId;
  final String productName;
  final double quantity;
  final double unitPrice;
  final double taxRate;
  final String? note;
}

/// ما يجب أن يصل المطبخَ لصنفٍ واحد.
class KitchenDelta {
  const KitchenDelta({
    required this.productId,
    required this.productName,
    required this.quantity,
    required this.isIncrease,
    this.note,
  });

  final int productId;
  final String productName;

  /// كمّيّةُ **الفرق** فقط، لا كمّيّةُ البند الكاملة.
  final double quantity;

  /// `true` إن كان الصنفُ قد أُرسل قبلاً وهذه زيادةٌ عليه («زيادة»).
  final bool isIncrease;
  final String? note;
}

class KitchenPlan {
  const KitchenPlan({required this.toSend, required this.toCancel});

  /// أصنافٌ جديدةٌ أو زياداتٌ تُطبع.
  final List<KitchenDelta> toSend;

  /// أصنافٌ نقصت أو حُذفت بعد إرسالها — تُطبع تذكرةَ إلغاء.
  final List<KitchenDelta> toCancel;

  bool get isEmpty => toSend.isEmpty && toCancel.isEmpty;

  /// الحسابُ الخالص: المطلوبُ على السلّة مقابل المُرسَل.
  static KitchenPlan compute({
    required List<KitchenCartLine> cart,
    required Map<int, double> sent,
  }) {
    const eps = 1e-9;
    final desired = <int, double>{};
    final names = <int, String>{};
    final notes = <int, List<String>>{};
    for (final l in cart) {
      desired[l.productId] = (desired[l.productId] ?? 0) + l.quantity;
      names.putIfAbsent(l.productId, () => l.productName);
      final n = l.note?.trim();
      if (n != null && n.isNotEmpty) {
        (notes[l.productId] ??= []).add(n);
      }
    }

    final send = <KitchenDelta>[];
    final cancel = <KitchenDelta>[];
    for (final e in desired.entries) {
      final already = sent[e.key] ?? 0;
      final diff = e.value - already;
      if (diff > eps) {
        send.add(KitchenDelta(
          productId: e.key,
          productName: names[e.key]!,
          quantity: diff,
          isIncrease: already > eps,
          note: notes[e.key]?.toSet().join(' | '),
        ));
      } else if (diff < -eps) {
        cancel.add(KitchenDelta(
          productId: e.key,
          productName: names[e.key]!,
          quantity: -diff,
          isIncrease: false,
        ));
      }
    }
    // صنفٌ أُرسل ثم اختفى من السلّة كلِّها.
    for (final e in sent.entries) {
      if (desired.containsKey(e.key) || e.value <= eps) continue;
      cancel.add(KitchenDelta(
        productId: e.key,
        productName: '',
        quantity: e.value,
        isIncrease: false,
      ));
    }
    return KitchenPlan(toSend: send, toCancel: cancel);
  }
}

/// يحسب ما لم يُرسَل إلى المطبخ بعدُ لطلب طاولة، ويُوفّق الطلبَ مع السلّة.
///
/// بلاغُ المالك (٣ و٤): كلُّ «إرسال» كان يطبع **كلَّ** بنود الطلب لأن السلّةَ
/// تُحمَّل من الطلب كاملاً ثم تُرسَل كلُّها، وكانت زرُّ «إضافة أصناف» في نافذة
/// الطلب يطبع الطلبَ كلَّه قبل أن يُضاف شيء. وبعد الدمج تتراكم بنودُ الطاولتين
/// فتُعاد طباعتُها معاً.
class TableKitchenDispatch {
  TableKitchenDispatch(this._db);

  final AppDatabase _db;

  /// كلُّ طلبٍ ومعه ما دُمج فيه (مباشرةً أو بالتسلسل): تذاكرُ الطاولة
  /// المصدر تبقى مربوطةً بطلبها المغلق، وهي مما أُرسل لهذا الحساب.
  Future<Map<int, Set<int>>> familiesOf(Iterable<int> orderIds) async {
    final families = {
      for (final id in orderIds) id: <int>{id},
    };
    var frontier = families.keys.toSet();
    while (frontier.isNotEmpty) {
      final merged = await (_db.select(_db.tableOrders)
            ..where((o) => o.mergedToId.isIn(frontier.toList())))
          .get();
      frontier = {
        for (final o in merged)
          for (final family in families.values)
            if (family.contains(o.mergedToId) && family.add(o.id)) o.id,
      };
    }
    return families;
  }

  /// `productId → الكمّيّةُ المُرسَلةُ فعلاً إلى المطبخ`.
  Future<Map<int, double>> sentQuantities(int orderId) async =>
      (await sentQuantitiesOf([orderId]))[orderId]!;

  /// [sentQuantities] لعدّة طلباتٍ بعددِ استعلاماتٍ لا يزيد بعددها.
  Future<Map<int, Map<int, double>>> sentQuantitiesOf(
      Iterable<int> orderIds) async {
    final families = await familiesOf(orderIds);
    final tickets = {
      for (final w in await (_db.select(_db.workOrders)
            ..where((w) => w.tableOrderId
                .isIn({for (final f in families.values) ...f})))
          .get())
        // تذكرةٌ ألغاها المطبخُ نفسُه لم تُحضَّر — لا تُحسب مُرسَلة.
        if (_isCancelTicket(w) || w.status != 'cancelled') w.id: w,
    };
    final sent = {
      for (final id in families.keys) id: <int, double>{},
    };
    for (final i in await (_db.select(_db.workOrderItems)
          ..where((i) => i.workOrderId.isIn(tickets.keys)))
        .get()) {
      final ticket = tickets[i.workOrderId]!;
      final quantity = _isCancelTicket(ticket) ? -i.quantity : i.quantity;
      for (final e in families.entries) {
        if (!e.value.contains(ticket.tableOrderId)) continue;
        sent[e.key]!.update(i.productId, (q) => q + quantity,
            ifAbsent: () => quantity);
      }
    }
    for (final quantities in sent.values) {
      quantities.removeWhere((_, q) => q <= 1e-9);
    }
    return sent;
  }

  static bool _isCancelTicket(WorkOrder ticket) =>
      ticket.orderNumber.startsWith(kKitchenCancelPrefix);

  Future<KitchenPlan> plan(int orderId, List<KitchenCartLine> cart) async =>
      KitchenPlan.compute(cart: cart, sent: await sentQuantities(orderId));

  /// يجعل بنودَ الطلب مطابقةً للسلّة **بالفرق** لا بالجمع.
  ///
  /// كان الحفظُ يستدعي `addOrUpdateTableOrderItem` بكمّيّة السلّة الكاملة، وهي
  /// تُضيف إلى الكمّيّة القائمة — فيتضاعف كلُّ بندٍ قديمٍ عند كلِّ إرسال،
  /// وكان الدمجُ يُظهر ذلك أوّلاً لأن السلّةَ تحمل بنودَ الطاولتين.
  ///
  /// وما حُذف من السلّة يُحذف من الطلب. صنفٌ ليس في السلّة لأنه لم يُحمَّل
  /// (منتجٌ محذوف) يُترك — الحذفُ فقط لما أمكن تحميلُه.
  Future<void> syncOrderToCart(int orderId, List<KitchenCartLine> cart) async {
    const eps = 1e-9;
    final desired = <int, double>{};
    final first = <int, KitchenCartLine>{};
    for (final l in cart) {
      desired[l.productId] = (desired[l.productId] ?? 0) + l.quantity;
      first.putIfAbsent(l.productId, () => l);
    }
    await _db.transaction(() async {
      final rows = await _db.getTableOrderItems(orderId);
      final current = <int, double>{};
      for (final r in rows) {
        current[r.productId] = (current[r.productId] ?? 0) + r.quantity;
      }
      for (final e in desired.entries) {
        final diff = e.value - (current[e.key] ?? 0);
        if (diff > eps) {
          final l = first[e.key]!;
          await _db.addOrUpdateTableOrderItem(
            orderId: orderId,
            productId: e.key,
            quantity: diff,
            unitPrice: l.unitPrice,
            taxRate: l.taxRate,
          );
        } else if (diff < -eps) {
          await _db.reduceTableOrderProductQuantity(orderId, e.key, -diff);
        }
      }
      for (final productId in current.keys) {
        if (desired.containsKey(productId)) continue;
        final exists = await (_db.select(_db.products)
              ..where((p) => p.id.equals(productId)))
            .getSingleOrNull();
        if (exists != null) {
          await _db.removeTableOrderItem(orderId, productId);
        }
      }
    });
  }
}
