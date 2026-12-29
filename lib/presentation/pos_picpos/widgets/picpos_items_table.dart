import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:flutter/material.dart';
import '../../picpos_shell/picpos_surface.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/config/business_profile_provider.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/providers/providers.dart';
import '../../../data/providers/quick_sale_policy_providers.dart';
import '../../../domain/entities/cart_item_entity.dart';
import '../../../domain/entities/cart_meals.dart';
import '../../../domain/models/quick_sale_policy.dart';
import '../../pos/providers/cart_controller.dart';
import '../../pos/widgets/modifier_selection_dialog.dart';
import '../../pos/providers/pos_notification_provider.dart';
import 'picpos_cart_permissions.dart';
import 'picpos_pos_text.dart';
import 'picpos_return_line_style.dart';
import 'qs/picpos_number_cell.dart';
import 'qs/qs_tokens.dart';

part 'qs/picpos_table_parts.dart';

/// The invoice line table: م · الصنف/الوحدة · الكمية · السعر · الخصم · المجموع ·
/// إجراء، وتذييلُ «التراجع عن حذف سطر».
///
/// Quantity / price / discount are edited IN PLACE. A classic retail POS is
/// keyboard-driven — round-tripping through a dialog for every quantity
/// change is the single biggest speed cost, so the cells are live fields.
///
/// The selected row is tracked by the parent because the F-key handler acts
/// on it (F8 deletes it, F6 edits it) — the table itself owns no shortcut.
class PicPosItemsTable extends ConsumerWidget {
  final int? selectedIndex;

  /// مضاعِف لحظي من شريط التحكم أعلى السلة، فوق إعداد `pos_cart_item_scale`.
  /// الإعداد هو تفضيل التركيب الدائم؛ ده تعديل الجلسة.
  final double density;

  final ValueChanged<int> onSelect;
  final ValueChanged<int> onRemove;

  /// يُنادى بعد ما الكيبورد الرقمي يقفل بقيمة مؤكَّدة.
  ///
  /// ── ليه محتاجين ده ───────────────────────────────────────────────────────
  /// الكيبورد ديالوج، ولما بيقفل الفوكس مايرجعش لحد. والباركود سكانر جهاز
  /// **كيبورد** — بيكتب في اللي عليه الفوكس. فبعد تعديل كمية، أول مسحة باركود
  /// كانت هتروح في العدم بصمت. الشاشة بترجّع الفوكس لخانة الباركود من هنا.
  final VoidCallback? onEditComplete;

  /// زرُّ القلم: محرّرُ السطر. بلا تمريره لا يُرسم.
  final ValueChanged<int>? onEdit;

  /// أصنافٌ مطلوبُها يفوق رصيدَ المستودع الفعّال — صفُّها كهرمانيّ.
  final Set<int> shortProductIds;

  /// `رقم الصنف ← اسم وحدته الأساسية`، تحت اسم الصنف.
  final Map<int, String> unitNames;

