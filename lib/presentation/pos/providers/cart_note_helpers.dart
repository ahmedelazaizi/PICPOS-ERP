import 'package:picpos_erp/core/i18n/tr.dart';
import '../../../core/constants/app_constants.dart';
import '../../../domain/repositories/offers_repository.dart' show Offer;
import '../../../domain/entities/cart_item_entity.dart';
import '../widgets/modifier_selection_dialog.dart';

// منقولٌ حرفياً من cart_controller.dart (سقف الحجم)؛ يُعاد تصديره من هناك.

/// بادئةُ ملاحظة الكاشير داخل النصّ المركّب.
const String kCartItemNotePrefix = '📝 ';

/// بادئة سطر العرض **التلقائي** — كل جولة تطبيق بتصفّره وتعيد حسابه.
String get kAutoOfferNotePrefix => tr('عرض:');

/// بادئة سطر العرض **اليدوي** — إنسان طبّقه، فما بيتلمسش.
///
/// ⚠️ `'عرض (يدوي):'` **ما بيبدأش** بـ`'عرض:'` — بعد «عرض» بييجي « (» مش «:».
/// اللي بيسأل «هل ده سطر عرض؟» بـ`startsWith(kAutoOfferNotePrefix)` لوحدها
/// بيرجّع false للسطر اليدوي فيعامله كسطر أساس عادي. ده كان مصدر عطل ٣-٣.
String get kManualOfferNotePrefix => tr('عرض (يدوي):');

/// هل السطر ده سطر عرض بأي شكل — تلقائي أو يدوي؟
///
/// ده السؤال اللي كل حلقات التطبيق عايزة تسأله: «هل السطر ده متسعّر بعرض
/// خلاص فما ينفعش أعيد تسعيره / أعدّه ككمية أساس؟». ستة مواضع كانت بتسأله
/// بفلتر أضيق (التلقائي بس)، فسطر الخصم اليدوي كان بيتكتب فوقه، وملاحظته
/// بتتحوّل لـ`عرض:` فالجولة اللي بعدها بتصفّره لسعر الأساس ⇒ الخصم اليدوي
/// يتدمّر نهائياً والعميل يتحمّل زيادة.
bool isOfferLineNote(String? note) =>
    note != null &&
    (note.startsWith(kAutoOfferNotePrefix) ||
        note.startsWith(kManualOfferNotePrefix));

/// سطرُ عرضٍ يدويٍّ من طلبٍ معلَّقٍ قديم (بلا معرّف عرض) — لا يُعاد حسابُه.
bool isManualOfferLine(CartItemEntity i) =>
    i.offerId == null && (i.note?.startsWith(kManualOfferNotePrefix) ?? false);

/// سطرٌ سعّرته جولةُ العروض — تصفّره قبل إعادة الحساب.
/// وسطرُ طلبِ طاولةٍ محفوظٍ بعرضه ([CartItemEntity.priceFixed]) ليس منها: سعرُه
/// ما طُلب به وإن انتهى العرض.
bool isAutoOfferLine(CartItemEntity i) =>
    !i.priceFixed &&
    (i.offerId != null ||
        i.offerGift ||
        (i.note?.startsWith(kAutoOfferNotePrefix) ?? false));

/// سطرٌ مسعَّرٌ بعرضٍ فلا يُعدّ كميةَ أساسٍ ولا يُسعَّر ثانيةً.
bool isOfferLine(CartItemEntity i) =>
    isAutoOfferLine(i) || isManualOfferLine(i);

/// اسمُ العرض وعددُ مرّاته كما يظهر على السطر («عرض: الفطور x2»)، أو `null`.
String? offerLineLabel(CartItemEntity i) =>
    isOfferLine(i) ? i.note?.split(' | ').first : null;

/// ملاحظةُ سطرِ عرض: اسمُ العرض ثم إضافاتُ السطر وملاحظةُ الكاشير كما هي.
String composeOfferLineNote(String label, CartItemEntity i) {
  final rest = composeCartItemNote(i.modifiers, i.itemNote);
  return rest == null ? label : '$label | $rest';
}

/// يعيد السطرَ إلى ما قبل العرض (السعرُ السابق والملاحظةُ بلا اسم العرض).
CartItemEntity detachOffer(CartItemEntity i) {
  final restored = i.copyWith(
    clearOffer: true,
    clearNote: true,
    customPrice: i.offerBasePrice ?? i.unitPrice,
  );
  return restored.copyWith(
      note: composeCartItemNote(i.modifiers, i.itemNote));
}

