import '../data/database/daos/tables_checked_ext.dart';
import '../data/database/database.dart';
import '../data/repositories/line_config_loader.dart';
import '../domain/entities/selected_modifier.dart';
import '../domain/models/line_config.dart';
import '../domain/models/line_extras.dart';
import 'table_line_settlement.dart';

/// بادئةُ `WorkOrders.orderNumber` التي تميّز **تذكرةَ إلغاءٍ** عن تذكرة
/// تحضير (الملاحظاتُ نصٌّ يقرؤه الطبّاخ فلا تصلح علامةً).
///
/// لا عمودَ `sent_to_kitchen` على بنود الطلب (تغييرُ مخطَّط القاعدة ممنوعٌ في
/// هذا الإصدار) — فما أُرسل إلى المطبخ يُشتقّ من تذاكر المطبخ نفسِها:
/// مجموعُ كمّيّات تذاكر التحضير لكلّ سطرٍ ناقصاً مجموعَ تذاكر الإلغاء. وهي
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
    this.extras = LineExtras.plain,
    this.modifiers = const [],
  });

  final int productId;
  final String productName;
  final double quantity;
  final double unitPrice;
  final double taxRate;

  /// إضافاتُ السطر وملاحظتُه نصّاً مركّباً: جزءٌ من هويّته لا زينةٌ عليه.
  final String? note;

  /// وحدتُه وتكوينُه ومصدرُ سعره.
  final LineExtras extras;

  /// إضافاتُ سطر السلّة، قبل أن تصير تكويناً في [extras].
  final List<SelectedModifier> modifiers;

  OrderLineKey get orderKey =>
      orderLineKey(productId, unitPrice, note, extras.unit);
  KitchenLineKey get kitchenKey =>
      kitchenLineKey(productId, note, extras.unit);

  KitchenCartLine withExtras(LineExtras extras) => KitchenCartLine(
        productId: productId,
        productName: productName,
        quantity: quantity,
        unitPrice: unitPrice,
        taxRate: taxRate,
        note: note,
        extras: extras,
      );
}

