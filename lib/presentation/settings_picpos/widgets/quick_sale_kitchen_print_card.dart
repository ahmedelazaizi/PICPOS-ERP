// بطاقةُ «طباعة تذكرة المطبخ من البيع السريع» في إعدادات PicPos (قسم البيع السريع).
//
// LITE-2b ف-6. مفتاحٌ عاديٌّ (`pos_quick_sale_kitchen_print`) بلا مخطط:
// الغيابُ = مشغَّل لوضع مطعم/كافيه، و`0` يُطفئه. وفي غير المطعم/الكافيه **لا
// تظهر البطاقةُ أصلاً** ولا أثرَ للمفتاح (انظر `quick_sale_kitchen_print_policy`).
// الحفظُ عبر مستودع الإعدادات العاديّ، ويُسجَّل كلُّ تبديلٍ في سجلّ النشاط.
// لمن يملك `settings_edit` فقط (لغيره لا شيء). لا تستورد الواجهةُ `data/database`.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/industry_tables_policy.dart';
import '../../../core/config/quick_sale_kitchen_print_policy.dart';
import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../../data/providers/audit_providers.dart'
    show activityLoggerProvider;
import '../../../data/providers/auth_providers.dart'
    show authProvider, hasPermissionProvider;
import '../../../data/providers/repository_providers.dart'
    show settingsRepositoryProvider;
import '../../../data/providers/settings_providers.dart'
    show industryModeProvider;
import '../../../services/activity_logger.dart' show ActivityLoggerOperations;

class QuickSaleKitchenPrintCard extends ConsumerStatefulWidget {
  const QuickSaleKitchenPrintCard({super.key});

  @override
  ConsumerState<QuickSaleKitchenPrintCard> createState() =>
      _QuickSaleKitchenPrintCardState();
}

class _QuickSaleKitchenPrintCardState
    extends ConsumerState<QuickSaleKitchenPrintCard> {
  bool? _on;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final raw = await ref
        .read(settingsRepositoryProvider)
        .getSetting(kQuickSaleKitchenPrintSettingKey);
    if (mounted) {
      setState(() => _on = !isQuickSaleKitchenPrintSwitchedOff(raw));
    }
  }

  Future<void> _save(bool next) async {
    final old = _on;
    if (next == old) return;
    try {
      await ref
          .read(settingsRepositoryProvider)
          .saveSetting(kQuickSaleKitchenPrintSettingKey, next ? '1' : '0');
    } catch (e) {
      debugPrint('[QuickSaleKitchenPrint] save failed: $e');
      return;
    }
    if (!mounted) return;
    setState(() => _on = next);
    try {
      final auth = ref.read(authProvider);
      await ref.read(activityLoggerProvider).logSettingsChange(
            auth.user?.id ?? 0,
            auth.user?.displayName ?? '',
            '$kQuickSaleKitchenPrintSettingKey (${tr('طباعة تذكرة المطبخ من البيع السريع')})',
            oldValue: old == true ? '1' : '0',
            newValue: next ? '1' : '0',
          );
    } catch (e) {
      debugPrint('[ActivityLog] $kQuickSaleKitchenPrintSettingKey: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final mode = ref.watch(industryModeProvider);
    if (!industryImpliesTables(mode.name)) return const SizedBox.shrink();
    final canEdit = ref
            .watch(hasPermissionProvider(PermissionCodes.settingsEdit))
            .value ==
        true;
    if (!canEdit) return const SizedBox.shrink();
    final on = _on;
    return Column(
      key: const Key('quick_sale_kitchen_print_card'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (on == null)
          const LinearProgressIndicator()
        else ...[
          SwitchListTile(
            key: const Key('quick_sale_kitchen_print_switch'),
            contentPadding: EdgeInsets.zero,
            title: Text(
              tr('طباعة تذكرة المطبخ عند إتمام البيع السريع'),
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            value: on,
            onChanged: _save,
          ),
          Text(
            tr('تُطبع على طابعة المطبخ المحدَّدة لتصنيف الصنف، مرة واحدة لكل بيعة، دون تكرار الإيصال.'),
            style: TextStyle(fontSize: FontScale.caption, color: Theme.of(context).hintColor),
          ),
        ],
      ],
    );
  }
}
