// بطاقة «كمية الصنف على البطاقة حسب التصنيف» في إعدادات البيع السريع.
// لمن يملك `settings_pos_edit` فقط. الإخفاء عرضٌ على البطاقة لا حماية للمخزون.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../../data/providers/auth_providers.dart' show hasPermissionProvider;
import '../../../data/providers/inventory_providers.dart'
    show allCategoriesProvider;
import '../../../data/providers/repository_providers.dart'
    show settingsRepositoryProvider;
import '../../../data/providers/stock_visibility_providers.dart';
import '../../../services/client_write_interceptor.dart';

class CategoryStockVisibilityCard extends ConsumerStatefulWidget {
  const CategoryStockVisibilityCard({super.key});

  @override
  ConsumerState<CategoryStockVisibilityCard> createState() =>
      _CategoryStockVisibilityCardState();
}

class _CategoryStockVisibilityCardState
    extends ConsumerState<CategoryStockVisibilityCard> {
  /// القيمة المعروضة بعد أول تبديل؛ قبله قيمة المزوّد.
  Set<String>? _edited;

  Future<void> _save(Set<String> next) async {
    final previous = _edited;
    setState(() => _edited = next);
    final value = jsonEncode(next.toList()..sort());
    try {
      await ref
          .read(settingsRepositoryProvider)
          .saveSetting(kPosStockHiddenCategoriesKey, value);
    } catch (e) {
      debugPrint('[CategoryStockVisibility] save failed: $e');
      if (mounted) setState(() => _edited = previous);
      return;
    }
    if (mounted) ref.invalidate(posStockHiddenCategoriesProvider);
    try {
      await ClientWriteInterceptor.saveSettings(
          {kPosStockHiddenCategoriesKey: value});
    } catch (e) {
      // محفوظ محلياً؛ الإرسال إلى المضيف يُعاد مع الحفظ التالي.
      debugPrint('[CategoryStockVisibility] server sync failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final canEdit = ref
            .watch(hasPermissionProvider(PermissionCodes.settingsPosEdit))
            .value ==
        true;
    if (!canEdit) return const SizedBox.shrink();
    final hidden =
        _edited ?? ref.watch(posStockHiddenCategoriesProvider).value;
    final categories = ref.watch(allCategoriesProvider).value;
    if (hidden == null || categories == null) {
      return const LinearProgressIndicator();
    }
    return Column(
      key: const Key('category_stock_visibility_card'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          tr('أطفئ التصنيف لإخفاء الكمية عن بطاقات أصنافه. الصنف بلا تصنيف تظهر كميته دائماً.'),
          style: TextStyle(
              fontSize: FontScale.caption, color: Theme.of(context).hintColor),
        ),
        if (categories.isEmpty) Text(tr('لا توجد تصنيفات')),
        for (final c in categories)
          SwitchListTile(
            key: Key('category_stock_switch_${c.id}'),
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(trData(c.name)),
            value: !hidden.contains(stockVisibilityKey(c)),
            onChanged: (show) => _save(show
                ? ({...hidden}..remove(stockVisibilityKey(c)))
                : {...hidden, stockVisibilityKey(c)}),
          ),
      ],
    );
  }
}
