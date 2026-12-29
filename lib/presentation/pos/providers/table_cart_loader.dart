// طلبُ الطاولة ← السلّة وعكسُه: دالّةٌ واحدةٌ لفتح الشاشة وللتحصيل وللتقسيمين.
//
// الأسعارُ من الطلب، والإضافاتُ من تكوين السطر (`config_json`) بأسعارها ساعةَ
// الطلب. وسطرٌ كتبه إصدارٌ سابقٌ بلا تكوينٍ تُستعاد إضافاتُه من نصّه بمطابقته مع
// مجموعات الصنف وبأسعار القاعدة؛ ونصٌّ لا يطابق شيئاً يبقى كما هو بلا إضافات،
// فتحكم بوّابةُ `pos_price_edit` كما كانت.
//
// ignore_for_file: invalid_use_of_protected_member
// ignore_for_file: invalid_use_of_visible_for_testing_member
import '../../../data/providers/providers.dart';
import '../../../data/repositories/combo_cart_lines.dart';
import '../../../data/repositories/line_config_loader.dart';
import '../../../domain/entities/cart_item_entity.dart';
import '../../../domain/entities/cart_meals.dart';
import '../../../domain/entities/product_entity.dart';
import '../../../domain/models/line_extras.dart';
import '../../../domain/pricing/combo_allocation.dart';
import '../../../domain/models/table_charge_check.dart' show tableMoneyUnits;
import '../../../services/table_bill_split_service.dart';
import '../../../services/table_kitchen_dispatch.dart' show KitchenCartLine;
import '../services/pos_item_entry.dart';
import 'cart_controller.dart';

/// نصُّ سطرٍ كما يُحفَظ على الطلب. اسمُ العرض لا يُحفَظ إلا على السطر المجاني:
/// به تعيد جولةُ العروض حسابَه بدل أن تضيف مجانيّاً ثانياً.
String? tableLineNote(CartItemEntity i) => isOfferLine(i) && i.effectivePrice > 0
    ? composeCartItemNote(i.modifiers, i.itemNote)
    : i.note;

/// سطورُ السلّة كما تُحفظ على الطلب وتُرسَل للمطبخ. الوجبةُ سطرٌ واحدٌ بسعرها
/// واختياراتها في التكوين؛ مكوّناتُها تُفكّ عند الفاتورة.
List<KitchenCartLine> tableOrderLines(List<CartItemEntity> items) => [
      for (final i in items)
        if (!i.comboPortion)
          KitchenCartLine(
          productId: i.productId,
          productName: i.productName,
          quantity: i.quantity,
          unitPrice: i.combo?.price ?? i.effectivePrice,
          // نسبةُ الصنف تُثبَّت على البند ساعةَ الطلب — هي التي تجعل
          // حسابَ الطاولة يطابق حسابَ السلّة عند التحصيل.
          taxRate: i.taxRate,
          note: tableLineNote(i),
          extras: LineExtras(
            unitName: i.selectedUnitName,
            quantityInBase: i.quantityInBase,
            offerId: i.offerId,
            priceListId: i.priceListId,
            config: i.combo == null
                ? null
                : LineConfig(
                        combo: [for (final p in i.combo!.portions) p.toJson()])
                    .encode(),
          ),
          modifiers: i.modifiers,
        ),
    ];

/// يكتب [note] على ما لم يُرسَل من السطر [index]. [sentPart] منه وصل المطبخَ بلا
/// هذه الملاحظة، فينفصل في سطره: وإلا أُلغي ما يُحضَّر وأُعيد إرسالُه.
void noteUnsentPart(
    CartController cart, int index, double sentPart, String? note) {
  final items = cart.state.items;
  final item = items[index];
  if (sentPart <= 1e-9 || item.quantity - sentPart <= 1e-9) {
    return cart.updateItemNote(index, note);
  }
  final span = mealSpan(items, index);
  final line = items.sublist(span.start, span.end);
  cart.state = cart.state.copyWith(items: [
    ...items.take(span.start),
    for (final i in line) i.copyWith(quantity: sentPart),
    for (final i in line) i.copyWith(quantity: item.quantity - sentPart),
    ...items.skip(span.end),
  ]);
  cart.updateItemNote(span.end, note);
}

typedef RestoredLineConfig = ({
  List<SelectedModifier> modifiers,
  String? itemNote,
});

