// مسارُ إضافةِ الصنف الواحد للّمس والمسح، بترتيبٍ واحد:
// مفعّل ← المخزون ← الوزن/الكمية ← الوحدة ← السعر موجود ← المجموعات الإلزاميّة
// ← السلّة.
//
// لا يعرف شاشةً: كلُّ سؤالٍ للكاشير دالّةٌ تمرّرها الشاشة.
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../../data/providers/combo_providers.dart';
import '../../../data/providers/providers.dart';
import '../../../domain/entities/product_entity.dart';
import '../../../domain/models/combo_menu.dart';
import '../../../domain/usecases/sales/add_to_cart_usecase.dart'
    show resolveStackingFlags;
import '../providers/cart_controller.dart';
import '../widgets/configurator/combo_choice_dialog.dart';
import '../widgets/modifier_selection_dialog.dart';

export '../../../domain/models/combo_menu.dart';
export '../widgets/configurator/combo_choice_dialog.dart';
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

/// نافذةُ اختيار مكوّنات الوجبة؛ `null` تعني أنّ الكاشيرَ ألغى.
typedef PosChooseCombo = Future<ComboChoiceResult?> Function(
  ProductEntity product,
  ComboMenu menu, {
  required double unitPrice,
  required double quantity,
});

enum PosEntryOutcome {
  added,
  cancelled,
  inactive,

  /// ممنوعٌ في هذه القناة أو هذا الفرع.
  unavailable,
  outOfStock,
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
  /// [offerOptional] يفتح نافذةَ التكوين لصنفٍ إضافاتُه كلُّها اختيارية.
  Future<PosEntryResult> add(
    ProductEntity product, {
    double quantity = 1,
    PosEntryUnit? unit,
    ({bool forceNewEntry, bool mergeWeight})? stacking,
    Future<bool> Function(ProductEntity product)? allowStock,
    Future<double?> Function()? askQuantity,
    Future<({PosEntryUnit? unit})?> Function()? pickUnit,
    PosConfigureLine? configure,
    PosChooseCombo? chooseCombo,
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


    final branch = await read(branchRepositoryProvider).getActiveBranch();
    if (!await read(productRoutingRepositoryProvider).isAvailable(product.id,
        branchId: branch?.id,
        channel: read(cartControllerProvider).priceChannel)) {
      return PosEntryResult(
        PosEntryOutcome.unavailable,
        message: tr('«{p0}» غير متاح للبيع في هذه القناة',
            {'p0': product.name}),
      );
    }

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
    }

    // قائمةُ القناة أوّلاً، ثمّ مستوى العميل، ثمّ المفرق.
    await cart.loadPrices({product.id});
    final listed = cart.listQuote(product.id,
        quantity: count,
        unitId: chosen?.id,
        factor: chosen?.quantityInBase ?? 1);
    final listPrice = CartController.resolveProductPrice(
        product, read(cartControllerProvider).priceLevel);
    var price = listPrice;
    if (listed != null) {
      price = listed.listed;
    } else if (chosen != null) {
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

    // الوجبةُ بلا بدائلَ تُضاف مباشرةً كالصنف البسيط.
    final menu =
        await read(comboRepositoryProvider).menuOf(product.id);
    List<String>? choices;
    if (menu != null) {
      if (menu.isFixed) {
        choices = [for (final g in menu.initial) ...g];
      } else if (chooseCombo == null) {
        return PosEntryResult(
          PosEntryOutcome.needsConfiguration,
          message: tr('«{p0}» وجبة تحتاج اختيار مكوّناتها',
              {'p0': product.name}),
        );
      } else {
        final chosen = await chooseCombo(product, menu,
            unitPrice: price, quantity: count);
        if (chosen == null) return cancelled;
        choices = chosen.choices;
        count = chosen.quantity;
      }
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
          unitPrice: price + (menu?.extraOf(choices!) ?? 0),
          quantity: count,
          unitName: chosen?.name);
      if (configured == null) return cancelled;
      modifiers = configured.modifiers;
      note = configured.note;
      count = configured.quantity ?? count;
    }

    if (choices != null) {
      try {
        final index = await cart.addMeal(product, choices,
            quantity: count,
            price: price,
            modifiers: modifiers,
            itemNote: note);
        return PosEntryResult(PosEntryOutcome.added,
            index: index, quantity: count);
      } on ComboException catch (e) {
        return PosEntryResult(PosEntryOutcome.needsConfiguration,
            message: e.message);
      }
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
