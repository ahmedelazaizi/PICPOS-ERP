// مسارُ إضافةِ الصنف الواحد للّمس والمسح، بترتيبٍ واحد:
// مفعّل ← الوحدةُ مسموحة ← المخزون ← الوزن/الكمية ← الوحدة ← السعر موجود ← المجموعات الإلزاميّة
// ← السلّة.
//
// لا يعرف شاشةً: كلُّ سؤالٍ للكاشير دالّةٌ تمرّرها الشاشة.
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../../data/providers/providers.dart';
import '../../../domain/entities/product_entity.dart';
import '../../../domain/usecases/sales/add_to_cart_usecase.dart'
    show resolveStackingFlags;
import '../providers/cart_controller.dart';
import '../widgets/modifier_selection_dialog.dart';

export '../widgets/modifier_selection_dialog.dart'
    show
        ModifierSelectionDialog,
        ModifierSelectionResult,
        SelectedModifier,
        modifiersOf;

/// `ref.read` — من `Ref` أو `WidgetRef` أو `ProviderContainer`.
typedef PosRead = T Function<T>(ProviderListenable<T> provider);

/// وحدةُ تغليفٍ اختارها الكاشيرُ أو دلّ عليها باركودُها.
class PosEntryUnit {
  const PosEntryUnit({
    required this.id,
    required this.name,
    required this.quantityInBase,
    required this.salePrice,
  });

  final int id;
  final String name;
  final double quantityInBase;
  final double salePrice;
}

/// نافذةُ تكوينِ السطر؛ `null` تعني أنّ الكاشيرَ ألغى.
typedef PosConfigureLine = Future<ModifierSelectionResult?> Function(
  ProductEntity product,
  List<ModifierGroupWithItems> groups, {
  required double unitPrice,
  required double quantity,
  String? unitName,
});

enum PosEntryOutcome {
  added,
  cancelled,
  inactive,
  outOfStock,
  unitNotAllowed,
  noUnitPrice,
  needsConfiguration,
}

class PosEntryResult {
  const PosEntryResult(this.outcome,
      {this.index, this.quantity = 0, this.message});

  final PosEntryOutcome outcome;

  /// فهرسُ السطر الذي تأثّر فعلاً — مع [PosEntryOutcome.added] وحدَه.
  final int? index;
  final double quantity;

  /// سببُ الرفض جاهزاً للعرض.
  final String? message;
}

class PosItemEntry {
  const PosItemEntry(this.read);

  final PosRead read;

