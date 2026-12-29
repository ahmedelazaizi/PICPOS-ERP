// سطورُ سلّة الطاولة كما تُعرَض: ما وصل المطبخَ منفصلٌ عمّا لم يُرسَل.
//
// عرضٌ وحدَه: السلّةُ تبقى سطراً واحداً لكلّ تكوين، والفصلُ يُشتقّ من تذاكر
// المطبخ (`TableKitchenDispatch.sentLinesOf`) فلا يتغيّر حسابٌ ولا ضريبة.
import '../../core/utils/number_utils.dart';
import '../entities/cart_item_entity.dart';
import '../entities/cart_meals.dart';
import 'line_config.dart';

/// أين وصل السطرُ في المطبخ. القيمُ من `work_orders.status` نفسِها.
enum KitchenLineState { fresh, sent, preparing, ready, served }

const double _eps = 1e-9;

/// نصيبُ كلِّ سطرٍ من الكمّيّة المُرسَلة لتكوينه، بترتيب السطور.
List<double> allocateSent(
  Iterable<({KitchenLineKey key, double quantity})> lines,
  Map<KitchenLineKey, double> sent,
) {
  final left = {...sent};
  return [
    for (final line in lines)
      () {
        final available = left[line.key] ?? 0;
        final share = available < line.quantity ? available : line.quantity;
        left[line.key] = available - share;
        return share <= _eps ? 0.0 : share;
      }(),
  ];
}

enum OrderRowKind {
  /// وصل المطبخَ: لا يُعدَّل إلا بإجراءٍ مصرّح به.
  sent,

  /// لم يُرسَل بعد: يُعدَّل ويُحذف مباشرة.
  fresh,

  /// أُرسل ثم أُنقص أو حُذف، وتذكرةُ إلغائه لم تُرسَل بعد.
  cancelled,
}

class OrderCartRow {
  const OrderCartRow({
    required this.kind,
    required this.productId,
    required this.name,
    required this.quantity,
    required this.total,
    this.cartIndex,
    this.sentPart = 0,
    this.state = KitchenLineState.fresh,
    this.byWeight = false,
    this.note,
  });

  final OrderRowKind kind;
  final int productId;
  final String name;

  /// كمّيّةُ هذا السطر المعروض، لا كمّيّةُ سطر السلّة كلِّه.
  final double quantity;
  final double total;

  /// موضعُه في السلّة؛ و`null` لصنفٍ لم يبقَ فيها.
  final int? cartIndex;

  /// المُرسَلُ من سطر السلّة نفسِه: ما لا ينزل عنه حذفُ الجديد.
  final double sentPart;
  final KitchenLineState state;
  final bool byWeight;
  final String? note;
}

/// المُرسَلُ أوّلاً، ثم الجديد، ثم ما ينتظر تذكرةَ إلغاء.
List<OrderCartRow> orderCartRows({
  required List<CartItemEntity> items,
  required Map<KitchenLineKey, double> sent,
  Map<KitchenLineKey, KitchenLineState> states = const {},
  Map<int, String> names = const {},
}) {
  final keys = [
    for (final i in items)
      kitchenLineKey(
          i.productId, i.note, unitTag(i.selectedUnitName, i.quantityInBase)),
  ];
  // مكوّناتُ الوجبة ضمن سطرها: لا سطرَ لها ولا كمّيّةَ في المطبخ.
  double quantityOf(CartItemEntity i) => i.comboPortion ? 0 : i.quantity;
  final shares = allocateSent([
    for (final (n, i) in items.indexed) (key: keys[n], quantity: quantityOf(i)),
  ], sent);
  final sentRows = <OrderCartRow>[];
  final freshRows = <OrderCartRow>[];
  final wanted = sumLines(
      [for (final (n, i) in items.indexed) (keys[n], quantityOf(i))]);
  for (final (index, item) in items.indexed) {
    if (item.comboPortion) continue;
    final net = item.shownNet;
    final share = shares[index];
    final rest = item.quantity - share;
    final sentTotal = rest <= _eps || share == 0
        ? (share == 0 ? 0.0 : net)
        : NumberUtils.roundCurrency(net * share / item.quantity);
    OrderCartRow row(OrderRowKind kind, double quantity, double total) =>
        OrderCartRow(
          kind: kind,
          productId: item.productId,
          name: lineTitle(
              item.productName, item.selectedUnitName, item.quantityInBase),
          quantity: quantity,
          total: total,
          cartIndex: index,
          sentPart: share,
          state: kind == OrderRowKind.fresh
              ? KitchenLineState.fresh
              : states[keys[index]] ?? KitchenLineState.sent,
          byWeight: item.isSoldByWeight,
          note: item.note,
        );
    if (share > 0) sentRows.add(row(OrderRowKind.sent, share, sentTotal));
    if (rest > _eps) {
      freshRows.add(row(OrderRowKind.fresh, rest,
          NumberUtils.roundCurrency(net - sentTotal)));
    }
  }
  return [
    ...sentRows,
    ...freshRows,
    for (final e in sent.entries)
      if (e.value - (wanted[e.key] ?? 0) > _eps)
        OrderCartRow(
          kind: OrderRowKind.cancelled,
          productId: e.key.productId,
          name: names[e.key.productId] ?? '',
          quantity: e.value - (wanted[e.key] ?? 0),
          total: 0,
          note: kitchenText(e.key).isEmpty ? null : kitchenText(e.key),
        ),
  ];
}
