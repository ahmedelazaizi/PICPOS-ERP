import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/design_system/type_scale.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../domain/entities/cart_meals.dart';
import '../../../../domain/models/combo_menu.dart';
import '../../../picpos_shell/b/picpos_b_tokens.dart';
import '../../../picpos_shell/picpos_surface.dart';
import 'configurator_footer.dart';

/// ما اختاره الكاشيرُ للوجبة: معرّفاتُ البنود، وعددُ الوجبات.
class ComboChoiceResult {
  const ComboChoiceResult({required this.choices, required this.quantity});

  final List<String> choices;
  final double quantity;
}

/// اختيارُ مكوّنات الوجبة: مجموعةٌ لكلّ مكوّن، وبدائلُها بفرق سعرها. المكوّنُ
/// الثابتُ يُعرض ولا يُسأل عنه.
class ComboChoiceDialog extends StatefulWidget {
  const ComboChoiceDialog({
    super.key,
    required this.productName,
    required this.menu,
    required this.unitPrice,
    this.quantity = 1,
  });

  final String productName;
  final ComboMenu menu;

  /// سعرُ الباقة قبل إضافات البدائل.
  final double unitPrice;
  final double quantity;

  static Future<ComboChoiceResult?> show(
    BuildContext context, {
    required String productName,
    required ComboMenu menu,
    required double unitPrice,
    required double quantity,
  }) =>
      showDialog<ComboChoiceResult>(
        context: context,
        barrierDismissible: false,
        builder: (_) => ComboChoiceDialog(
          productName: productName,
          menu: menu,
          unitPrice: unitPrice,
          quantity: quantity,
        ),
      );

  @override
  State<ComboChoiceDialog> createState() => _ComboChoiceDialogState();
}

class _ComboChoiceDialogState extends State<ComboChoiceDialog> {
  late final List<List<String>> _chosen = widget.menu.initial;
  late double _quantity = widget.quantity;

  void _add(int index, String gid) {
    final group = widget.menu.groups[index];
    setState(() {
      if (group.maxSelect == 1) {
        final again = _chosen[index].contains(gid);
        _chosen[index] = again && group.minSelect == 0 ? [] : [gid];
      } else if (_chosen[index].length < group.maxSelect) {
        _chosen[index] = [..._chosen[index], gid];
      }
    });
  }

  void _remove(int index, String gid) =>
      setState(() => _chosen[index] = [..._chosen[index]]..remove(gid));

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.of(context).size;
    final chosen = [for (final g in _chosen) ...g];
    final groups = widget.menu.groups;
    final fixed = [
      for (final g in groups)
        if (g.isFixed)
          mealPartText(g.choices.single.name,
              g.choices.single.quantity * g.minSelect),
    ];
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Dialog(
        insetPadding: EdgeInsets.symmetric(
          horizontal: screen.width * 0.08,
          vertical: screen.height * 0.06,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: ConstrainedBox(
          constraints: BoxConstraints(
              maxWidth: 700, maxHeight: screen.height * 0.85),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _header(context),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (fixed.isNotEmpty) ...[
                        Text(
                          tr('تشمل الوجبة: {p0}', {'p0': fixed.join('، ')}),
                          key: const Key('combo-fixed'),
                          style: TextStyle(
                              fontSize: FontScale.body,
                              color: context.picposMuted),
                        ),
                        const SizedBox(height: 14),
                      ],
                      for (final (index, group) in groups.indexed)
                        if (!group.isFixed) _group(context, index, group),
                    ],
                  ),
                ),
              ),
              ConfiguratorFooter(
                totalExtra: widget.menu.extraOf(chosen),
                unitPrice: widget.unitPrice,
                quantity: _quantity,
                onQuantity: (value) => setState(() => _quantity = value),
                onCancel: () => Navigator.pop(context),
                onConfirm: widget.menu.accepts(_chosen)
                    ? () => Navigator.pop(
                        context,
                        ComboChoiceResult(
                            choices: chosen, quantity: _quantity))
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        decoration: const BoxDecoration(
          color: AppColors.primaryDark,
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: Row(
          children: [
            const Icon(PhosphorIconsBold.hamburger,
                color: Colors.white, size: IconScale.large),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.productName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: FontScale.section,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  Text(
                    tr('اختر مكوّنات الوجبة'),
                    style: const TextStyle(
                        color: Colors.white, fontSize: FontScale.caption),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: tr('إلغاء'),
              onPressed: () => Navigator.pop(context),
              icon: const Icon(PhosphorIconsBold.x, color: Colors.white),
            ),
          ],
        ),
      );

  Widget _group(BuildContext context, int index, ComboMenuGroup group) {
    final count = _chosen[index].length;
    final rule = group.maxSelect == 1
        ? (group.minSelect == 0 ? tr('اختياري') : tr('اختر واحد'))
        : tr('اختر {p0}-{p1}', {'p0': group.minSelect, 'p1': group.maxSelect});
    final missing = count < group.minSelect;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  group.name,
                  style: TextStyle(
                      fontSize: FontScale.title,
                      fontWeight: FontWeight.w800,
                      color: context.picposText),
                ),
              ),
              Text(
                group.maxSelect == 1 ? rule : '$rule · $count',
                style: TextStyle(
                  fontSize: FontScale.caption,
                  fontWeight: missing ? FontWeight.bold : FontWeight.normal,
                  color: missing
                      ? context.picposInk(PicPosTone.warn)
                      : context.picposMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final choice in group.choices)
                _choice(context, index, group, choice),
            ],
          ),
        ],
      ),
    );
  }

  Widget _choice(BuildContext context, int index, ComboMenuGroup group,
      ComboChoice choice) {
    final times = _chosen[index].where((gid) => gid == choice.gid).length;
    final selected = times > 0;
    final single = group.maxSelect == 1;
    final brand = Theme.of(context).colorScheme.primary;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? brand.withValues(alpha: 0.12) : context.picposCard,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(
              color: selected ? brand : context.picposHairline,
              width: selected ? 2 : 1),
        ),
        child: InkWell(
          key: ValueKey('combo-choice-${choice.gid}'),
          borderRadius: BorderRadius.circular(10),
          onTap: () => _add(index, choice.gid),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 120),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    selected
                        ? PhosphorIconsBold.checkCircle
                        : PhosphorIconsBold.circle,
                    size: IconScale.action,
                    color: selected ? brand : context.picposMuted,
                  ),
                  const SizedBox(width: 8),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        mealPartText(choice.name, choice.quantity),
                        style: TextStyle(
                          fontSize: FontScale.body,
                          fontWeight:
                              selected ? FontWeight.w800 : FontWeight.w600,
                          color: context.picposText,
                        ),
                      ),
                      if (choice.extraPrice > 0)
                        Text(
                          '+${choice.extraPrice.toStringAsFixed(AppConstants.decimalPlaces)} ${AppConstants.currencySymbolEn}',
                          textDirection: TextDirection.ltr,
                          style: TextStyle(
                              fontSize: FontScale.caption,
                              fontWeight: FontWeight.w700,
                              color: context.picposInk(PicPosTone.ok)),
                        ),
                    ],
                  ),
                  if (!single && selected) ...[
                    const SizedBox(width: 6),
                    Text('× $times',
                        style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: context.picposText)),
                    IconButton(
                      key: ValueKey('combo-less-${choice.gid}'),
                      tooltip: tr('إنقاص'),
                      onPressed: () => _remove(index, choice.gid),
                      icon: const Icon(PhosphorIconsBold.minusCircle,
                          size: IconScale.action),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
