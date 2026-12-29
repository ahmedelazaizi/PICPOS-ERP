import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/entities/cart_item_entity.dart';
import '../../../domain/entities/cart_meals.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../../pos/providers/cart_note_helpers.dart';
import 'picpos_pos_text.dart';

/// مظهرُ سطرِ **المرتجع بلا فاتورة** في جدول السلّة (بند ٤).
///
/// في ملفٍّ مستقلّ حفاظاً على سقف حجم `picpos_items_table.dart`. السطرُ العاديُّ
/// يعود بنفس ما كان يرسمه الجدولُ حرفاً بحرف.
bool isReturnLine(CartItemEntity item) =>
    item.itemType == CartItemType.returned;

/// لونُ خلفيّة الصفّ: أحمرُ خفيفٌ للمرتجع، وإلا تلوينُ الصفوف المعتاد.
Color picposRowColor(
  BuildContext context,
  CartItemEntity item, {
  required bool isSelected,
  required int index,
}) {
  if (isSelected) return AppColors.primary.withValues(alpha: 0.10);
  if (isReturnLine(item)) return AppColors.error.withValues(alpha: 0.09);
  return index.isEven ? context.picposCard : context.picposField;
}

/// اسمُ الصنف، ومعه وسمُ «مرتجع» الأحمر حين يكون السطرُ مرتجعاً.
class PicPosLineName extends StatelessWidget {
  final CartItemEntity item;
  final double fontSize;

  /// سطرُ الوحدة تحت الاسم؛ وعند وجود عرضٍ يلحق بالاسم (لا ثلاثةَ أسطر).
  final String? unit;
  final Color? unitColor;

  const PicPosLineName({
    super.key,
    required this.item,
    required this.fontSize,
    this.unit,
    this.unitColor,
  });

  @override
  Widget build(BuildContext context) {
    final offer = offerLineLabel(item);
    final showOffer = !isReturnLine(item) && offer != null;
    final suffix = showOffer && item.selectedUnitName != null
        ? ' (${item.selectedUnitName})'
        : '';
    final title = Text(
      '${item.productName}$suffix',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: PicPosText.v(context, fontSize,
          color: isReturnLine(item)
              ? PicPosText.readableOn(context, AppColors.error)
              : null),
    );
    // يتبع مقياسَ نصّ الأصناف كاسم الصنف فوقه.
    final small = FontScale.micro * fontSize / FontScale.bodySmall;
    if (showOffer) {
      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DefaultTextStyle.merge(
              style: const TextStyle(height: 1.2), child: title),
          Text(
            offer,
            key: const ValueKey('offer-line-label'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: PicPosText.l(
              context,
              small,
              color: PicPosText.readableOn(context, AppColors.warning),
            ).copyWith(height: 1.2),
          ),
        ],
      );
    }
    final name = unit == null
        ? title
        : Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DefaultTextStyle.merge(
                  style: const TextStyle(height: 1.2), child: title),
              Text(
                unit!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: PicPosText.l(context, small, color: unitColor)
                    .copyWith(height: 1.2),
              ),
            ],
          );
    if (!isReturnLine(item)) return name;
    return Row(
      children: [
        Container(
          key: const ValueKey('return-line-tag'),
          margin: const EdgeInsetsDirectional.only(end: 6),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
          decoration: BoxDecoration(
            // أحمر أغمق من `AppColors.error` ليبلغ نصُّه الأبيض ٤٫٥:١ (كان ٣٫٧٦).
            color: const Color(0xFFDC2626),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(tr('مرتجع'),
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: FontScale.micro,
                  fontWeight: FontWeight.bold)),
        ),
        Expanded(child: name),
      ],
    );
  }
}

/// مجموعُ السطر كما يُعرض: المرتجعُ بإشارة ناقص (هو مال يخرج لا يدخل).
/// بلا رمز عملة، كخانة السعر بجواره: الرمزُ مرّةً عند الإجمالي.
String picposLineTotalText(CartItemEntity item) {
  final text = NumberFormat.decimalPatternDigits(
    locale: 'en',
    decimalDigits: AppConstants.decimalPlaces,
  ).format(item.shownNet);
  return isReturnLine(item) ? '-$text' : text;
}

/// حالةُ الجدول الفارغ — منقولةٌ كما هي من `picpos_items_table.dart`.
class PicPosItemsEmptyState extends StatelessWidget {
  const PicPosItemsEmptyState({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(PhosphorIconsBold.barcode,
              size: 44, color: context.picposMuted),
          const SizedBox(height: 10),
          Text(
            tr('امسح باركود أو اكتب كود الصنف للبدء'),
            style: PicPosText.l(context, 14),
          ),
        ],
      ),
    );
  }
}