/// يعيد [note] المركّبَ إلى إضافاته وملاحظته. لا يُقبَل إلا إن أعاد التركيبُ
/// النصَّ نفسَه حرفاً بحرف؛ وإلا فالنصُّ كلُّه ملاحظةٌ لا تضيع عند تعديلها.
RestoredLineConfig restoreLineConfig(
    String note, List<ModifierGroupWithItems> groups) {
  final (head, itemNote) = _splitNote(note);

  final left = [for (final g in groups) ...modifiersOf(g)];
  final modifiers = <SelectedModifier>[];
  for (final part in head.isEmpty ? const <String>[] : head.split(' | ')) {
    final match =
        left.indexWhere((m) => composeCartItemNote([m], null) == part);
    if (match < 0) return (modifiers: const [], itemNote: note);
    modifiers.add(left.removeAt(match));
  }
  return composeCartItemNote(modifiers, itemNote) == note
      ? (modifiers: modifiers, itemNote: itemNote)
      : (modifiers: const [], itemNote: note);
}

/// نصُّ الإضافات وملاحظةُ الكاشير من [note] المركّب.
(String, String?) _splitNote(String note) {
  final at = note.startsWith(kCartItemNotePrefix)
      ? 0
      : note.indexOf(' | $kCartItemNotePrefix');
  if (at < 0) return (note, null);
  return (
    note.substring(0, at),
    note.substring(
        note.indexOf(kCartItemNotePrefix, at) + kCartItemNotePrefix.length),
  );
}

/// سطرُ سلّةٍ لكلّ صفٍّ من [rows] — ضمُّ صفّين يغيّر تقريبَ الضريبة عمّا على
/// الطلب. [quantities] (معرّفُ الصفّ ← كمّيّتُه) يقصرها على حصّةِ تقسيم.
Future<List<CartItemEntity>> tableCartItems(
  PosRead read,
  List<TableOrderItem> rows, {
  Map<int, double>? quantities,
}) async {
  final repo = read(productRepositoryProvider);
  final products = <int, ProductEntity?>{};
  final groups = <int, List<ModifierGroupWithItems>>{};
  final units = <int, List<ProductUnit>>{};
  final out = <CartItemEntity>[];
  for (final row in [...rows]..sort((a, b) => a.id.compareTo(b.id))) {
    if (quantities != null && !quantities.containsKey(row.id)) continue;
    final id = row.productId;
    if (!products.containsKey(id)) products[id] = await repo.getProductById(id);
    final product = products[id];
    if (product == null) continue;

    final note = row.notes?.trim() ?? '';
    final stored = LineConfig.parse(row.configJson);
    // مكوّناتُ الوجبة في النصّ من تكوينها، لا ملاحظةٌ كتبها الكاشير.
    final ownNote = stored == null || stored.combo.isEmpty
        ? note
        : noteWithoutMealParts(note) ?? '';
    final chosen = stored == null || stored.addOns.isEmpty
        ? null
        : await read(databaseProvider).modifiersOfConfig(stored);
    final config = chosen != null
        ? (modifiers: chosen, itemNote: _splitNote(note).$2)
        : ownNote.isEmpty || isOfferLineNote(ownNote)
            ? null
            : restoreLineConfig(
                ownNote, groups[id] ??= await repo.getProductModifiers(id));

    // الوحدةُ بالاسم والمعامل كما طُلبت، ولو حُذفت من البطاقة بعده.
    final unit = row.unitName == null && row.quantityInBase == 1
        ? null
        : (units[id] ??= await repo.getProductUnits(id))
            .where((u) =>
                u.unitName == row.unitName &&
                u.quantityInBase == row.quantityInBase)
            .firstOrNull;
    final listed = (unit != null && unit.salePrice > 0
            ? unit.salePrice
            : product.salePrice) +
        (config?.modifiers ?? const [])
            .fold<double>(0, (sum, m) => sum + m.extraPrice);
    final gift = row.offerId != null && row.unitPrice == 0;
    final line = CartItemEntity(
      productId: product.id,
      categoryId: product.categoryId,
      productName: product.name,
      productCode: product.code,
      barcode: product.barcode,
      unitPrice: product.salePrice,
      quantity: quantities?[row.id] ?? row.quantity,
      customPrice: row.unitPrice,
      // نسبةُ البند من الطلب لا من بطاقة المنتج: لقطةٌ أُخذت ساعةَ الطلب، فلا
      // يُعاد تسعيرُ ما طُلب لو غُيّرت البطاقةُ بعده. وصفرٌ يقع على نسبة الطلب.
      taxRate: product.taxExempt ? 0 : row.taxRate,
      // B3: «معفى» is the product's flag, not an order snapshot.
      taxExempt: product.taxExempt,
      isSoldByWeight: product.isSoldByWeight,
      modifiers: config?.modifiers ?? const [],
      itemNote: config?.itemNote,
      note: note.isEmpty ? null : note,
      selectedUnitId: unit?.id,
      selectedUnitName: row.unitName,
      quantityInBase: row.quantityInBase,
      offerId: row.offerId,
      offerGift: gift,
      priceListId: row.priceListId,
      // الحبّةُ بسعرٍ غير سعرها تعرفها جولةُ العروض وحدَها.
      priceFixed: !gift &&
          (row.offerId != null ||
              row.priceListId != null ||
              ((unit != null || row.quantityInBase != 1) &&
                  (listed - row.unitPrice).abs() > 0.0005)),
    );
    final choices = comboChoicesOf(stored?.combo ?? const []);
    if (choices.isEmpty) {
      out.add(line);
    } else {
      out.addAll(
          await read(databaseProvider).comboCartLines(line, choices));
    }
  }
  return out;
}