  const PicPosItemsTable({
    super.key,
    required this.selectedIndex,
    this.density = 1.0,
    required this.onSelect,
    required this.onRemove,
    this.onEditComplete,
    this.onEdit,
    this.shortProductIds = const {},
    this.unitNames = const {},
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(cartControllerProvider.select((s) => s.items));
    // `pos_cart_item_scale` من «إعدادات البيع السريع» — نفس المفتاح ونفس
    // الافتراضي اللي صفوف سلة UralCash بتقراهم. شاشات الكاشير بتتفاوت من
    // ١٠″ لمسية لـ ٢٤″ بماوس، والصف اللي مريح على واحدة بيبقى مضيعة للتانية.
    final scale =
        ((ref.watch(posCartItemScaleProvider).value ?? 1.0) * density)
            .clamp(0.7, 1.6);
    // «الإضافات والمعدلات» ميزةُ مطبخ. مقفولةٌ ⇒ لا عمودَ ولا زرّ — لا زرٌّ
    // معطَّلٌ يسأل عنه الكاشير.
    final showOptions = ref.watch(featureFlagsProvider).modifiersEnabled;
    final canUndo = ref.watch(
        cartControllerProvider.select((s) => s.deletedItems.isNotEmpty));

    return Container(
      decoration: BoxDecoration(
        color: context.picposCard,
        border: Border.all(color: context.picposHairline),
      ),
      child: LayoutBuilder(builder: (context, box) {
        final cols = _Cols.of(box.maxWidth);
        return Column(children: [
          _TableHeader(
              scale: scale,
              cols: cols,
              showOptions: showOptions,
              showEdit: onEdit != null),
          Expanded(
            child: items.isEmpty
                ? const PicPosItemsEmptyState()
                : _AutoScrollItemList(
                    items: items,
                    selectedIndex: selectedIndex,
                    scale: scale,
                    cols: cols,
                    showOptions: showOptions,
                    onSelect: onSelect,
                    onRemove: onRemove,
                    onEditComplete: onEditComplete,
                    onEdit: onEdit,
                    shortProductIds: shortProductIds,
                    unitNames: unitNames,
                  ),
          ),
          _TableFooter(
            lines: cartLinesShown(items).length,
            onUndo: canUndo
                ? () {
                    final at = ref
                        .read(cartControllerProvider.notifier)
                        .restoreLastRemoved();
                    if (at != null) onSelect(at);
                    onEditComplete?.call();
                  }
                : null,
          ),
        ]);
      }),
    );
  }
}

class _ItemRow extends ConsumerWidget {
  final int index;

  /// رقمُ السطر كما يعدّه الكاشير: مكوّناتُ الوجبة لا تُعدّ.
  final int number;
  final CartItemEntity item;
  final bool isSelected;
  final double scale;
  final _Cols cols;
  final bool showOptions;
  final VoidCallback onSelect;
  final VoidCallback onRemove;
  final VoidCallback? onEditComplete;
  final VoidCallback? onEdit;
  final bool isShort;
  final String? unitName;

  const _ItemRow({
    required this.index,
    required this.number,
    required this.item,
    required this.isSelected,
    required this.scale,
    required this.cols,
    required this.showOptions,
    required this.onSelect,
    required this.onRemove,
    this.onEditComplete,
    this.onEdit,
    required this.isShort,
    required this.unitName,
  });

  /// حوارُ «الإضافات والخيارات + ملاحظة الصنف» للسطر.
  ///
  /// سلّةُ UralCash تفتح نفسَ المحتوى لوحاً يتوسّع تحت الصف
  /// (`cart_item_modifier_panel.dart`)، وسلّةُ PicPos جدولٌ بأعمدةٍ ثابتة
  /// وارتفاعِ صفٍّ ثابت (`itemExtent`) — فالتوسّعُ يكسرها. قرارُ المالك
  /// 2026-08-12: حوارٌ للسطر المحدَّد.
  Future<void> _openOptions(BuildContext context, WidgetRef ref) async {
    onSelect();
    final result = await ModifierSelectionDialog.showForCartItem(
      context,
      ref,
      productId: item.productId,
      productName: item.productName,
      initialSelection: item.modifiers,
      initialNote: item.itemNote,
    );
    if (result == null) return;

    // ⚠️ الترتيبُ مقصود: `updateItemNote` تُعيد تركيبَ النصّ المعروض من
    // `item.modifiers` **بعد** تحديثها. لو انعكس، رُكّب النصُّ على معدِّلاتٍ
    // قديمة فخالف المطبوعُ ما في السلّة.
    final cart = ref.read(cartControllerProvider.notifier);
    cart.updateItemModifiers(index, result.modifiers);
    cart.updateItemNote(index, result.note);

    // الحوارُ خطف الفوكس، والسكانر جهازُ كيبورد — بلا هذا تضيع أوّلُ مسحةٍ
    // بعده في العدم بصمت (نفسُ سبب `onEditComplete` في الكيبورد الرقمي).
    onEditComplete?.call();
  }