bool _samePlainLine(CartItemEntity a, CartItemEntity b) =>
    a.productId == b.productId &&
    !isOfferLine(a) &&
    !isOfferLine(b) &&
    !a.isSoldByWeight &&
    a.itemType == b.itemType &&
    a.selectedUnitId == b.selectedUnitId &&
    a.quantityInBase == b.quantityInBase &&
    a.unitPrice == b.unitPrice &&
    a.priceListId == b.priceListId &&
    a.effectivePrice == b.effectivePrice &&
    a.discountPercent == b.discountPercent &&
    a.taxRate == b.taxRate &&
    a.modifiers.isEmpty &&
    b.modifiers.isEmpty &&
    a.note == b.note;

/// السلّةُ بلا أثر العروض (أو بلا أثر [offerId] وحدَه): المجانيُّ يُحذَف،
/// والمخصومُ يعود لسعره وينضمّ إلى سطر صنفه العاديّ الذي انقسم عنه.
List<CartItemEntity> stripAutoOffers(List<CartItemEntity> items,
    {int? offerId}) {
  final out = <CartItemEntity>[];
  final released = <bool>[];
  for (final i in items) {
    final mine =
        isAutoOfferLine(i) && (offerId == null || i.offerId == offerId);
    // المجانيُّ في طلبٍ معلَّقٍ قديم بلا علامة: سعرُه صفرٌ وملاحظتُه عرض.
    if (mine && (i.offerGift || (i.offerId == null && i.effectivePrice == 0))) {
      continue;
    }
    final line = mine ? detachOffer(i) : i;
    var at = -1;
    for (var k = 0; k < out.length && at < 0; k++) {
      if ((mine || released[k]) && _samePlainLine(out[k], line)) at = k;
    }
    if (at < 0) {
      out.add(line);
      released.add(mine);
    } else {
      out[at] = out[at].copyWith(quantity: out[at].quantity + line.quantity);
      released[at] = true;
    }
  }
  return out;
}

/// ما في السلّة من [offer]: عددُ أطقمه ومجموعُ سطوره.
({int sets, double total}) offerInCart(
    List<CartItemEntity> items, Offer offer) {
  final total = items
      .where((i) => i.offerId == offer.id)
      .fold<double>(0, (s, i) => s + i.quantity * i.effectivePrice);
  final sets = offer.offerPrice > 0 ? (total / offer.offerPrice).round() : 0;
  return (sets: sets, total: total);
}

/// كم طقماً طلب الكاشيرُ بالاسم من كلّ عرض (زرُّ «العروض» أو باركود العرض).
Map<int, int> requestedOfferSets(List<CartItemEntity> items) {
  final out = <int, int>{};
  for (final i in items) {
    final id = i.offerId;
    if (id == null || i.offerRequested <= (out[id] ?? 0)) continue;
    out[id] = i.offerRequested;
  }
  return out;
}

/// يبني نص `CartItemEntity.note` المركّب من المعدِّلات + الملاحظة اليدوية.
///
/// ── ليه دالة واحدة ─────────────────────────────────────────────────────────
/// نفس التركيب كان مكرَّر حرفياً في `updateItemModifiers` و`updateItemNote`.
/// أي مسار تالت بيكتب `note` مباشرة (زي ما كان بيحصل في شاشة خدمة الطاولات)
/// بيمسح المعدِّلات من النص من غير ما يمسحها من `item.modifiers` — فالفاتورة
/// المطبوعة بتخسر الإضافات والمطبخ بيحضّر الطلب غلط. الحقل `itemNote` هو
/// **مصدر الملاحظة اليدوية الوحيد**، و`note` مخرج مشتق بيتبني هنا بس.
///
/// النص الناتج بيتقرا كمان في `templated_invoice_service.dart` اللي بيحوّل
/// `📝 ` لـ«ملاحظة: » و` | ` لسطر جديد — فالبادئة جزء من العقد مش تزيين.
String? composeCartItemNote(
  List<SelectedModifier> modifiers,
  String? itemNote,
) {
  final parts = <String>[];
  for (final m in modifiers) {
    if (m.isOption) {
      // Include quantity level label (قليل/بدون/كثير) when set
      final levelLabel = m.quantityLevel.label;
      final optionText =
          levelLabel.isNotEmpty ? '$levelLabel ${m.itemName}' : m.itemName;
      parts.add('(${m.groupName}: $optionText)');
    } else {
      parts.add('+${m.itemName}${m.extraPrice > 0 ? ' ${m.extraPrice.toStringAsFixed(AppConstants.decimalPlaces)} ${AppConstants.currencySymbolEn}' : ''}');
    }
  }
  if (itemNote != null && itemNote.isNotEmpty) {
    parts.add('$kCartItemNotePrefix$itemNote');
  }
  return parts.isNotEmpty ? parts.join(' | ') : null;
}