/// عميلُ الطلب على السلّة، فتحمله الفاتورة: المسجَّلُ بقائمة أسعاره لما يُضاف بعده،
/// والنصّيُّ اسماً يُطبع بلا ذمّة. سطورُ الطلب لا يُعاد تسعيرُها. وطلبٌ بلا عميلٍ لا
/// يمسّ ما على السلّة.
Future<void> applyTableCustomer(PosRead read, TableOrder? order) async {
  final id = order?.customerId;
  final cart = read(cartControllerProvider.notifier);
  if (id != null) {
    final party = await read(partiesRepositoryProvider).getPartyById(id);
    if (party == null) return;
    cart.setCustomer(party.id, party.name);
    cart.state =
        read(cartControllerProvider).copyWith(priceLevel: party.priceLevel);
  } else if (order?.customerName case final name?) {
    cart
      ..setCustomer(null, null)
      ..setAdhocCustomer(name: name);
  }
}

/// يملأ السلّةَ لتحصيل الطلب أو حصّةٍ منه، على صورة الطلب: ضريبتُه ونسبتُه
/// ونِسَبُ بنوده وخصمُه وعميلُه. المحرّكان (السلّةُ و`TableOrderTotals`) يحسبان بقاعدةٍ
/// واحدة، فلا يتطابقان إلا إن تطابقت مدخلاتُهما.
Future<void> fillCartFromTableOrder(
  PosRead read, {
  required TableOrder? order,
  required List<TableOrderItem> rows,
  Map<int, double>? quantities,
}) async {
  final items = await tableCartItems(read, rows, quantities: quantities);
  final cart = read(cartControllerProvider.notifier)..clearCart();
  await cart.refreshPricesIncludeTax();
  cart.useOrderTax(
      enabled: order?.taxEnabled ?? false,
      rate: order?.taxRate ?? read(cartControllerProvider).taxRate);
  cart.state = read(cartControllerProvider).copyWith(items: items);
  await applyTableCustomer(read, order);

  // «المبلغُ المقطوع» يُعبَّر عنه نسبةً لأن السلّة لا تعرف إلا النسبة؛ وفحصُ ما
  // قبل الترحيل يبقى الفيصلَ إن بقي فرقُ كسرٍ.
  if (order == null || order.discountValue <= 0) return;
  final gross =
      rows.fold<double>(0, (sum, i) => sum + i.quantity * i.unitPrice);
  if (order.discountType == 'percent') {
    cart.setDiscount(order.discountValue);
  } else if (order.discountType == 'amount' && gross > 0) {
    cart.setDiscount(order.discountValue / gross * 100);
  }
}

/// يطابق سلّةَ ضيفٍ بحصّته [share] ويعيد إجماليَّها. خصمُ الطلب نسبةٌ تُقرَّب على
/// كلِّ سلّةٍ وحدَها، فتزيد السلالُ أو تنقص فلساً عن الطلب: هنا يصير خصمُ هذه السلّة
/// مبلغاً صريحاً يحمل الفلس. طلبٌ بلا خصمٍ لا يُخترَع له خصم، وفرقٌ أكبر من تقريب
/// الأسطر ليس تقريباً فيبقى ليُرفَض.
double alignCartToShare(PosRead read, double share) {
  final cart = read(cartControllerProvider);
  final off = tableMoneyUnits(cart.total) - tableMoneyUnits(share);
  final discount = tableMoneyUnits(cart.totals.invoiceDiscount);
  if (off == 0 || discount == 0 || off.abs() > cart.items.length + 1) {
    return cart.total;
  }
  // الضريبةُ فوق الصافي قد تحرّك الإجماليَّ فلسين بفلسِ خصم.
  for (final step in [off, off - 1, off + 1]) {
    if (discount + step <= 0) continue;
    final aligned = cart.copyWith(
        discountPercent: 0,
        invoiceDiscountAmount: TableBillSplitService.fromUnits(discount + step));
    if (tableMoneyUnits(aligned.total) != tableMoneyUnits(share)) continue;
    read(cartControllerProvider.notifier).state = aligned;
    return aligned.total;
  }
  return cart.total;
}