  /// زرّا + و− يمرّان بصلاحية خانة الكمية نفسِها وسقفِ كمية السطر.
  Future<void> _step(
      BuildContext context, WidgetRef ref, int direction) async {
    onSelect();
    if (!await ensureCartQuantityPermission(ref, context)) {
      onEditComplete?.call();
      return;
    }
    if (!context.mounted) return;
    final policy = await ref.read(quickSalePolicyProvider.future);
    if (!context.mounted) return;
    final items = ref.read(cartControllerProvider).items;
    if (index >= items.length || items[index].productId != item.productId) {
      return;
    }
    final next = picposSteppedQuantity(items[index].quantity, direction);
    if (next == null) return;
    final maxQty = quickSaleMaxLineQty(policy);
    if (direction > 0 && maxQty != null && next > maxQty) {
      showPosToast(
          context,
          ref,
          tr('الكميةُ تتجاوز الحدَّ المسموح ({p0})',
              {'p0': maxQty.toStringAsFixed(0)}),
          type: PosNotificationType.error);
      return;
    }
    ref.read(cartControllerProvider.notifier).updateQuantity(index, next);
    onEditComplete?.call();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = ref.read(cartControllerProvider.notifier);
    final unit = item.selectedUnitName ?? unitName;
    final unitLine = [
      ?unit,
      if (item.isSoldByWeight) tr('بيع بالوزن'),
      if (isShort) tr('المخزون لا يكفي'),
    ].join(' · ');
    final qs = QsTokens.of(context);

    // ── «إظهارٌ وإخفاء» — طلبُ المالك 2026-08-12 ──────────────────────────
    // كان الفحصُ يقع في `onSubmitted` وحدَه، فالكاشيرُ يكتب الرقمَ ثم يُسأل
    // كلمةَ السرّ ثم يُرفض. المطلوبُ أن تُعطَّل الخانةُ أصلاً لمن لا يملك
    // الصلاحية، والسؤالُ عند اللمس **قبل** أيّ جهد.
    //
    // ⚠️ و`onSubmitted` يبقى هو الحدُّ الأمنيَّ ولا يُستغنى عنه: القيمةُ قد
    // تصل من مسارٍ لا يمرّ باللمس (فقدُ التركيز، Enter من كيبورد فيزيائيّ).
    // والسؤالُ لا يتكرّر لأن `_ensure` صار يستهلك موافقةَ المسؤول من ذاكرتها.
    final perms = ref.watch(currentUserPermissionsProvider).asData?.value ??
        const <String>[];
    final canQty = canEditCartQuantityCodes(perms);
    final isReturn = isReturnLine(item);
    final canPrice = canEditLinePriceCodes(perms, isReturn: isReturn);
    final canDiscount = canApplyDiscountCodes(perms);

    return InkWell(
      onTap: onSelect,
      child: Container(
        key: isShort ? ValueKey('qs-short-row-$index') : null,
        height: 48 * scale,
        decoration: BoxDecoration(
          color: isShort && !isSelected
              ? qs.amber.withValues(alpha: 0.12)
              : picposRowColor(context, item,
                  isSelected: isSelected, index: index),
          border: Border(
            bottom: BorderSide(color: context.picposHairline),
            right: BorderSide(
              color: isSelected ? AppColors.primary : Colors.transparent,
              width: 3,
            ),
          ),
        ),
        child: Row(
          children: [
            Expanded(
              flex: cols.index,
              child: Text('$number',
                  textAlign: TextAlign.center,
                  style: PicPosText.l(context, 13 * scale)),
            ),
            Expanded(
              flex: cols.name,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: PicPosLineName(
                  item: item,
                  unit: unitLine.isEmpty ? null : unitLine,
                  unitColor: isShort
                      ? PicPosText.readableOn(context, AppColors.warning)
                      : null,
                  fontSize: 13 * scale,
                ),
              ),
            ),
            Expanded(
              flex: cols.qty,
              child: PicPosQtyStepper(
                index: index,
                quantity: item.quantity,
                scale: scale,
                onStep: (direction) => _step(context, ref, direction),
                child: PicPosNumberCell(
                  // The key ties the field to the row's identity AND its
                  // current value: without the value in the key, a quantity
                  // changed by the barcode path (scanning the same item twice)
                  // would leave the visible field showing the stale number.
                  key: ValueKey('qty-$index-${item.quantity}'),
                  value: item.quantity,
                  scale: scale,
                  decimals: item.isSoldByWeight ? 3 : 2,
                  // نطاقات الكيبورد **مطابقة** لشروط الـ callbacks تحتها. لو
                  // اختلفوا كان الكاشير هيأكّد رقم والكيبورد يقبله والسلة
                  // تتجاهله بصمت — أسوأ من الرفض الصريح.
                  label: tr('الكمية'),
                  min: item.isSoldByWeight ? 0.001 : 0.01,
                  onEditComplete: onEditComplete,
                  canEdit: canQty,
                  requestAccess: () =>
                      ensureCartQuantityPermission(ref, context),
                  // التعديلُ المباشرُ في الجدول مسارٌ ثانٍ لنفس الفعل — حوارُ
                  // «تعديل الصنف» هو الأول. حراسةُ أحدِهما وحدَه تترك البابَ
                  // الآخرَ مفتوحاً، وهو بالضبط ما جعل الحراسةَ في `pos/` بلا
                  // أثرٍ هنا. (بلاغٌ ميدانيّ 2026-08-11)
                  onSubmitted: (v) async {
                    if (v <= 0) return;
                    if (!await ensureCartQuantityPermission(ref, context)) {
                      return;
                    }
                    cart.updateQuantity(index, v);
                  },
                ),
              ),
            ),
            Expanded(
              flex: cols.price,
              child: PicPosNumberCell(
                key: ValueKey('price-$index-${item.shownPrice}'),
                value: item.shownPrice,
                scale: scale,
                decimals: AppConstants.decimalPlaces,
                trim: false,
                label: tr('السعر'),
                min: 0,
                onEditComplete: onEditComplete,
                canEdit: canPrice,
                requestAccess: () => ensureLinePricePermission(ref, context,
                    isReturn: isReturn, scope: 'cell_line_price'),
                onSubmitted: (v) async {
                  if (v < 0) return;
                  // §٤ `priceedit` — «ممنوع» قبل أيّ حوارِ مصادقة. وسعرُ
                  // المرتجع بلا فاتورة له صلاحيتُه الخاصّة لا هذه السياسة.
                  if (!isReturn && await priceEditBlockedByPolicy(ref)) {
                    if (!context.mounted) return;
                    showPosToast(context, ref, kPriceEditBlockedMessage,
                        type: PosNotificationType.error);
                    return;
                  }
                  if (!context.mounted) return;
                  if (!await ensureLinePricePermission(ref, context,
                      isReturn: isReturn, scope: 'cell_line_price')) {
                    return;
                  }
                  cart.updatePrice(index, v);
                },
              ),
            ),
            Expanded(
              flex: cols.discount,
              child: PicPosNumberCell(
                key: ValueKey('disc-$index-${item.discountPercent}'),
                value: item.discountPercent,
                scale: scale,
                decimals: 2,
                label: tr('الخصم %'),
                min: 0,
                max: 100,
                suffix: '%',
                onEditComplete: onEditComplete,
                canEdit: canDiscount,
                // بابٌ واحدٌ لبوّابتَي الخليّة (لمسةٌ ثمّ إدخال) — فيتشاركان
                // إذناً واحداً، ولا يُصرَف في بابٍ آخرَ يتقاسم نفسَ الكود.
                requestAccess: () => ensureCartDiscountPermission(ref, context,
                    scope: 'cell_line_discount'),
                // ⚠️ كانت هذه الخانةُ **بلا فحصٍ إطلاقاً** حتى 2026-08-13 —
                // وجارتاها فوقها محروستان في نفس الملفّ، فالنمطُ كان موجوداً
                // ولم يُطبَّق عليها. ولم يكشفها الحارسُ البنيويُّ لأنه عَدَّ
                // لوناً اسمُه `AppColors.posDiscount` إنفاذاً للكود.
                onSubmitted: (v) async {
                  if (v < 0 || v > 100) return;
                  // §٤ `disccap` — والسقفُ **قبل** الصلاحية: انظر تعليقَ
                  // `ensureDiscountWithinPolicy` (‏حوارٌ واحدٌ لا اثنان).
                  final verdict = await ensureDiscountWithinPolicy(
                      ref, context, v,
                      scope: 'cell_line_discount');
                  if (verdict != DiscountPolicyOutcome.allowed) {
                    final msg = discountPolicyMessage(verdict);
                    if (msg != null && context.mounted) {
                      showPosToast(context, ref, msg,
                          type: PosNotificationType.error);
                    }
                    return;
                  }
                  if (!context.mounted) return;
                  if (!await ensureCartDiscountPermission(ref, context,
                      scope: 'cell_line_discount')) {
                    return;
                  }
                  cart.setItemDiscount(index, v);
                },
              ),
            ),
            Expanded(
              flex: cols.total,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                // ── ليه `totalBeforeTax` مش `total` ──────────────────────
                // `CartItemEntity.total` بيضيف ضريبة الصف **بلا شرط**،
                // بينما حساب الفاتورة بيتجاهل ضريبة الصف المخزّنة عن قصد
                // ويعيد حسابها على الصافي **ومشروطة بـ `taxEnabled`**
                // (اقرا التعليق في `CalculateInvoiceTotalsUseCase` — سبيك
                // ١٣٧، BUG-C02/BUG-H01).
                //
                // فالنتيجة كانت صف بيعرض رقم مالوش علاقة بأي حاجة تانية على
                // الشاشة: صنف بسعر ٥ وكمية ٧ والضريبة مقفولة كان بيعرض
                // ٤٠.٦٠٠ (٣٥ + ١٦٪) والمجموع الفرعي والإجمالي النهائي
                // الاتنين ٣٥.٠٠٠.
                //
                // العمود ده جنب «السعر» و«الخصم ٪»، فمعناه المتوقّع هو
                // ناتجهم: الكمية × السعر − الخصم. والضريبة سطر مستقل في
                // لوحة الإجماليات، مش مدسوسة في صفوف الأصناف.
                picposLineTotalText(item),
                textAlign: TextAlign.center,
                // `13 * scale` مش `13`: الخانة دي كانت مثبِّتة المقاس وبتتجاهل
                // `posCartItemScaleProvider`، فسلايدر «حجم نص الأصناف» كان
                // بيكبّر كل الأعمدة إلا المجموع.
                style: PicPosText.v(context, 13 * scale,
                    color: PicPosText.brandOf(context)),
                ),
              ),
            ),
            if (showOptions)
              Expanded(
                flex: _kFlexOptions,
                child: IconButton(
                  onPressed: () => _openOptions(context, ref),
                  padding: EdgeInsets.zero,
                  iconSize: 18 * scale,
                  icon: Icon(
                    PhosphorIconsBold.slidersHorizontal,
                    // أخضرُ لما السطرُ يحمل شيئاً بالفعل — بلا هذا لا يفرّق
                    // الكاشيرُ بين سطرٍ بإضافاتٍ وسطرٍ بلا، والجدولُ لا
                    // يتّسع لعرضها نصّاً.
                    color: (item.modifiers.isNotEmpty ||
                            (item.itemNote?.isNotEmpty ?? false))
                        ? PicPosText.readableOn(context, AppColors.success)
                        : context.picposMuted,
                  ),
                  tooltip: tr('الإضافات والخيارات وملاحظة الصنف'),
                ),
              ),
            if (onEdit != null)
              Expanded(
                flex: _kFlexRemove,
                child: IconButton(
                  key: ValueKey('qs-edit-$index'),
                  onPressed: onEdit,
                  padding: EdgeInsets.zero,
                  iconSize: 18 * scale,
                  icon: Icon(PhosphorIconsBold.pencilSimple,
                      color: context.picposMuted),
                  tooltip: tr('تعديل السطر'),
                ),
              ),
            Expanded(
              flex: _kFlexRemove,
              child: IconButton(
                onPressed: onRemove,
                padding: EdgeInsets.zero,
                iconSize: 18 * scale,
                icon: Icon(PhosphorIconsBold.trash,
                    color: PicPosText.readableOn(context, AppColors.error)),
                tooltip: tr('إلغاء الصنف'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