/// ما يجب أن يصل المطبخَ لسطرٍ واحد.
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

  /// سطورٌ جديدةٌ أو زياداتٌ تُطبع.
  final List<KitchenDelta> toSend;

  /// سطورٌ نقصت أو حُذفت بعد إرسالها — تُطبع تذكرةَ إلغاء.
  final List<KitchenDelta> toCancel;

  bool get isEmpty => toSend.isEmpty && toCancel.isEmpty;

  /// الحسابُ الخالص: المطلوبُ على السلّة مقابل المُرسَل، سطراً بسطر: كبيرٌ
  /// بجبنةٍ وعاديٌّ لا يُجمعان وإن كانا صنفاً واحداً.
  static KitchenPlan compute({
    required List<KitchenCartLine> cart,
    required Map<KitchenLineKey, double> sent,
  }) {
    const eps = 1e-9;
    final desired = sumLines([for (final l in cart) (l.kitchenKey, l.quantity)]);
    final names = <int, String>{};
    for (final l in cart) {
      names.putIfAbsent(l.productId, () => l.productName);
    }
    final known = {
      for (final e in sent.entries)
        if (e.value > eps) (e.key.productId, e.key.unit),
    };

    final send = <KitchenDelta>[];
    final cancel = <KitchenDelta>[];
    for (final key in {...desired.keys, ...sent.keys}) {
      final diff = (desired[key] ?? 0) - (sent[key] ?? 0);
      if (diff.abs() <= eps) continue;
      final text = kitchenText(key);
      (diff > 0 ? send : cancel).add(KitchenDelta(
        productId: key.productId,
        productName: names[key.productId] ?? '',
        quantity: diff.abs(),
        isIncrease: diff > 0 && known.contains((key.productId, key.unit)),
        note: text.isEmpty ? null : text,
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

  /// `productId → الكمّيّةُ المُرسَلةُ فعلاً إلى المطبخ`، بكلّ تكويناته.
  Future<Map<int, double>> sentQuantities(int orderId) async =>
      (await sentQuantitiesOf([orderId]))[orderId]!;

  /// [sentQuantities] لعدّة طلباتٍ بعددِ استعلاماتٍ لا يزيد بعددها.
  Future<Map<int, Map<int, double>>> sentQuantitiesOf(
          Iterable<int> orderIds) async =>
      {
        for (final e in (await sentLinesOf(orderIds)).entries)
          e.key: sumLines(
              [for (final l in e.value.entries) (l.key.productId, l.value)]),
      };

  /// `سطرٌ (الصنفُ ونصُّه) ← الكمّيّةُ المُرسَلةُ فعلاً`، لكلّ طلب.
  Future<Map<int, Map<KitchenLineKey, double>>> sentLinesOf(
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
      for (final id in families.keys) id: <KitchenLineKey, double>{},
    };
    for (final i in await (_db.select(_db.workOrderItems)
          ..where((i) => i.workOrderId.isIn(tickets.keys)))
        .get()) {
      final ticket = tickets[i.workOrderId]!;
      final quantity = _isCancelTicket(ticket) ? -i.quantity : i.quantity;
      final key = kitchenLineKey(i.productId, i.notes);
      for (final e in families.entries) {
        if (!e.value.contains(ticket.tableOrderId)) continue;
        sent[e.key]!.update(key, (q) => q + quantity, ifAbsent: () => quantity);
      }
    }
    final rows = <int, List<TableOrderItem>>{};
    for (final i in await (_db.select(_db.tableOrderItems)
          ..where((i) => i.tableOrderId.isIn(sent.keys)))
        .get()) {
      (rows[i.tableOrderId] ??= []).add(i);
    }
    return {
      for (final e in sent.entries)
        e.key: _fromOlderReleases(e.value, rows[e.key] ?? const []),
    };
  }

  /// الإصداراتُ السابقة لم تكتب نصَّ السطر على الطلب (`notes` فارغةُ المرجع)
  /// ولا على تذكرة الإلغاء. فيُنسَب ما أرسلته إلى سطره بالصنف وحدَه كما كانت
  /// تفعل، وإلا أُلغي طلبٌ مفتوحٌ ساعةَ الترقية وأُعيد إرسالُه.
  static Map<KitchenLineKey, double> _fromOlderReleases(
      Map<KitchenLineKey, double> sent, List<TableOrderItem> rows) {
    const eps = 1e-9;
    final out = {...sent};
    void move(KitchenLineKey from, KitchenLineKey to, double quantity) {
      out[from] = (out[from] ?? 0) - quantity;
      out[to] = (out[to] ?? 0) + quantity;
    }

    final texts = {
      for (final r in rows)
        kitchenLineKey(r.productId, r.notes, r.extras.unit),
    };
    final untold = {
      for (final r in rows)
        if (r.notes == null) r.productId,
    };
    for (final key in [...out.keys]) {
      if (key.note.isNotEmpty &&
          key.unit.isEmpty &&
          untold.contains(key.productId) &&
          !texts.contains(key)) {
        move(key, kitchenLineKey(key.productId), out[key]!);
      }
    }
    for (final key in [...out.keys]) {
      for (final other in [...out.keys]) {
        final short = -(out[key] ?? 0);
        if (short <= eps) break;
        final spare = out[other]!;
        if (other == key ||
            other.productId != key.productId ||
            other.unit != key.unit ||
            spare <= eps) {
          continue;
        }
        move(other, key, spare < short ? spare : short);
      }
    }
    return out..removeWhere((_, q) => q <= eps);
  }

  static bool _isCancelTicket(WorkOrder ticket) =>
      ticket.orderNumber.startsWith(kKitchenCancelPrefix);

  Future<KitchenPlan> plan(int orderId, List<KitchenCartLine> cart) async =>
      KitchenPlan.compute(
          cart: cart, sent: (await sentLinesOf([orderId]))[orderId]!);

  /// سطورُ الطلب كما حُفظت، بأسماء [named] حيث وُجدت.
  Future<List<KitchenCartLine>> savedLines(int orderId,
      {List<KitchenCartLine> named = const []}) async {
    final names = {for (final l in named) l.productId: l.productName};
    final rows = await _db.getTableOrderItems(orderId)
      ..sort((a, b) => a.id.compareTo(b.id));
    return [
      for (final r in rows)
        KitchenCartLine(
          productId: r.productId,
          productName: names[r.productId] ?? '',
          quantity: r.quantity,
          unitPrice: r.unitPrice,
          taxRate: r.taxRate,
          note: r.notes,
          extras: r.extras,
        ),
    ];
  }

  /// يجعل بنودَ الطلب مطابقةً للسلّة **بالفرق** لا بالجمع، سطراً بسطر: الصنفُ
  /// والسعرُ والنصّ. كان الفرقُ يُحسب بالصنف وحدَه ويُكتب بسعر أوّل سطر، فتُحفظ
  /// 2×4.000 + 1×2.500 بـ12.000 لا بـ10.500.
  ///
  /// [byConfiguration] `false` لسلّةِ جهازٍ من إصدارٍ سابقٍ لا يعرف نصوصَ السطور:
  /// يُطابَق بالصنف كما كان، فلا يتغيّر سعرُ سطرٍ قائمٍ ولا نصُّه.
  ///
  /// وما حُذف من السلّة يُحذف من الطلب. صنفٌ ليس في السلّة لأنه لم يُحمَّل
  /// (منتجٌ محذوف) يُترك — الحذفُ فقط لما أمكن تحميلُه.
  ///
  /// السطرُ الجديدُ يُسوّى قبل حفظه ([settleOrderLines])؛ [branchId] فرعُ البيع
  /// لقوائم الأسعار المقيّدة بفرع.
  Future<void> syncOrderToCart(int orderId, List<KitchenCartLine> cart,
          {bool byConfiguration = true, int? branchId}) =>
      _db.transaction(() async {
        final rows = await savedLines(orderId);
        final lines =
            await settleOrderLines(_db, cart, rows, branchId: branchId);
        if (byConfiguration) {
          await _syncLines(orderId, lines, rows);
        } else {
          await _syncProducts(orderId, lines, rows);
        }
      });

  Future<void> _syncLines(int orderId, List<KitchenCartLine> cart,
      List<KitchenCartLine> rows) async {
    const eps = 1e-9;
    final desired = sumLines([for (final l in cart) (l.orderKey, l.quantity)]);
    final current = sumLines([for (final r in rows) (r.orderKey, r.quantity)]);
    final gone = await _missingProducts({
      for (final k in current.keys)
        if (!desired.containsKey(k)) k.productId,
    });
    for (final e in current.entries) {
      if (gone.contains(e.key.productId)) continue;
      final extra = e.value - (desired[e.key] ?? 0);
      if (extra > eps) {
        await _db.reduceTableOrderProductQuantity(orderId, e.key.productId, extra,
            line: e.key);
      }
    }
    for (final e in desired.entries) {
      final missing = e.value - (current[e.key] ?? 0);
      if (missing <= eps) continue;
      await _add(orderId, cart.firstWhere((l) => l.orderKey == e.key), missing);
    }
  }

  Future<void> _syncProducts(int orderId, List<KitchenCartLine> cart,
      List<KitchenCartLine> rows) async {
    const eps = 1e-9;
    final desired = sumLines([for (final l in cart) (l.productId, l.quantity)]);
    final current = sumLines([for (final r in rows) (r.productId, r.quantity)]);
    final gone = await _missingProducts({
      for (final id in current.keys)
        if (!desired.containsKey(id)) id,
    });
    for (final id in {...desired.keys, ...current.keys}) {
      if (gone.contains(id)) continue;
      final diff = (desired[id] ?? 0) - (current[id] ?? 0);
      if (diff < -eps) {
        await _db.reduceTableOrderProductQuantity(orderId, id, -diff);
      } else if (diff > eps) {
        final lines = cart.where((l) => l.productId == id);
        // نصُّها للمطبخ، وقد لا يخصّ إلا بعضَ الكمّيّة: يُحفظ كما أُرسل.
        final texts = {
          for (final l in lines)
            if (l.note?.trim().isNotEmpty ?? false) l.note!.trim(),
        };
        await _add(orderId, lines.first, diff, note: texts.join(' | '));
      }
    }
  }

  Future<void> _add(int orderId, KitchenCartLine line, double quantity,
          {String? note}) =>
      _db.addTableOrderLine(
        orderId: orderId,
        productId: line.productId,
        quantity: quantity,
        unitPrice: line.unitPrice,
        taxRate: line.taxRate,
        note: note ?? line.note,
        extras: line.extras,
      );

  Future<Set<int>> _missingProducts(Set<int> ids) async {
    if (ids.isEmpty) return const {};
    final id = _db.products.id;
    final found = await (_db.selectOnly(_db.products)
          ..addColumns([id])
          ..where(id.isIn(ids)))
        .map((r) => r.read(id)!)
        .get();
    return ids.difference(found.toSet());
  }
}