  /// [askQuantity] الوزنُ أو «سؤال عن الكمية»، و[pickUnit] منتقي الوحدة: كلاهما
  /// يُرجع `null` حين يلغي الكاشير. [stacking] أعلامُ التكديس إن فرضها المنادي
  /// (ملصقُ الميزان)، وإلا فمن الإعداد ونوعِ الصنف.
  ///
  /// [baseUnitOnly] لطلب الطاولة: سطرُه بلا وحدةٍ ولا معامل، فالكرتونةُ عليه
  /// تُخصم من المخزون حبّةً واحدة؛ تُرفض برسالة. و[offerOptional] يفتح نافذةَ
  /// التكوين لصنفٍ إضافاتُه كلُّها اختيارية.
  Future<PosEntryResult> add(
    ProductEntity product, {
    double quantity = 1,
    PosEntryUnit? unit,
    ({bool forceNewEntry, bool mergeWeight})? stacking,
    Future<bool> Function(ProductEntity product)? allowStock,
    Future<double?> Function()? askQuantity,
    Future<({PosEntryUnit? unit})?> Function()? pickUnit,
    PosConfigureLine? configure,
    bool baseUnitOnly = false,
    bool offerOptional = false,
  }) async {
    const cancelled = PosEntryResult(PosEntryOutcome.cancelled);
    if (!product.isActive) {
      return PosEntryResult(
        PosEntryOutcome.inactive,
        message: tr(
          'عفواً، الصنف ({p0}) موجود ولكنه "غير نشط".\nيرجى تفعيله من شاشة الأصناف ليظهر في البيع السريع.',
          {'p0': product.name},
        ),
      );
    }

    PosEntryResult? refusedUnit(PosEntryUnit? unit) =>
        !baseUnitOnly || unit == null || unit.quantityInBase == 1
            ? null
            : PosEntryResult(
                PosEntryOutcome.unitNotAllowed,
                message: tr(
                  'لا تُباع وحدة «{p0}» من «{p1}» على الطاولة: الطلب يُحسب بالحبة. أضف الحبات، أو بِع الوحدة من البيع السريع.',
                  {'p0': unit.name, 'p1': product.name},
                ),
              );
    if (refusedUnit(unit) case final refusal?) return refusal;

    final cart = read(cartControllerProvider.notifier);
    if (cart.isBlockedByStock(product,
        globalNegativeSales:
            read(enableNegativeSalesProvider).value ?? false)) {
      if (allowStock == null || !await allowStock(product)) {
        return const PosEntryResult(PosEntryOutcome.outOfStock);
      }
    }

    var count = quantity;
    if (askQuantity != null) {
      final asked = await askQuantity();
      if (asked == null) return cancelled;
      count = asked;
    }

    var chosen = unit;
    if (chosen == null && pickUnit != null) {
      final picked = await pickUnit();
      if (picked == null) return cancelled;
      chosen = picked.unit;
      if (refusedUnit(chosen) case final refusal?) return refusal;
    }

    final listPrice = CartController.resolveProductPrice(
        product, read(cartControllerProvider).priceLevel);
    var price = listPrice;
    if (chosen != null) {
      final isPiece = chosen.quantityInBase == 1;
      if (!isPiece && chosen.salePrice <= 0) {
        return PosEntryResult(
          PosEntryOutcome.noUnitPrice,
          message: tr(
            'لا يوجد سعر لوحدة «{p0}» — عرّف سعرها في بطاقة الصنف «{p1}» قبل بيعها',
            {'p0': chosen.name, 'p1': product.name},
          ),
        );
      }
      // وحدةُ الحبّة بلا سعرٍ خاصٍّ بها هي الحبّةُ: تتبع مستوى العميل.
      final ownPrice = chosen.salePrice > 0 &&
          !(isPiece && chosen.salePrice == product.salePrice);
      if (ownPrice) price = chosen.salePrice;
    }

    var modifiers = const <SelectedModifier>[];
    String? note;
    final groups =
        await read(productRepositoryProvider).getProductModifiers(product.id);
    final mandatory = groups.any((g) =>
        g.items.isNotEmpty && (g.group.isRequired || g.group.minSelect > 0));
    final configurable = mandatory ||
        (offerOptional &&
            configure != null &&
            groups.any((g) => g.items.isNotEmpty));
    if (configurable) {
      if (configure == null) {
        return PosEntryResult(
          PosEntryOutcome.needsConfiguration,
          message: tr('«{p0}» يتطلب اختيار الإضافات الإلزامية',
              {'p0': product.name}),
        );
      }
      final configured = await configure(product, groups,
          unitPrice: price, quantity: count, unitName: chosen?.name);
      if (configured == null) return cancelled;
      modifiers = configured.modifiers;
      note = configured.note;
      count = configured.quantity ?? count;
    }

    final flags = stacking ??
        resolveStackingFlags(
          isSoldByWeight: product.isSoldByWeight,
          preventStacking: read(preventItemStackingProvider).value ?? false,
        );
    final index = cart.addItem(
      product,
      quantity: count,
      customPrice: price,
      forceNewEntry: flags.forceNewEntry,
      mergeWeight: flags.mergeWeight,
      unitId: chosen?.id,
      unitName: chosen?.name,
      quantityInBase: chosen?.quantityInBase ?? 1,
      modifiers: modifiers,
      itemNote: note,
    );
    if (index == null) {
      return const PosEntryResult(PosEntryOutcome.outOfStock);
    }
    return PosEntryResult(PosEntryOutcome.added,
        index: index, quantity: count);
  }
}
